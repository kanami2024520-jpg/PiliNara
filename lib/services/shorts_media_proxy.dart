import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';

/// 刷视频用的本地媒体代理。
///
/// 只做两件事：
/// 1. 把下一条视频/音频的开头几 MB 提前缓存在内存里；
/// 2. 让 mpv 请求本地 loopback 地址，命中缓存时直接返回 Range 数据，
///    未命中时原样转发到 B 站 CDN。
class ShortsMediaProxy {
  ShortsMediaProxy._();

  static final instance = ShortsMediaProxy._();

  static const _videoPrefetchBytes = 4 * 1024 * 1024;
  static const _audioPrefetchBytes = 1024 * 1024;
  static const _cacheTtl = Duration(minutes: 10);

  HttpServer? _server;
  Future<void>? _starting;
  final _tokenToUrl = <String, String>{};
  final _urlToToken = <String, String>{};
  final _cache = <String, _CacheEntry>{};
  final _prefetching = <String, Future<void>>{};
  final _random = Random.secure();
  var _tokenSeq = 0;

  Future<void> start() => _starting ??= _start();

  Future<void> _start() async {
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      server.listen(
        (request) async {
          try {
            await _handle(request);
          } catch (_) {
            try {
              request.response.statusCode = HttpStatus.internalServerError;
              await request.response.close();
            } catch (_) {}
          }
        },
        onError: (_) {},
      );
    } catch (_) {
      _server = null;
    }
  }

  /// 包装成 mpv 可访问的本地 URL；代理未启动时原样返回。
  String wrap(String url) {
    final server = _server;
    if (server == null || url.isEmpty) return url;
    final token = _urlToToken.putIfAbsent(url, () {
      final value = '${_tokenSeq++}_${_random.nextInt(1 << 31).toRadixString(16)}';
      _tokenToUrl[value] = url;
      return value;
    });
    return 'http://127.0.0.1:${server.port}/media/$token';
  }

  Future<void> prefetchSource(NetworkSource source) async {
    await start();
    await Future.wait([
      prefetch(source.videoSource, bytes: _videoPrefetchBytes),
      if (source.audioSource?.isNotEmpty == true)
        prefetch(source.audioSource!, bytes: _audioPrefetchBytes),
    ]);
  }

  Future<void> prefetch(String url, {required int bytes}) {
    final existing = _prefetching[url];
    if (existing != null) return existing;
    final cached = _cache[url];
    if (cached != null && _fresh(cached) && cached.bytes.length >= bytes) {
      return Future.value();
    }
    final future = _doPrefetch(url, bytes);
    _prefetching[url] = future;
    return future.whenComplete(() => _prefetching.remove(url));
  }

  Future<void> _doPrefetch(String url, int bytes) async {
    final client = HttpClient()..autoUncompress = false;
    try {
      final request = await client.getUrl(Uri.parse(url));
      _setHeaders(request);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-${bytes - 1}');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok &&
          response.statusCode != HttpStatus.partialContent) {
        await response.drain<void>();
        return;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
        if (builder.length >= bytes) break;
      }
      final data = builder.takeBytes();
      if (data.isEmpty) return;
      _cache[url] = _CacheEntry(
        bytes: data.length > bytes ? Uint8List.sublistView(data, 0, bytes) : data,
        totalBytes: _totalBytes(response),
        supportsRange: response.statusCode == HttpStatus.partialContent,
        contentType: response.headers.contentType?.mimeType,
        at: DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      // 预取失败不影响正常播放。
    } finally {
      client.close(force: true);
    }
  }

  int? _totalBytes(HttpClientResponse response) {
    final contentRange = response.headers.value(HttpHeaders.contentRangeHeader);
    if (contentRange != null) {
      final slash = contentRange.lastIndexOf('/');
      if (slash != -1) {
        final total = int.tryParse(contentRange.substring(slash + 1));
        if (total != null) return total;
      }
    }
    return response.contentLength >= 0 ? response.contentLength : null;
  }

  bool _fresh(_CacheEntry entry) =>
      DateTime.now().millisecondsSinceEpoch - entry.at <
      _cacheTtl.inMilliseconds;

  void _setHeaders(HttpClientRequest request) {
    request.headers
      ..set(HttpHeaders.userAgentHeader, BrowserUa.pc)
      ..set(HttpHeaders.refererHeader, HttpString.baseUrl);
  }

  Future<bool> _serveCachedWithOrigin(
    HttpRequest request,
    String url,
    _CacheEntry cached,
  ) async {
    final total = cached.totalBytes;
    if (total == null || cached.bytes.length >= total) {
      if (cached.bytes.length == total) {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentLength = total!
          ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        if (cached.contentType case final mime?) {
          request.response.headers.contentType = ContentType.parse(mime);
        }
        request.response.add(cached.bytes);
        await request.response.close();
        return true;
      }
      return false;
    }
    final client = HttpClient()..autoUncompress = false;
    try {
      final upstream = await client.getUrl(Uri.parse(url));
      _setHeaders(upstream);
      upstream.headers.set(
        HttpHeaders.rangeHeader,
        'bytes=${cached.bytes.length}-',
      );
      final response = await upstream.close();
      if (response.statusCode != HttpStatus.partialContent) {
        await response.drain<void>();
        return false;
      }
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentLength = total
        ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      if (cached.contentType case final mime?) {
        request.response.headers.contentType = ContentType.parse(mime);
      }
      request.response.add(cached.bytes);
      await response.pipe(request.response);
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final token = request.uri.pathSegments.length == 2
        ? request.uri.pathSegments[1]
        : null;
    final url = token == null ? null : _tokenToUrl[token];
    if (url == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final range = request.headers.value(HttpHeaders.rangeHeader);
    final cached = _cache[url];
    if (range == null &&
        cached != null &&
        _fresh(cached) &&
        cached.supportsRange &&
        cached.totalBytes != null) {
      if (await _serveCachedWithOrigin(request, url, cached)) return;
    }
    if (cached != null &&
        _fresh(cached) &&
        cached.supportsRange &&
        cached.totalBytes != null &&
        range != null) {
      final parsed = _parseRange(range, cached.totalBytes!);
      if (parsed != null && parsed.$1 < cached.bytes.length) {
        final start = parsed.$1;
        final end = min(parsed.$2, cached.bytes.length - 1);
        if (end >= start) {
          final body = Uint8List.sublistView(cached.bytes, start, end + 1);
          request.response
            ..statusCode = HttpStatus.partialContent
            ..headers.set(
              HttpHeaders.contentRangeHeader,
              'bytes $start-$end/${cached.totalBytes}',
            )
            ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
            ..headers.contentLength = body.length;
          if (cached.contentType case final mime?) {
            request.response.headers.contentType = ContentType.parse(mime);
          }
          request.response.add(body);
          await request.response.close();
          return;
        }
      }
    }

    await _proxy(request, url);
  }

  /// 解析单段 Range；只支持 `bytes=start-end` 和 `bytes=start-`。
  (int, int)? _parseRange(String value, int total) {
    if (!value.startsWith('bytes=')) return null;
    final raw = value.substring(6).split(',').first.trim();
    final dash = raw.indexOf('-');
    if (dash == -1) return null;
    final startRaw = raw.substring(0, dash);
    final endRaw = raw.substring(dash + 1);
    final start = startRaw.isEmpty ? null : int.tryParse(startRaw);
    if (start == null) return null;
    final end = endRaw.isEmpty ? total - 1 : int.tryParse(endRaw);
    if (end == null || start < 0 || start > end) return null;
    return (start, min(end, total - 1));
  }

  Future<void> _proxy(HttpRequest request, String url) async {
    final client = HttpClient()..autoUncompress = false;
    try {
      final upstream = await client.openUrl(request.method, Uri.parse(url));
      upstream.followRedirects = true;
      request.headers.forEach((name, values) {
        if (name == HttpHeaders.hostHeader ||
            name == HttpHeaders.contentLengthHeader ||
            name == 'connection') {
          return;
        }
        upstream.headers.set(name, values.join(','));
      });
      if (upstream.headers.value(HttpHeaders.userAgentHeader) == null) {
        upstream.headers.set(HttpHeaders.userAgentHeader, BrowserUa.pc);
      }
      if (upstream.headers.value(HttpHeaders.refererHeader) == null) {
        upstream.headers.set(HttpHeaders.refererHeader, HttpString.baseUrl);
      }
      final response = await upstream.close();
      request.response.statusCode = response.statusCode;
      response.headers.forEach((name, values) {
        if (name == HttpHeaders.transferEncodingHeader ||
            name == HttpHeaders.connectionHeader ||
            name == 'keep-alive') {
          return;
        }
        request.response.headers.set(name, values.join(','));
      });
      await response.pipe(request.response);
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.badGateway;
        await request.response.close();
      } catch (_) {}
    } finally {
      client.close(force: true);
    }
  }
}

class _CacheEntry {
  _CacheEntry({
    required this.bytes,
    required this.totalBytes,
    required this.supportsRange,
    required this.contentType,
    required this.at,
  });

  final Uint8List bytes;
  final int? totalBytes;
  final bool supportsRange;
  final String? contentType;
  final int at;
}

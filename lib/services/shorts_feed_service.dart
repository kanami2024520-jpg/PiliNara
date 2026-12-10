import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/models_new/media_list/page.dart' as media_list_page;
import 'package:PiliPlus/utils/storage_pref.dart';

/// 首页推荐“刷视频”模式的数据源。
///
/// 复用首页推荐的多个数据源（App / Web / 桌面端），按与 [RcmdController]
/// 相同的方式穿插合并、去重，并转换成视频页“连播列表”使用的
/// [MediaListItemModel]。过滤规则由 [VideoHttp.rcmdVideoList*] 内部执行，
/// 因此标题/UP/时长/播放量/黑名单等设置仍然照常生效。
class ShortsFeedService {
  ShortsFeedService._();

  static final instance = ShortsFeedService._();

  final _sourcePages = <RcmdSource, int>{};
  final _seen = <String>{};

  void reset() {
    _sourcePages.clear();
    _seen.clear();
  }

  /// 拉取下一批推荐。每次调用会推进各数据源的 fresh_idx。
  Future<List<MediaListItemModel>> fetchMore() async {
    final sources = List<RcmdSource>.of(Pref.rcmdSources);
    if (sources.isEmpty) return const [];

    final results = await Future.wait([
      for (final source in sources)
        _fetch(source, _sourcePages[source] ?? 0),
    ]);

    final lists = <List<BaseRcmdVideoItemModel>>[];
    for (var i = 0; i < results.length; i++) {
      if (results[i] case Success(:final response)) {
        if (response.isNotEmpty) {
          lists.add(response);
          _sourcePages[sources[i]] = (_sourcePages[sources[i]] ?? 0) + 1;
        }
      }
    }
    if (lists.isEmpty) return const [];

    final result = <MediaListItemModel>[];
    for (var index = 0; lists.any((list) => index < list.length); index++) {
      for (final list in lists) {
        if (index >= list.length) continue;
        final item = list[index];
        // 只保留可直接播放的 UGC 视频；直播、广告、番剧卡片跳过。
        if (item.goto != null && item.goto != 'av') continue;
        final cid = item.cid;
        if (cid == null) continue;
        final key = item.bvid ?? (item.aid != null ? 'av${item.aid}' : null);
        if (key == null || !_seen.add(key)) continue;

        final owner = item.owner;
        result.add(
          MediaListItemModel(
            aid: item.aid,
            bvid: item.bvid,
            pages: [media_list_page.Page(id: cid)],
            title: item.title,
            cover: item.cover,
            duration: item.duration,
            upper: Owner(mid: owner.mid, name: owner.name),
            type: 2,
          ),
        );
      }
    }
    return result;
  }

  Future<LoadingState<List<BaseRcmdVideoItemModel>>> _fetch(
    RcmdSource source,
    int freshIdx,
  ) async {
    try {
      return await switch (source) {
        RcmdSource.app => VideoHttp.rcmdVideoListApp(freshIdx: freshIdx),
        RcmdSource.web => VideoHttp.rcmdVideoList(freshIdx: freshIdx, ps: 20),
        RcmdSource.desktop => VideoHttp.rcmdVideoList(
          freshIdx: freshIdx,
          ps: 30,
          desktop: true,
        ),
      };
    } catch (e) {
      return Error(e.toString());
    }
  }
}

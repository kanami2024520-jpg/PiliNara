import 'dart:async';

import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/services/shorts_feed_service.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 底栏「刷视频」入口。
///
/// 这里只负责拉一批首页推荐并显示预览；按 Enter 或点击按钮后进入原版
/// 视频页的 shorts 模式，由视频页负责连播、评论、弹幕、收藏等。
class ShortsEntryPage extends StatefulWidget {
  const ShortsEntryPage({super.key});

  @override
  State<ShortsEntryPage> createState() => _ShortsEntryPageState();
}

class _ShortsEntryPageState extends State<ShortsEntryPage> {
  List<MediaListItemModel> _items = const [];
  bool _loading = false;
  String? _error;
  int _generation = 0;
  final _focusNode = FocusNode();
  late final MainController _mainController = Get.find<MainController>();
  late final Worker _selectedWorker;
  int _shortsIndex = -1;

  @override
  void initState() {
    super.initState();
    _shortsIndex = _mainController.navigationBars.indexOf(
      NavigationBarType.shorts,
    );
    _selectedWorker = ever(_mainController.selectedIndex, (_) => _onSelected());
    WidgetsBinding.instance.addPostFrameCallback((_) => _onSelected());
    _load();
  }

  @override
  void dispose() {
    _selectedWorker.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onSelected() {
    if (!mounted) return;
    if (_shortsIndex == -1) {
      _shortsIndex = _mainController.navigationBars.indexOf(
        NavigationBarType.shorts,
      );
    }
    if (_mainController.selectedIndex.value == _shortsIndex) {
      _focusNode.requestFocus();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    ShortsFeedService.instance.reset();
    try {
      final items = await ShortsFeedService.instance.fetchMore();
      if (!mounted || generation != _generation) return;
      setState(() {
        _items = items;
        _loading = false;
        if (items.isEmpty) _error = '暂时没有可播放的推荐';
      });
      final first = _firstPlayable;
      if (first != null) {
        unawaited(ShortsFeedService.instance.prefetchPlayUrl(first));
        if (mounted && first.cover?.isNotEmpty == true) {
          unawaited(precacheImage(NetworkImage(first.cover!), context));
        }
      }
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  MediaListItemModel? get _firstPlayable {
    for (final item in _items) {
      if (item.cid != null) return item;
    }
    return null;
  }

  Future<void> _start() async {
    final item = _firstPlayable;
    if (item == null) {
      if (!_loading) _load();
      return;
    }
    await PageUtils.toVideoPage(
      aid: item.aid,
      bvid: item.bvid,
      cid: item.cid!,
      cover: item.cover,
      title: item.title,
      extraArguments: {
        'shortsMode': true,
        'shortsItems': _items,
        'favTitle': '刷视频',
      },
    );
    // 从连播页返回后换一批推荐，避免重复播放同一批内容。
    if (mounted) {
      _focusNode.requestFocus();
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final item = _firstPlayable;
    return Focus(
      focusNode: _focusNode,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.enter) {
          _start();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.play_circle_outline,
                  size: 56,
                  color: colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  '刷视频',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  '从首页推荐里连续播放，过滤设置照常生效',
                  style: TextStyle(color: colorScheme.outline),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  )
                else if (item != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: NetworkImgLayer(
                      src: item.cover,
                      width: 320,
                      height: 180,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    item.title ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.upper?.name ?? '',
                    style: TextStyle(color: colorScheme.outline, fontSize: 13),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _start,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('开始刷视频（Enter）'),
                  ),
                ] else ...[
                  Text(
                    _error ?? '加载失败',
                    style: TextStyle(color: colorScheme.error),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _load,
                    child: const Text('重试'),
                  ),
                ],
                const SizedBox(height: 24),
                Text(
                  '↑ / ↓ 切换    Space 暂停    ← / → 快进退\n'
                  'L 点赞    C 评论    F 收藏    Shift+F 收藏夹    D 弹幕    Esc 退出',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.6,
                    color: colorScheme.outline,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

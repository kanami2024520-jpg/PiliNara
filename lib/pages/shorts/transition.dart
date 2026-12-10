import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 刷视频切换时盖在播放器上的轻量过渡层。
///
/// cid 变化时把下一条封面按切换方向上滑/下滑进来；新播放器就绪
/// （videoState 为 true）后淡出，露出新画面。
class ShortsTransitionOverlay extends StatefulWidget {
  const ShortsTransitionOverlay({
    super.key,
    required this.controller,
  });

  final VideoDetailController controller;

  @override
  State<ShortsTransitionOverlay> createState() =>
      _ShortsTransitionOverlayState();
}

class _ShortsTransitionOverlayState extends State<ShortsTransitionOverlay>
    with TickerProviderStateMixin {
  late final Worker _cidWorker;
  late final Worker _videoStateWorker;
  late final AnimationController _slideController;
  late final AnimationController _fadeController;

  String? _cover;
  int _direction = 1;
  bool _visible = false;
  bool _hiding = false;

  @override
  void initState() {
    super.initState();
    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _cidWorker = ever(widget.controller.cid, _onCidChanged);
    _videoStateWorker = ever(widget.controller.shortsReady, (value) {
      if (value) _hide();
    });
  }

  @override
  void dispose() {
    _cidWorker.dispose();
    _videoStateWorker.dispose();
    _slideController.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  void _onCidChanged(int cid) {
    if (!mounted) return;
    MediaListItemModel? item;
    for (final entry in widget.controller.mediaList) {
      if (entry.cid == cid) {
        item = entry;
        break;
      }
    }
    setState(() {
      _cover = item?.cover;
      _direction = widget.controller.shortsDirection;
      _visible = true;
      _hiding = false;
    });
    _fadeController.reset();
    _slideController.forward(from: 0);
  }

  Future<void> _hide() async {
    if (!mounted || !_visible || _hiding) return;
    _hiding = true;
    if (_slideController.isAnimating) {
      await _slideController.forward();
    }
    if (!mounted) return;
    await _fadeController.forward(from: 0);
    if (!mounted) return;
    setState(() {
      _visible = false;
      _hiding = false;
    });
    _slideController.reset();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final slide = _slideController.drive(
      Tween<Offset>(
        begin: Offset(0, _direction.toDouble()),
        end: Offset.zero,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
    );
    final fade = _fadeController.drive(
      Tween<double>(begin: 1, end: 0).chain(CurveTween(curve: Curves.easeIn)),
    );
    return IgnorePointer(
      child: FadeTransition(
        opacity: fade,
        child: SlideTransition(
          position: slide,
          child: ColoredBox(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_cover?.isNotEmpty == true)
                  Image.network(
                    _cover!,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                  ),
                const Center(
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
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

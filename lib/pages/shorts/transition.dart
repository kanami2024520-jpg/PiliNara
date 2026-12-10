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
    _cover = _coverFor(widget.controller.cid.value);
    _visible = _cover?.isNotEmpty == true && !widget.controller.shortsReady.value;
    if (_visible) {
      _slideController.value = 1;
    }
  }

  @override
  void dispose() {
    _cidWorker.dispose();
    _videoStateWorker.dispose();
    _slideController.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  String? _coverFor(int cid) {
    for (final entry in widget.controller.mediaList) {
      if (entry.cid == cid) return entry.cover;
    }
    return null;
  }

  void _onCidChanged(int cid) {
    if (!mounted) return;
    final cover = _coverFor(cid);
    setState(() {
      _cover = cover;
      _direction = widget.controller.shortsDirection;
      _visible = cover?.isNotEmpty == true;
      _hiding = false;
    });
    if (_visible) {
      _fadeController.reset();
      _slideController.forward(from: 0);
    }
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
            color: Theme.of(context).colorScheme.surface,
            child: Image.network(
              _cover!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
          ),
        ),
      ),
    );
  }
}

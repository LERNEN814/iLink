import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:prism_ui/prism_ui.dart' as p;
import 'package:luci_mobile/ilink/ilink_glass.dart';
import 'package:luci_mobile/ilink/ilink_theme.dart';
import 'package:luci_mobile/ilink/ilink_widgets.dart';

/// Fullscreen libmpv player for gateway file streams. The URL already carries
/// a short-lived stream ticket, so the device token never reaches mpv.
class ILinkVideoPlayerPage extends StatefulWidget {
  const ILinkVideoPlayerPage({
    super.key,
    required this.url,
    required this.title,
    required this.verifyTls,
  });

  final String url;
  final String title;

  /// False only for LAN hosts with self-signed certificates.
  final bool verifyTls;

  @override
  State<ILinkVideoPlayerPage> createState() => _ILinkVideoPlayerPageState();
}

class _ILinkVideoPlayerPageState extends State<ILinkVideoPlayerPage> {
  late final Player _player;
  late final VideoController _controller;
  StreamSubscription<String>? _errorSub;
  Timer? _hideChromeTimer;
  bool _chromeVisible = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _player = Player();
    _controller = VideoController(_player);
    _errorSub = _player.stream.error.listen((message) {
      if (message.isEmpty || !mounted) return;
      setState(() => _error = message);
    });
    _scheduleHideChrome();
    unawaited(_open());
  }

  void _scheduleHideChrome() {
    _hideChromeTimer?.cancel();
    _hideChromeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _chromeVisible && _error == null) {
        setState(() => _chromeVisible = false);
      }
    });
  }

  void _toggleChrome() {
    setState(() => _chromeVisible = !_chromeVisible);
    if (_chromeVisible) _scheduleHideChrome();
  }

  Future<void> _open() async {
    try {
      if (!widget.verifyTls) {
        await _player.open(
          Media(widget.url, extras: const {'tls-verify': 'no'}),
        );
      } else {
        await _player.open(Media(widget.url));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  @override
  void dispose() {
    _hideChromeTimer?.cancel();
    unawaited(_errorSub?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLan = !widget.verifyTls;
    return p.Surface(
      color: const Color(0xFF000000),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _toggleChrome,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Video(
                controller: _controller,
                controls: AdaptiveVideoControls,
              ),
            ),
            if (_error != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: ILinkGlassSurface(
                    radius: 20,
                    padding: const EdgeInsets.all(18),
                    tint: const Color(0xCC281414),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          '无法播放此媒体',
                          style: TextStyle(
                            color: Color(0xFFFFFFFF),
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFFFB0B0),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            IgnorePointer(
              ignoring: !_chromeVisible && _error == null,
              child: AnimatedOpacity(
                opacity: _chromeVisible || _error != null ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xB8000000), Color(0x00000000)],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                        child: ILinkGlassSurface(
                          radius: 20,
                          tint: const Color(0x6618181B),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              p.AppBarActionButton(
                                data: p.IconButtonData(
                                  glyph: ILinkGlyphs.arrowBack,
                                  tooltip: '返回',
                                  onPressed: () =>
                                      Navigator.of(context).maybePop(),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFFFFFFF),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ILinkStatusPill(
                                isLan ? 'LAN 流媒体' : '远程流媒体',
                                accent: isLan
                                    ? const Color(0xFF34D399)
                                    : const Color(0xFF60A5FA),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

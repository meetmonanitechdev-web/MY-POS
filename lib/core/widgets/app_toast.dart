import 'package:flutter/material.dart';
import '../state/app_state.dart';

OverlayEntry? _activeToastEntry;

/// Displays a short Android-style overlay toast pill without blocking layout or bottom nav.
void showAppToast(
  BuildContext context,
  String message, {
  bool isError = false,
  Duration duration = const Duration(milliseconds: 1600),
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  showAppToastWithOverlay(
    overlay,
    message,
    isError: isError,
    duration: duration,
  );
}

/// Runs a change on the server and shows the reason when it is refused. True when it was saved.
Future<bool> savedOrToast(
  BuildContext context,
  Future<void> Function() save,
) async {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  try {
    await save();
    return true;
  } on Exception catch (e) {
    showAppToastWithOverlay(
      overlay,
      AppState.errorText(e),
      isError: true,
      duration: const Duration(milliseconds: 4500),
    );
    return false;
  }
}

/// Shows a short toast using a previously captured [OverlayState].
void showAppToastWithOverlay(
  OverlayState? overlay,
  String message, {
  bool isError = false,
  Duration duration = const Duration(milliseconds: 1600),
}) {
  if (overlay == null || !overlay.mounted) return;
  _dismissActiveToast();

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _ToastOverlayBanner(
      message: message,
      isError: isError,
      duration: duration,
      onDone: () {
        if (_activeToastEntry == entry) {
          _activeToastEntry = null;
        }
        if (entry.mounted) {
          entry.remove();
        }
      },
    ),
  );
  _activeToastEntry = entry;
  overlay.insert(entry);
}

void _dismissActiveToast() {
  final prev = _activeToastEntry;
  _activeToastEntry = null;
  if (prev != null && prev.mounted) {
    prev.remove();
  }
}

class _ToastOverlayBanner extends StatefulWidget {
  const _ToastOverlayBanner({
    required this.message,
    required this.isError,
    required this.duration,
    required this.onDone,
  });

  final String message;
  final bool isError;
  final Duration duration;
  final VoidCallback onDone;

  @override
  State<_ToastOverlayBanner> createState() => _ToastOverlayBannerState();
}

class _ToastOverlayBannerState extends State<_ToastOverlayBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onDone();
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 24,
      right: 24,
      bottom: 84,
      child: IgnorePointer(
        child: SafeArea(
          child: Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (_, child) {
                final t = _controller.value;
                final opacity = t < 0.1
                    ? (t / 0.1)
                    : (t > 0.82 ? ((1.0 - t) / 0.18).clamp(0.0, 1.0) : 1.0);
                return Opacity(opacity: opacity, child: child);
              },
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: widget.isError
                        ? const Color(0xFFB91C1C)
                        : const Color(0xEE1F2937),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33000000),
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Text(
                    widget.message,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config/app_theme.dart';

/// Prevents accidental Back / Escape / barrier dismissal while an async
/// submission or probe is in progress.
///
/// When a pop attempt is intercepted while [isPending] is `true`, invokes
/// [onPopBlocked] if provided, or surfaces a floating snackbar with
/// [pendingMessage] without clearing user input.
class MmPendingRequestGuard extends StatefulWidget {
  final bool isPending;
  final String pendingMessage;
  final VoidCallback? onPopBlocked;
  final Widget child;

  const MmPendingRequestGuard({
    super.key,
    required this.isPending,
    this.pendingMessage = 'Please wait for the current request to complete.',
    this.onPopBlocked,
    required this.child,
  });

  @override
  State<MmPendingRequestGuard> createState() => _MmPendingRequestGuardState();
}

class _MmPendingRequestGuardState extends State<MmPendingRequestGuard> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted || !widget.isPending) return false;
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }

    final route = ModalRoute.of(context);
    if (route is! PopupRoute || route.barrierDismissible || !route.isCurrent) {
      return false;
    }

    _notifyBlocked();
    return true;
  }

  void _notifyBlocked() {
    if (widget.onPopBlocked != null) {
      widget.onPopBlocked!();
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              widget.pendingMessage,
              style: MmTypography.bodyMedium.copyWith(
                color: MmColors.textOnBrand,
              ),
            ),
            backgroundColor: MmColors.textPrimary,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.isPending,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.isPending) {
          _notifyBlocked();
        }
      },
      child: widget.child,
    );
  }
}

import 'dart:async';

import 'package:flash_dox/core/services/review_prompt.dart';
import 'package:flutter/widgets.dart';

/// v1.4 R3, V14-J: a screen where the rating prompt may show (Home and the
/// viewers): when it comes on screen again, or the user comes back into the
/// app on it (after the share sheet or WhatsApp), [ReviewPrompt.maybeAsk].
/// Never while something is open over it.
class ReviewPromptSpot extends StatefulWidget {
  const ReviewPromptSpot({required this.child, super.key});

  final Widget child;

  @override
  State<ReviewPromptSpot> createState() => _ReviewPromptSpotState();
}

class _ReviewPromptSpotState extends State<ReviewPromptSpot> with WidgetsBindingObserver {
  Timer? _timer;
  bool _current = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.of(context)?.isCurrent ?? false;
    if (current && !_current) _schedule();
    _current = current;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _current) _schedule();
  }

  /// A moment later, so the screen is settled and the user really is back.
  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 800), () {
      final resumed = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (mounted && resumed && (ModalRoute.of(context)?.isCurrent ?? false)) unawaited(ReviewPrompt.maybeAsk());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

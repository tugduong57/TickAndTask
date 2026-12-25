// The chat bubble as Android shows it: the real BubbleApp (the same
// Flutter screen BubbleActivity runs) inside a mock of Android's expanded
// bubble frame. The frame itself is drawn by Android and cannot be
// rendered by flutter_test, so the report labels this image as a mock-up.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tick_and_task/app/app.dart';

/// The bubble's height as Android is asked for it (AppSizes.bubbleHeight).
const _height = 560.0;

class BubblePreview extends StatelessWidget {
  const BubblePreview({
    super.key,
    required this.container,
    required this.taskId,
  });

  final ProviderContainer container;
  final String taskId;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      children: [
        // Whatever app was on screen, dimmed by Android.
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF2B3A44), Color(0xFF15202A)],
              ),
            ),
          ),
        ),
        // The bubble itself, top right, with the app's tick on it.
        Positioned(
          top: 28,
          right: 20,
          child: Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: Color(0xFFE8622A),
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(blurRadius: 8, color: Colors.black38)],
            ),
            child: const Icon(Icons.check, color: Colors.white, size: 32),
          ),
        ),
        // Pointer from the bubble to the expanded view.
        Positioned(
          top: 92,
          right: 38,
          child: CustomPaint(size: const Size(20, 10), painter: _Pointer()),
        ),
        // Expanded view: the Flutter screen of BubbleActivity.
        Positioned(
          top: 102,
          left: 12,
          right: 12,
          height: _height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: MediaQuery(
              data: const MediaQueryData(size: Size(388, _height)),
              child: UncontrolledProviderScope(
                container: container,
                child: BubbleApp(taskId: taskId),
              ),
            ),
          ),
        ),
        const Positioned(
          left: 0,
          right: 0,
          bottom: 24,
          child: Text(
            'Mô phỏng khung bong bóng của Android',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontFamily: 'Roboto',
            ),
          ),
        ),
      ],
    ),
  );
}

class _Pointer extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFFFFFFFF));
  }

  @override
  bool shouldRepaint(_Pointer oldDelegate) => false;
}

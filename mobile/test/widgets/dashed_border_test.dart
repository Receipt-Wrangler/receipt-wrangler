import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/dashed_border.dart';

/// The painter repaints only when what it draws changes, and draws a dashed
/// outline rather than a solid one.
void main() {
  const base = DashedBorderPainter(
    color: Color(0xFF7E8DA1),
    radius: 14,
    strokeWidth: 1.5,
    dash: 6,
    gap: 4,
  );

  DashedBorderPainter copy({
    Color? color,
    double? radius,
    double? strokeWidth,
    double? dash,
    double? gap,
  }) =>
      DashedBorderPainter(
        color: color ?? base.color,
        radius: radius ?? base.radius,
        strokeWidth: strokeWidth ?? base.strokeWidth,
        dash: dash ?? base.dash,
        gap: gap ?? base.gap,
      );

  test("does not repaint for the same parameters", () {
    expect(copy().shouldRepaint(base), isFalse);
  });

  test("repaints when any parameter changes", () {
    expect(copy(color: const Color(0xFF000000)).shouldRepaint(base), isTrue);
    expect(copy(radius: 10).shouldRepaint(base), isTrue);
    expect(copy(strokeWidth: 2).shouldRepaint(base), isTrue);
    expect(copy(dash: 8).shouldRepaint(base), isTrue);
    expect(copy(gap: 6).shouldRepaint(base), isTrue);
  });

  testWidgets("strokes the outline in separate dashes", (tester) async {
    await tester.pumpWidget(
      const Center(
        child: SizedBox(
          width: 100,
          height: 40,
          child: CustomPaint(painter: base),
        ),
      ),
    );

    // Perimeter of a 98.5 x 38.5 rounded rect is ~250px; at 6 on / 4 off that
    // is ~25 dashes. A solid outline would be one path.
    expect(
      find.byType(CustomPaint),
      paints..path()..path()..path(),
    );
  });
}

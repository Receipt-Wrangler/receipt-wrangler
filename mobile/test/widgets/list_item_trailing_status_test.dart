import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/list_item_trailing_status.dart';
import 'package:receipt_wrangler_mobile/theme/app_colors.dart';
import 'package:receipt_wrangler_mobile/theme/app_theme.dart';

/// The status pill fades from the surface its row sits on into the status
/// tint. A dark tint is translucent, so the fade has to end on that tint
/// composited over the same surface -- the colour the row actually shows --
/// while light's opaque tints must come through untouched.
void main() {
  const lightCanvas = Color(0xFFFFFFFF);
  const darkCanvas = Color(0xFF0B1120);
  const darkCard = Color(0xFF1E293B);

  Future<List<Color>> gradientColors(
    WidgetTester tester,
    ThemeData theme, {
    required Color tint,
    Color? backgroundColor,
  }) async {
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Center(
          child: ListItemTrailingStatus(
            color: tint,
            text: 'Open',
            backgroundColor: backgroundColor,
          ),
        ),
      ),
    ));

    final pill = tester.widget<Container>(find
        .descendant(
          of: find.byType(ListItemTrailingStatus),
          matching: find.byType(Container),
        )
        .first);
    final decoration = pill.decoration! as BoxDecoration;
    return (decoration.gradient! as LinearGradient).colors;
  }

  testWidgets('light: an opaque tint fades from the white canvas, unblended',
      (tester) async {
    final tint = AppColors.light.tone(StatusTone.open).tint;

    expect(
      await gradientColors(tester, buildAppTheme(), tint: tint),
      [lightCanvas, tint],
    );
  });

  testWidgets('dark: a translucent tint is composited over the canvas',
      (tester) async {
    final tint = AppColors.dark.tone(StatusTone.declined).tint;
    // The case under test: painted raw, this would show what lies beneath.
    expect(tint.a, lessThan(1));

    expect(
      await gradientColors(tester, buildAppDarkTheme(), tint: tint),
      [darkCanvas, Color.alphaBlend(tint, darkCanvas)],
    );
  });

  testWidgets('dark on a card: fades from, and blends over, the card instead',
      (tester) async {
    final tint = AppColors.dark.tone(StatusTone.declined).tint;

    expect(
      await gradientColors(
        tester,
        buildAppDarkTheme(),
        tint: tint,
        backgroundColor: darkCard,
      ),
      [darkCard, Color.alphaBlend(tint, darkCard)],
    );
  });
}

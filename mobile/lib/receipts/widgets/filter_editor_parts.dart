import 'package:material_ui/material_ui.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:receipt_wrangler_mobile/utils/date.dart';

/// Pieces shared by the receipt filter's two editors -- the built-in field
/// editor (`receipt_filter_condition_editor.dart`) and the custom field editor
/// (`custom_field_filter_editor.dart`) -- so the two read the same way.

/// The tinted "selected mode" chip treatment: a tinted fill, a darker label of
/// the same hue and a border, rather than the app-wide filled accent chip.
///
/// That filled chip means "a value you picked" -- the categories and statuses
/// in the built-in editor's value field are drawn that way. Chips that pick a
/// *mode* (an operation) or toggle a filter option take this treatment, so the
/// two stay tellable apart on one sheet.
class TintedChipTheme extends StatelessWidget {
  const TintedChipTheme({
    super.key,
    required this.selectedFill,
    required this.selectedLabel,
    required this.selectedBorder,
    required this.child,
  });

  final Color selectedFill;

  final Color selectedLabel;

  final Color selectedBorder;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final base = ChipTheme.of(context);

    return ChipTheme(
      data: base.copyWith(
        selectedColor: selectedFill,
        checkmarkColor: selectedLabel,
        // Material 3 resolves the label colour out of `labelStyle` rather than
        // `secondaryLabelStyle`, so the selected state has to be restated here
        // or the chip inherits the theme's white-on-primary and vanishes into
        // the tint.
        labelStyle: base.labelStyle?.copyWith(
          color: WidgetStateColor.resolveWith((states) =>
              states.contains(WidgetState.selected)
                  ? selectedLabel
                  : colorScheme.onSecondaryContainer),
        ),
        shape: const StadiumBorder(),
        side: WidgetStateBorderSide.resolveWith((states) => BorderSide(
            color: states.contains(WidgetState.selected)
                ? selectedBorder
                : colorScheme.outline)),
      ),
      child: child,
    );
  }
}

/// Bounds wide enough that a receipt date is never unreachable, without letting
/// the picker scroll to the year 275760.
final DateTime filterFirstSelectableDate = DateTime(2000);
final DateTime filterLastSelectableDate =
    DateTime(startOfDay(DateTime.now()).year + 5);

/// The amount in [key], or null when the user has not entered one.
///
/// AmountField's `valueTransformer` maps an empty box to "0.00", so the
/// transformed value cannot tell "untouched" from "typed zero" -- and zero is a
/// filter the API honours, so guessing wrong silently hides every receipt.
/// Emptiness therefore comes from the RAW value and the transformed one is only
/// parsed once there is something to parse. The transformed value is a USD
/// decimal string, the unit the API stores amounts in.
double? readFilterAmount(FormBuilderState state, String key) {
  final raw = state.getRawValue<dynamic>(key);
  if (raw == null || (raw is String && raw.trim().isEmpty)) {
    return null;
  }

  final value = state.instantValue[key];
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

/// The text an `AmountField` is seeded with for a stored [amount].
///
/// `num`, not `double`: an int amount is a valid condition, so narrowing to
/// double here would seed the field at zero and silently rewrite the condition
/// on reopen.
String filterAmountText(dynamic amount) {
  return amount is num ? amount.toDouble().toString() : "0";
}

/// A read-only, tappable field that reads like the app's other inputs.
///
/// The same shape MultiSelectField uses: an opaque GestureDetector wrapping the
/// InputDecorator, so the label, the border and the padding gutters are all one
/// tap target rather than just the text.
class FilterTapField extends StatelessWidget {
  const FilterTapField({
    super.key,
    required this.fieldKey,
    required this.label,
    required this.text,
    required this.onTap,
    this.icon = Icons.calendar_today,
  });

  final Key fieldKey;

  final String label;

  final String text;

  final VoidCallback onTap;

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: fieldKey,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: Icon(icon),
        ),
        child: Text(text),
      ),
    );
  }
}

/// The design's uppercase micro-label above a section of an editor.
class FilterSectionLabel extends StatelessWidget {
  const FilterSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.66,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:receipt_wrangler_mobile/theme/app_colors.dart';

class TotalDisplayWidget extends StatelessWidget {
  final String value;
  final bool isValid;
  final String? errorMessage;

  const TotalDisplayWidget({
    super.key,
    required this.value,
    this.isValid = true,
    this.errorMessage,
  });

  @override
  Widget build(BuildContext context) {
    final appColors = context.appColors;
    final colors = isValid ? appColors.totalValid : appColors.totalInvalid;

    return Container(
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(
          color: colors.border,
          width: 1,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            isValid ? Icons.check_circle : Icons.error,
            color: colors.icon,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              "Total: $value${errorMessage != null ? ' ($errorMessage)' : ''}",
              style: TextStyle(
                color: colors.text,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
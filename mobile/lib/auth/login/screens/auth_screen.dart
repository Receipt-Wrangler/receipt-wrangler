import 'package:material_ui/material_ui.dart';
import 'package:receipt_wrangler_mobile/auth/login/widgets/auth_form.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _LoginScreen();
}

class _LoginScreen extends State<AuthScreen> {
  @override
  Widget build(BuildContext context) {
    return const AuthForm();
  }
}

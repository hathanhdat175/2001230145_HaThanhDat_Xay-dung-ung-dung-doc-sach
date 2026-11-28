import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_theme.dart';
import '../../utils/password_policy.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../widgets/common.dart';
import '../../widgets/password_field.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, required this.initialEmail});

  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _enterCode = false;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = context.read<AuthViewModel>();
    if (auth.busy || !(_form.currentState?.validate() ?? false)) return;

    final error = _enterCode
        ? await auth.resetPassword(_code.text, _password.text)
        : await auth.requestPasswordReset(_email.text);
    if (!mounted) return;
    if (error != null) {
      showSnack(context, error);
    } else if (_enterCode) {
      showSnack(context, 'Đã đặt lại mật khẩu. Vui lòng đăng nhập lại.');
      Navigator.of(context).pop();
    } else {
      setState(() => _enterCode = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.watch<AuthViewModel>().busy;
    return Scaffold(
      appBar: AppBar(title: const Text('Quên mật khẩu')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              if (_enterCode) ...[
                const Text('Mã có hiệu lực 10 phút. Kiểm tra email hoặc terminal backend nếu đang chạy chế độ demo.'),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _code,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: fieldDecoration('Mã đặt lại'),
                  validator: (value) => (value ?? '').trim().isEmpty ? 'Vui lòng dán mã đặt lại' : null,
                ),
                const SizedBox(height: 16),
                PasswordField(
                  controller: _password,
                  label: 'Mật khẩu mới',
                  validator: (value) => PasswordPolicy.validate(value ?? '', email: _email.text.trim()),
                ),
                const SizedBox(height: 16),
                PasswordField(
                  controller: _confirmation,
                  label: 'Nhập lại mật khẩu mới',
                  validator: (value) => value == _password.text ? null : 'Mật khẩu nhập lại chưa khớp',
                ),
              ] else
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: fieldDecoration('Email', icon: Icons.email_outlined),
                  validator: (value) {
                    final email = (value ?? '').trim();
                    return email.contains('@') && email.contains('.') ? null : 'Email không hợp lệ';
                  },
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: busy ? null : _submit,
                child: Text(busy ? 'Đang xử lý…' : (_enterCode ? 'Đặt lại mật khẩu' : 'Gửi mã đặt lại')),
              ),
              if (_enterCode)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                            _code.clear();
                            _password.clear();
                            _confirmation.clear();
                            _enterCode = false;
                          }),
                  child: const Text('Quay lại bước gửi mã'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

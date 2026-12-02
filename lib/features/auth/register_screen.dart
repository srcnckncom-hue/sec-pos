import 'package:flutter/material.dart';

import '../../core/supabase/supabase.dart';
import '../../core/text/normalize.dart';
import '../../core/theme/app_spacing.dart';
import 'session.dart';

/// Yeni işletme + patron hesabı. Kayıttan sonra doğrudan giriş yapılır.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _businessName = TextEditingController();
  final _code = TextEditingController();
  final _fullName = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _registrationCode = TextEditingController();
  bool _codeEdited = false;
  bool _usernameEdited = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _businessName.dispose();
    _code.dispose();
    _fullName.dispose();
    _username.dispose();
    _password.dispose();
    _registrationCode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final code = normalizeBusinessCode(_code.text);
    final username = normalizeUsername(_username.text);
    try {
      await registerBusiness(
        businessName: _businessName.text.trim(),
        businessCode: code,
        fullName: _fullName.text.trim(),
        username: username,
        password: _password.text,
        registrationCode: _registrationCode.text.trim(),
      );
      await signIn(businessCode: code, username: username, password: _password.text);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Yeni işletme kaydı')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _businessName,
                      decoration: const InputDecoration(labelText: 'İşletme adı'),
                      textCapitalization: TextCapitalization.words,
                      onChanged: (v) {
                        if (!_codeEdited) _code.text = normalizeBusinessCode(v);
                      },
                      validator: (v) =>
                          (v ?? '').trim().length < 2 ? 'İşletme adını yazın' : null,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextFormField(
                      controller: _code,
                      decoration: const InputDecoration(
                        labelText: 'İşletme kodu',
                        helperText: 'Girişte kullanılır. Örnek: liman-cafe',
                      ),
                      autocorrect: false,
                      onChanged: (_) => _codeEdited = true,
                      validator: (v) => isValidBusinessCode(normalizeBusinessCode(v ?? ''))
                          ? null
                          : '3-30 karakter: harf, rakam ve tire',
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    Text('Patron hesabı', style: theme.textTheme.titleSmall),
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      controller: _fullName,
                      decoration: const InputDecoration(labelText: 'Ad soyad'),
                      textCapitalization: TextCapitalization.words,
                      onChanged: (v) {
                        if (!_usernameEdited) {
                          _username.text = normalizeUsername(v.split(' ').first);
                        }
                      },
                      validator: (v) =>
                          (v ?? '').trim().length < 2 ? 'Adınızı yazın' : null,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextFormField(
                      controller: _username,
                      decoration: const InputDecoration(labelText: 'Kullanıcı adı'),
                      autocorrect: false,
                      onChanged: (_) => _usernameEdited = true,
                      validator: (v) => isValidUsername(normalizeUsername(v ?? ''))
                          ? null
                          : '2-30 karakter: harf, rakam, nokta, tire',
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextFormField(
                      controller: _password,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Şifre (en az 8 karakter)'),
                      validator: (v) =>
                          (v ?? '').length < 8 ? 'Şifre en az 8 karakter olmalı' : null,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextFormField(
                      controller: _registrationCode,
                      decoration: const InputDecoration(
                        labelText: 'Kayıt kodu (size verildiyse)',
                      ),
                      autocorrect: false,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: AppSpacing.lg),
                      Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                    ],
                    const SizedBox(height: AppSpacing.xl),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Kaydı tamamla'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

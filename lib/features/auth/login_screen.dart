import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/supabase.dart';
import '../../core/text/normalize.dart';
import '../../core/theme/app_spacing.dart';
import 'session.dart';

/// Giriş ekranı. [resume]: cihazda kayıtlı oturum var; bilgiler gösterilir,
/// "Giriş yap" ile şifresiz devam edilir.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.resume = false});

  final bool resume;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  /// Kayıtlı oturumla devam: şifre alanında gerçek şifre yok, yer tutucu var.
  /// Kod, kullanıcı adı ya da şifre değişirse normal giriş yapılır.
  late bool _useSaved = widget.resume;
  static const _savedMarker = 'kayitli-oturum';

  @override
  void initState() {
    super.initState();
    if (widget.resume) _password.text = _savedMarker;
    Future.wait([loadLastBusinessCode(), loadLastUsername()]).then((values) async {
      var code = values[0];
      var user = values[1];
      if (widget.resume && (code == null || user == null)) {
        // Eski kurulum: bilgiler oturumdan.
        final staff = await ref.read(staffSessionProvider.future).catchError((_) => null);
        code ??= staff?.businessCode;
        user ??= staff?.username;
      }
      if (!mounted) return;
      setState(() {
        if (code != null && _code.text.isEmpty) _code.text = code;
        if (user != null && _username.text.isEmpty) _username.text = user;
        _lastCode = _code.text;
        _lastUser = _username.text;
      });
    });
    for (final c in [_code, _username]) {
      c.addListener(_fieldChanged);
    }
    _password.addListener(() {
      if (_useSaved && _password.text != _savedMarker) _leaveSaved(keepPassword: true);
    });
  }

  String? _lastCode;
  String? _lastUser;

  void _fieldChanged() {
    // İlk doldurma bitmeden değil, kullanıcı değiştirince.
    if (!_useSaved || _lastCode == null) return;
    if (_code.text != _lastCode || _username.text != _lastUser) _leaveSaved();
  }

  void _leaveSaved({bool keepPassword = false}) {
    setState(() {
      _useSaved = false;
      if (!keepPassword || _password.text.contains(_savedMarker)) {
        _password.text = _password.text.replaceAll(_savedMarker, '');
      }
    });
  }

  @override
  void dispose() {
    _code.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_useSaved) {
      final staff = await ref.read(staffSessionProvider.future).catchError((_) => null);
      if (!mounted) return;
      if (staff != null) {
        ref.read(sessionUnlockedProvider.notifier).unlock();
      } else {
        setState(() => _error = 'Oturumun süresi dolmuş. Şifrenizi yazıp tekrar deneyin.');
        _leaveSaved();
      }
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // Giriş başarılı olunca kayıtlı oturum ekranı tekrar gösterilmesin.
    ref.read(sessionUnlockedProvider.notifier).unlock();
    try {
      await signIn(
        businessCode: normalizeBusinessCode(_code.text),
        username: normalizeUsername(_username.text),
        password: _password.text,
      );
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _otherAccount() async {
    setState(() => _busy = true);
    try {
      await signOut();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _formKey,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'SEC POS',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xxl),
                      TextFormField(
                        controller: _code,
                        decoration: const InputDecoration(
                          labelText: 'İşletme kodu',
                          prefixIcon: Icon(Icons.storefront_outlined),
                        ),
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        validator: (v) => isValidBusinessCode(normalizeBusinessCode(v ?? ''))
                            ? null
                            : 'İşletme kodunu yazın',
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      TextFormField(
                        controller: _username,
                        decoration: const InputDecoration(
                          labelText: 'Kullanıcı adı',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        autocorrect: false,
                        autofillHints: const [AutofillHints.username],
                        textInputAction: TextInputAction.next,
                        validator: (v) => isValidUsername(normalizeUsername(v ?? ''))
                            ? null
                            : 'Kullanıcı adını yazın',
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      TextFormField(
                        controller: _password,
                        obscureText: _obscure || _useSaved,
                        obscuringCharacter: '•',
                        decoration: InputDecoration(
                          labelText: 'Şifre',
                          helperText: _useSaved ? 'Kayıtlı oturum: doğrudan "Giriş yap"a basın' : null,
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: _useSaved
                              ? null
                              : IconButton(
                                  icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                                  onPressed: () => setState(() => _obscure = !_obscure),
                                ),
                        ),
                        autofillHints: const [AutofillHints.password],
                        onFieldSubmitted: (_) => _submit(),
                        validator: (v) => (v ?? '').isEmpty ? 'Şifreyi yazın' : null,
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
                            : const Text('Giriş yap'),
                      ),
                      if (widget.resume) ...[
                        const SizedBox(height: AppSpacing.sm),
                        TextButton(
                          onPressed: _busy ? null : _otherAccount,
                          child: const Text('Başka hesapla giriş yap'),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      Text(
                        'Hesabınız yoksa işletmenizin yöneticisine başvurun.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/supabase.dart';
import '../../core/text/normalize.dart';
import '../../core/theme/app_spacing.dart';
import '../desktop/desktop_theme.dart';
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
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final form = _form(context);
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: DeskColors.frame),
        child: Stack(
          children: [
            // Arka planda yumuşak ışık halkaları.
            Positioned(right: -120, top: -80, child: _Glow(size: 380, color: Colors.white.withValues(alpha: 0.07))),
            Positioned(left: -90, bottom: -110, child: _Glow(size: 320, color: DeskColors.accent.withValues(alpha: 0.22))),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: wide
                      ? ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1000),
                          child: Row(
                            children: [
                              const Expanded(child: _BrandSide()),
                              const SizedBox(width: 64),
                              SizedBox(width: 420, child: form),
                            ],
                          ),
                        )
                      : ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Column(
                            children: [
                              const _BrandMark(),
                              const SizedBox(height: 28),
                              form,
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _field(String label, IconData icon, {String? helper, Widget? suffix}) => InputDecoration(
        labelText: label,
        helperText: helper,
        prefixIcon: Icon(icon, color: DeskColors.navyLight),
        suffixIcon: suffix,
        filled: true,
        fillColor: const Color(0xFFF6F3FA),
        border: const OutlineInputBorder(borderSide: BorderSide.none),
        enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Color(0xFFE6E0F0))),
        focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: DeskColors.accent, width: 1.6)),
      );

  Widget _form(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(32, 32, 32, 24),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(color: DeskColors.navyDeep.withValues(alpha: 0.45), blurRadius: 40, offset: const Offset(0, 18)),
        ],
      ),
      child: Form(
        key: _formKey,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.resume ? 'Tekrar hoş geldiniz' : 'Giriş yap',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: DeskColors.ink)),
              const SizedBox(height: 4),
              Text(
                widget.resume ? 'Kayıtlı oturumla devam etmek için Giriş yap\'a basın.' : 'İşletme kodunuz ve kullanıcı bilgilerinizle girin.',
                style: const TextStyle(fontSize: 13, color: DeskColors.muted),
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _code,
                decoration: _field('İşletme kodu', Icons.storefront_outlined),
                autocorrect: false,
                textInputAction: TextInputAction.next,
                validator: (v) => isValidBusinessCode(normalizeBusinessCode(v ?? '')) ? null : 'İşletme kodunu yazın',
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _username,
                decoration: _field('Kullanıcı adı', Icons.person_outline),
                autocorrect: false,
                autofillHints: const [AutofillHints.username],
                textInputAction: TextInputAction.next,
                validator: (v) => isValidUsername(normalizeUsername(v ?? '')) ? null : 'Kullanıcı adını yazın',
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                obscureText: _obscure || _useSaved,
                obscuringCharacter: '•',
                decoration: _field(
                  'Şifre',
                  Icons.lock_outline,
                  helper: _useSaved ? 'Kayıtlı oturum' : null,
                  suffix: _useSaved
                      ? const Icon(Icons.verified_user_outlined, color: DeskColors.green)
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
                const SizedBox(height: 14),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontSize: 13)),
              ],
              const SizedBox(height: 24),
              SizedBox(
                height: 54,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(colors: [DeskColors.accent, DeskColors.navy]),
                  ),
                  child: TextButton(
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('GİRİŞ YAP',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 1.5)),
                  ),
                ),
              ),
              if (widget.resume) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _busy ? null : _otherAccount,
                  child: const Text('Başka hesapla giriş yap'),
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                'Hesabınız yoksa işletmenizin yöneticisine başvurun.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: DeskColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      );
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return const Text.rich(
      TextSpan(
        children: [
          TextSpan(text: 'SEC ', style: TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: 'ADİSYON', style: TextStyle(fontWeight: FontWeight.w400, fontStyle: FontStyle.italic)),
        ],
      ),
      style: TextStyle(color: Colors.white, fontSize: 40, letterSpacing: 1),
    );
  }
}

class _BrandSide extends StatelessWidget {
  const _BrandSide();

  @override
  Widget build(BuildContext context) {
    final soft = Colors.white.withValues(alpha: 0.8);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _BrandMark(),
        const SizedBox(height: 18),
        const Text(
          'Masalar, siparişler, mutfak ve kasa\ntek ekranda.',
          style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w300, height: 1.3),
        ),
        const SizedBox(height: 28),
        for (final (icon, text) in const [
          (Icons.table_restaurant_rounded, 'Canlı masa durumu'),
          (Icons.qr_code_2_rounded, 'QR menü, garson çağırma ve QR sipariş'),
          (Icons.print_rounded, 'Mutfak, bar ve hesap fişi'),
          (Icons.bar_chart_rounded, 'Anlık raporlar'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Icon(icon, color: soft, size: 20),
                const SizedBox(width: 12),
                Text(text, style: TextStyle(color: soft, fontSize: 14)),
              ],
            ),
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../settings/settings_widgets.dart';

class PaymentRequest {
  const PaymentRequest({
    required this.method,
    required this.amountKurus,
    required this.tipKurus,
    this.accountId,
  });

  final PaymentMethod method;
  final int amountKurus;
  final int tipKurus;
  final String? accountId;
}

/// Hesabı kapat / ödeme al: büyük kalan tutar, yöntem kartları, hızlı
/// bölme, nakitte hızlı para ve para üstü, bahşiş.
/// [fixedAmountKurus] verilirse (kalem seçerek ödeme) tutar değiştirilemez.
/// [initialKind] verilirse o türdeki ilk yöntem seçili gelir (ör. cariye aktar).
Future<PaymentRequest?> showPaymentSheet(
  BuildContext context, {
  required int remainingKurus,
  int? fixedAmountKurus,
  PaymentKind? initialKind,
  String title = 'Hesabı Kapat',
}) {
  return showAppSheet<PaymentRequest>(
    context: context,
    builder: (_) => _PaymentSheet(
      title: title,
      remainingKurus: remainingKurus,
      fixedAmountKurus: fixedAmountKurus,
      initialKind: initialKind,
    ),
  );
}

IconData _kindIcon(PaymentKind kind) => switch (kind) {
      PaymentKind.cash => Icons.payments_rounded,
      PaymentKind.card => Icons.credit_card_rounded,
      PaymentKind.account => Icons.account_balance_wallet_rounded,
      PaymentKind.other => Icons.more_horiz_rounded,
    };

class _PaymentSheet extends ConsumerStatefulWidget {
  const _PaymentSheet({
    required this.title,
    required this.remainingKurus,
    required this.fixedAmountKurus,
    required this.initialKind,
  });

  final String title;
  final int remainingKurus;
  final int? fixedAmountKurus;
  final PaymentKind? initialKind;

  @override
  ConsumerState<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends ConsumerState<_PaymentSheet> {
  late final _amount = TextEditingController(
    text: kurusToInput(widget.fixedAmountKurus ?? widget.remainingKurus),
  );
  final _tip = TextEditingController();
  final _received = TextEditingController();
  PaymentMethod? _method;
  String? _accountId;
  int _people = 1;
  bool _showTip = false;
  String? _error;

  bool get _fixed => widget.fixedAmountKurus != null;
  int get _remaining => widget.remainingKurus;

  @override
  void dispose() {
    _amount.dispose();
    _tip.dispose();
    _received.dispose();
    super.dispose();
  }

  void _split(int people) {
    if (people < 1) return;
    // Kişi başı yukarı yuvarlanır; son kişi kalanı öder.
    final share = (_remaining + people - 1) ~/ people;
    setState(() {
      _people = people;
      _amount.text = kurusToInput(share > _remaining ? _remaining : share);
      _error = null;
    });
  }

  void _submit() {
    final method = _method;
    if (method == null) {
      setState(() => _error = 'Ödeme yöntemini seçin');
      return;
    }
    final amount = _fixed ? widget.fixedAmountKurus! : parseKurus(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Tutarı yazın');
      return;
    }
    if (amount > _remaining) {
      setState(() => _error = 'Tutar kalan tutardan (${formatKurus(_remaining)}) büyük olamaz');
      return;
    }
    final tip = _tip.text.trim().isEmpty ? 0 : parseKurus(_tip.text);
    if (tip == null) {
      setState(() => _error = 'Bahşiş tutarı hatalı');
      return;
    }
    if (method.kind == PaymentKind.account && _accountId == null) {
      setState(() => _error = 'Cari hesabı seçin');
      return;
    }
    Navigator.of(context).pop(PaymentRequest(
      method: method,
      amountKurus: amount,
      tipKurus: tip,
      accountId: method.kind == PaymentKind.account ? _accountId : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final methods = ref.watch(paymentMethodsProvider).value ?? const <PaymentMethod>[];
    final accounts = ref.watch(customerAccountsProvider).value ?? const <CustomerAccount>[];

    if (_method == null && methods.isNotEmpty) {
      _method = widget.initialKind == null
          ? methods.first
          : methods.where((m) => m.kind == widget.initialKind).firstOrNull ?? methods.first;
    }

    final amount = _fixed ? widget.fixedAmountKurus : parseKurus(_amount.text);
    final tip = parseKurus(_tip.text) ?? 0;
    final received = parseKurus(_received.text);
    final due = (amount ?? 0) + tip;
    final change = received == null ? null : received - due;
    final isCash = _method?.kind == PaymentKind.cash;
    final afterPayment = _remaining - (amount ?? 0);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.lg, AppSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: Text(widget.title,
                      style: theme.textTheme.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                SheetCloseButton(onPressed: () => Navigator.of(context).pop()),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Kalan tutar kartı
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
                    decoration: BoxDecoration(
                      gradient: AppColors.orangeGradient,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: AppColors.orangeGlow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _fixed ? 'SEÇİLEN KALEMLER' : 'KALAN TUTAR',
                          style: const TextStyle(color: Colors.white70, letterSpacing: 1.2, fontSize: 12, fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          alignment: Alignment.centerLeft,
                          fit: BoxFit.scaleDown,
                          child: Text(
                            formatKurus(_fixed ? widget.fixedAmountKurus! : _remaining),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        if (_fixed)
                          Text('Masada kalan: ${formatKurus(_remaining)}',
                              style: const TextStyle(color: Colors.white, fontSize: 12)),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  const _Label('Ödeme yöntemi'),
                  if (methods.isEmpty)
                    const Text('Ödeme yöntemi yok. Ayarlar > Ödeme Yöntemleri.')
                  else
                    GridView.count(
                      crossAxisCount: methods.length == 1 ? 1 : (methods.length == 2 ? 2 : 3),
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: AppSpacing.sm,
                      crossAxisSpacing: AppSpacing.sm,
                      childAspectRatio: 1.25,
                      children: [
                        for (final m in methods)
                          _MethodCard(
                            method: m,
                            selected: _method?.id == m.id,
                            onTap: () => setState(() {
                              _method = m;
                              _error = null;
                            }),
                          ),
                      ],
                    ),
                  if (_method?.kind == PaymentKind.account) ...[
                    const SizedBox(height: AppSpacing.lg),
                    if (accounts.isEmpty)
                      const Text('Cari hesap yok. Ayarlar > Cari Hesaplar.')
                    else
                      PickerField<CustomerAccount>(
                        label: 'Cari hesap',
                        value: accounts.where((a) => a.id == _accountId).firstOrNull,
                        options: accounts,
                        optionLabel: (a) => '${a.name} · bakiye ${formatKurus(a.balanceKurus)}',
                        hint: 'Cari seçin',
                        onChanged: (a) => setState(() => _accountId = a?.id),
                      ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  const _Label('Alınan tutar'),
                  TextField(
                    controller: _amount,
                    enabled: !_fixed,
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                    decoration: roundedInput(null).copyWith(suffixText: '₺'),
                    onChanged: (_) => setState(() => _error = null),
                  ),
                  if (!_fixed) ...[
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        _QuickChip(label: 'Tamamı', selected: _people == 1, onTap: () => _split(1)),
                        for (final n in const [2, 3, 4])
                          _QuickChip(label: '1/$n', selected: _people == n, onTap: () => _split(n)),
                        _Stepper(
                          value: _people,
                          onMinus: _people > 1 ? () => _split(_people - 1) : null,
                          onPlus: () => _split(_people + 1),
                        ),
                      ],
                    ),
                    if (_people > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Text(
                          '$_people kişiye eşit bölündü · kişi başı ${formatKurus((_remaining + _people - 1) ~/ _people)}',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ),
                  ],
                  if (isCash) ...[
                    const SizedBox(height: AppSpacing.lg),
                    const _Label('Müşteriden alınan nakit'),
                    TextField(
                      controller: _received,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                      decoration: roundedInput('Para üstü için').copyWith(suffixText: '₺'),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        _QuickChip(
                          label: 'Tam',
                          selected: false,
                          onTap: () => setState(() => _received.text = kurusToInput(due)),
                        ),
                        for (final bill in const [100, 200, 500, 1000])
                          _QuickChip(
                            label: '$bill ₺',
                            selected: false,
                            onTap: () => setState(() => _received.text = '$bill'),
                          ),
                      ],
                    ),
                    if (change != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        decoration: BoxDecoration(
                          color: (change >= 0 ? AppColors.green : AppColors.red).withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: change >= 0 ? AppColors.green : AppColors.red, width: 1.5),
                        ),
                        child: Row(
                          children: [
                            Text(
                              change >= 0 ? 'Para üstü' : 'Eksik',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: change >= 0 ? AppColors.green : AppColors.red,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              formatKurus(change.abs()),
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: change >= 0 ? AppColors.green : AppColors.red,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: AppSpacing.md),
                  if (!_showTip)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _showTip = true),
                        icon: const Icon(Icons.volunteer_activism_outlined),
                        label: const Text('Bahşiş ekle'),
                      ),
                    )
                  else ...[
                    const _Label('Bahşiş'),
                    TextField(
                      controller: _tip,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: roundedInput('0').copyWith(suffixText: '₺'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                  if (!_fixed && amount != null && amount > 0 && afterPayment > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.md),
                      child: Text(
                        'Bu ödemeden sonra masada ${formatKurus(afterPayment)} kalacak.',
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.md),
                      child: Text(_error!, style: const TextStyle(color: AppColors.red, fontWeight: FontWeight.w600)),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.lg),
              child: SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: _submit,
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  icon: Icon(_method == null ? Icons.check_circle : _kindIcon(_method!.kind)),
                  label: FittedBox(
                    child: Text(
                      amount == null
                          ? 'Ödemeyi Al'
                          : (afterPayment <= 0 ? 'Hesabı Kapat · ' : 'Ödemeyi Al · ') + formatKurus(amount),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Color(0xFF374151))),
    );
  }
}

class _MethodCard extends StatelessWidget {
  const _MethodCard({required this.method, required this.selected, required this.onTap});

  final PaymentMethod method;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary.withValues(alpha: 0.10) : AppColors.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border, width: selected ? 2.5 : 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_kindIcon(method.kind), size: 30, color: selected ? AppColors.primaryDeep : AppColors.ink),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      method.name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                        color: selected ? AppColors.primaryDeep : AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Positioned(
                top: 8,
                right: 8,
                child: Icon(Icons.check_circle, size: 20, color: AppColors.primary),
              ),
          ],
        ),
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
        decoration: BoxDecoration(
          color: selected ? null : AppColors.background,
          gradient: selected ? AppColors.orangeGradient : null,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: selected ? Colors.transparent : AppColors.border, width: 1.5),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            color: selected ? Colors.white : AppColors.ink,
          ),
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onMinus, required this.onPlus});

  final int value;
  final VoidCallback? onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.border, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove), onPressed: onMinus),
          Text('$value kişi', style: const TextStyle(fontWeight: FontWeight.w700)),
          IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.add), onPressed: onPlus),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/models.dart';
import '../../data/providers.dart';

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

/// Ödeme alma: yöntem, tutar, eşit bölme, bahşiş, para üstü.
/// [fixedAmountKurus] verilirse (kalem seçerek ödeme) tutar değiştirilemez.
/// [initialKind] verilirse o türdeki ilk yöntem seçili gelir (ör. cariye aktar).
Future<PaymentRequest?> showPaymentSheet(
  BuildContext context, {
  required int remainingKurus,
  int? fixedAmountKurus,
  PaymentKind? initialKind,
  String title = 'Ödeme al',
}) {
  return showModalBottomSheet<PaymentRequest>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(sheetContext).viewInsets.bottom),
      child: _PaymentSheet(
        title: title,
        remainingKurus: remainingKurus,
        fixedAmountKurus: fixedAmountKurus,
        initialKind: initialKind,
      ),
    ),
  );
}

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
  String? _error;

  bool get _fixed => widget.fixedAmountKurus != null;

  @override
  void dispose() {
    _amount.dispose();
    _tip.dispose();
    _received.dispose();
    super.dispose();
  }

  void _setPeople(int people) {
    if (people < 1) return;
    final remaining = widget.remainingKurus;
    // Kişi başı yukarı yuvarlanır; son kişi kalanı öder.
    final share = (remaining + people - 1) ~/ people;
    setState(() {
      _people = people;
      _amount.text = kurusToInput(share > remaining ? remaining : share);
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
    if (amount > widget.remainingKurus) {
      setState(() => _error = 'Tutar kalan tutardan (${formatKurus(widget.remainingKurus)}) büyük olamaz');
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
      final initial = widget.initialKind == null
          ? methods.first
          : methods.where((m) => m.kind == widget.initialKind).firstOrNull;
      if (initial != null) _method = initial;
    }

    final amount = _fixed ? widget.fixedAmountKurus : parseKurus(_amount.text);
    final tip = parseKurus(_tip.text) ?? 0;
    final received = parseKurus(_received.text);
    final change = received == null || amount == null ? null : received - amount - tip;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: theme.textTheme.titleLarge),
            Text('Kalan: ${formatKurus(widget.remainingKurus)}', style: theme.textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.lg),
            if (methods.isEmpty)
              const Text('Ödeme yöntemi yok. Sol menü > Ödeme yöntemleri.')
            else
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final m in methods)
                    ChoiceChip(
                      label: Text(m.name),
                      selected: _method?.id == m.id,
                      onSelected: (_) => setState(() {
                        _method = m;
                        _error = null;
                      }),
                    ),
                ],
              ),
            if (_method?.kind == PaymentKind.account) ...[
              const SizedBox(height: AppSpacing.md),
              if (accounts.isEmpty)
                const Text('Cari hesap yok. Sol menü > Cari hesaplar.')
              else
                DropdownButtonFormField<String>(
                  initialValue: _accountId,
                  decoration: const InputDecoration(labelText: 'Cari hesap'),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(
                        value: a.id,
                        child: Text('${a.name} (${formatKurus(a.balanceKurus)})'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                ),
            ],
            const SizedBox(height: AppSpacing.lg),
            TextField(
              controller: _amount,
              enabled: !_fixed,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: _fixed ? 'Seçilen kalemlerin tutarı' : 'Tutar',
                suffixText: '₺',
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (!_fixed) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  const Text('Eşit böl:'),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: _people > 1 ? () => _setPeople(_people - 1) : null,
                  ),
                  Text('$_people kişi', style: theme.textTheme.titleSmall),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () => _setPeople(_people + 1),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => setState(() {
                      _people = 1;
                      _amount.text = kurusToInput(widget.remainingKurus);
                    }),
                    child: const Text('Tamamı'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _tip,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Bahşiş (isteğe bağlı)', suffixText: '₺'),
              onChanged: (_) => setState(() {}),
            ),
            if (_method?.kind == PaymentKind.cash) ...[
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _received,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Alınan nakit (para üstü için)',
                  suffixText: '₺',
                  helperText: change == null
                      ? null
                      : change >= 0
                          ? 'Para üstü: ${formatKurus(change)}'
                          : 'Eksik: ${formatKurus(-change)}',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: _submit,
              child: Text(
                amount == null ? 'Ödemeyi kaydet' : 'Ödemeyi kaydet · ${formatKurus(amount)}',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

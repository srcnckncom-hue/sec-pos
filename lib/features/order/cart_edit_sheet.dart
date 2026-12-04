import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../core/supabase/menu_images.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/order_models.dart';

/// Adet tuş takımı (telefonda alttan, bilgisayarda ortada): "CORONA - Adet".
Future<int?> showQuantityPad(BuildContext context, {required String title, int initial = 0, int max = 999}) async {
  final text = await showAppSheet<String>(
    context: context,
    builder: (context) => _NumberPad(title: '$title - Adet', initial: '$initial', decimal: false, max: max),
  );
  final value = int.tryParse(text ?? '');
  return value == null || value <= 0 ? null : value;
}

/// Fiyat tuş takımı (virgüllü): "CORONA - Fiyat". Kuruş döndürür.
Future<int?> showPricePad(BuildContext context, {required String title, required int initialKurus}) async {
  final text = await showAppSheet<String>(
    context: context,
    builder: (context) => _NumberPad(
      title: '$title - Fiyat',
      initial: kurusToInput(initialKurus),
      decimal: true,
      max: 1000000,
      suffix: ' ₺',
    ),
  );
  if (text == null) return null;
  return parseKurus(text);
}

class _NumberPad extends StatefulWidget {
  const _NumberPad({
    required this.title,
    required this.initial,
    required this.decimal,
    required this.max,
    this.suffix = '',
  });

  final String title;
  final String initial;
  final bool decimal;
  final int max;
  final String suffix;

  @override
  State<_NumberPad> createState() => _NumberPadState();
}

class _NumberPadState extends State<_NumberPad> {
  // İlk tuşta eski değerin yerine yazılır.
  String _text = '';
  bool _fresh = true;

  String get _shown => _fresh ? widget.initial : (_text.isEmpty ? '0' : _text);

  double? get _value => double.tryParse(_shown.replaceAll('.', '').replaceAll(',', '.'));

  void _press(String key) {
    setState(() {
      if (_fresh) {
        _text = '';
        _fresh = false;
      }
      if (key == ',') {
        if (!widget.decimal || _text.contains(',')) return;
        _text = _text.isEmpty ? '0,' : '$_text,';
        return;
      }
      if (_text.contains(',') && _text.split(',')[1].length + key.length > 2) return;
      var next = _text + key;
      if (!next.contains(',')) next = next.replaceFirst(RegExp(r'^0+(?=\d)'), '');
      if (next.replaceAll('0', '').isEmpty && !next.contains(',')) next = '0';
      final v = double.tryParse(next.replaceAll(',', '.'));
      if (v != null && v <= widget.max) _text = next;
    });
  }

  void _delete() => setState(() {
        if (_fresh) {
          _fresh = false;
          _text = widget.initial;
        }
        if (_text.isNotEmpty) _text = _text.substring(0, _text.length - 1);
      });

  @override
  Widget build(BuildContext context) {
    final value = _value ?? 0;
    final ok = widget.decimal ? value >= 0 : value > 0;
    Widget key(String label) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: SizedBox(
              height: 60,
              child: label.isEmpty
                  ? null
                  : OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.ink,
                        side: const BorderSide(color: Color(0xFF8E97A3)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () => _press(label),
                      child: Text(label, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w500)),
                    ),
            ),
          ),
        );

    return AppSheet(
      title: Text(widget.title),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 68,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F2F5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              '$_shown${widget.suffix}',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w600,
                color: _fresh ? AppColors.muted : AppColors.ink,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            height: 46,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.red,
                backgroundColor: AppColors.red.withValues(alpha: 0.1),
                side: BorderSide(color: AppColors.red.withValues(alpha: 0.35)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _delete,
              icon: const Icon(Icons.backspace_rounded),
              label: const Text('Sil'),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(children: [for (final k in row) key(k)]),
          Row(children: [key('00'), key('0'), key(widget.decimal ? ',' : '')]),
        ],
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('İptal')),
        FilledButton(
          onPressed: ok ? () => Navigator.of(context).pop(_shown) : null,
          child: const Text('Tamam'),
        ),
      ],
    );
  }
}

/// Sepetteki ürünü düzenleme: adet, hızlı adet, sipariş notu, ekstra ücret.
/// Kaydet ile [line] güncellenir ve true döner.
Future<bool> showCartLineEditor(BuildContext context, CartLine line, {bool canEditPrice = false}) async {
  final saved = await showAppSheet<bool>(
    context: context,
    builder: (context) => _CartLineEditor(line: line, canEditPrice: canEditPrice),
  );
  return saved ?? false;
}

class _CartLineEditor extends StatefulWidget {
  const _CartLineEditor({required this.line, required this.canEditPrice});

  final CartLine line;
  final bool canEditPrice;

  @override
  State<_CartLineEditor> createState() => _CartLineEditorState();
}

class _CartLineEditorState extends State<_CartLineEditor> {
  late int _quantity = widget.line.quantity;
  late int? _customPrice = widget.line.customPriceKurus;
  late final _note = TextEditingController(text: widget.line.note ?? '');
  late final _extra = TextEditingController(
    text: widget.line.extraKurus > 0 ? kurusToInput(widget.line.extraKurus) : '',
  );
  String? _extraError;

  int get _extraKurus => _extra.text.trim().isEmpty ? 0 : (parseKurus(_extra.text) ?? -1);
  int get _base => _customPrice ?? widget.line.item.priceKurus;
  int get _total => (_base + (_extraKurus < 0 ? 0 : _extraKurus)) * _quantity;

  Future<void> _pricePad() async {
    final value = await showPricePad(context, title: widget.line.item.name, initialKurus: _base);
    if (value != null && mounted) {
      setState(() => _customPrice = value == widget.line.item.priceKurus ? null : value);
    }
  }

  @override
  void dispose() {
    _note.dispose();
    _extra.dispose();
    super.dispose();
  }

  Future<void> _pad() async {
    final value = await showQuantityPad(context, title: widget.line.item.name, initial: _quantity);
    if (value != null && mounted) setState(() => _quantity = value);
  }

  void _save() {
    final extra = _extraKurus;
    if (extra < 0) {
      setState(() => _extraError = 'Tutarı kontrol edin (ör. 20 ya da 12,50)');
      return;
    }
    widget.line
      ..quantity = _quantity
      ..note = _note.text.trim().isEmpty ? null : _note.text.trim()
      ..extraKurus = extra
      ..customPriceKurus = _customPrice;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.line.item;
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(16));
    return AppSheet(
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: ClipOval(
              child: SizedBox(width: 120, height: 120, child: MenuImage(path: item.imagePath, name: item.name)),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(item.name,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, height: 1.1)),
          const SizedBox(height: 4),
          Center(
            child: TextButton.icon(
              onPressed: widget.canEditPrice ? _pricePad : null,
              icon: Icon(widget.canEditPrice ? Icons.edit_rounded : Icons.sell_outlined, size: 16),
              label: Text(
                _customPrice == null
                    ? 'Fiyat ${formatKurus(item.priceKurus)}'
                    : 'Fiyat ${formatKurus(_customPrice!)} (menüde ${formatKurus(item.priceKurus)})',
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              SizedBox(
                width: 72,
                height: 72,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  onPressed: _quantity > 1 ? () => setState(() => _quantity--) : null,
                  child: const Icon(Icons.remove_rounded, size: 30),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: SizedBox(
                  height: 72,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.ink,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    onPressed: _pad,
                    child: Text('$_quantity', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              SizedBox(
                width: 72,
                height: 72,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  onPressed: _quantity < 999 ? () => setState(() => _quantity++) : null,
                  child: const Icon(Icons.add_rounded, size: 30),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              for (var n = 1; n <= 5; n++) ...[
                if (n > 1) const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: SizedBox(
                    height: 56,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        backgroundColor: _quantity == n ? AppColors.primary : AppColors.primary.withValues(alpha: 0.12),
                        foregroundColor: _quantity == n ? Colors.white : AppColors.primaryDeep,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () => setState(() => _quantity = n),
                      child: Text('$n', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _note,
            minLines: 3,
            maxLines: 4,
            maxLength: 200,
            decoration: InputDecoration(hintText: 'Sipariş Notu', border: border, counterText: ''),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _extra,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() => _extraError = null),
            decoration: InputDecoration(
              hintText: 'Ekstra Ücret',
              helperText: 'Birim fiyata eklenir; yalnız bu sipariş için.',
              errorText: _extraError,
              suffixText: '₺',
              border: border,
            ),
          ),
        ],
      ),
      actions: [
        FilledButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.check_rounded),
          label: Text('Kaydet (${formatKurus(_total)})'),
        ),
      ],
    );
  }
}

/// Gönderilmiş kalem düzenleme sonucu: adet/fiyat değişikliği ya da bir işlem.
class OrderLineEdit {
  const OrderLineEdit({required this.quantity, this.priceKurus, this.action});

  final int quantity;

  /// Değiştiyse yeni birim fiyat.
  final int? priceKurus;

  /// 'served', 'complimentary', 'discount', 'cancel' (seçildiyse adet/fiyat uygulanmaz).
  final String? action;
}

/// Gönderilmiş kalem: sepetteki düzenleme penceresiyle aynı görünüm
/// (fotoğraf, ad, fiyat, − adet +, hızlı adet) + kalem işlemleri.
Future<OrderLineEdit?> showOrderLineEditor(
  BuildContext context, {
  required OrderLine line,
  MenuItem? item,
  required bool canManage,
}) {
  return showAppSheet<OrderLineEdit>(
    context: context,
    builder: (context) => _OrderLineEditor(line: line, item: item, canManage: canManage),
  );
}

class _OrderLineEditor extends StatefulWidget {
  const _OrderLineEditor({required this.line, required this.item, required this.canManage});

  final OrderLine line;
  final MenuItem? item;
  final bool canManage;

  @override
  State<_OrderLineEditor> createState() => _OrderLineEditorState();
}

class _OrderLineEditorState extends State<_OrderLineEditor> {
  late int _quantity = widget.line.quantity;
  late int _price = widget.line.unitPriceKurus;

  OrderLine get _line => widget.line;
  bool get _paid => _line.paidQuantity > 0;
  bool get _canPrice => widget.canManage && !_paid;

  /// Garson adedi azaltamaz (iptal yetkisi); ödenen adedin altına inilemez.
  int get _minQuantity => widget.canManage ? (_line.paidQuantity > 0 ? _line.paidQuantity : 1) : _line.quantity;

  Future<void> _pad() async {
    final value = await showQuantityPad(context, title: _line.name, initial: _quantity);
    if (value != null && mounted) setState(() => _quantity = value < _minQuantity ? _minQuantity : value);
  }

  Future<void> _pricePad() async {
    final value = await showPricePad(context, title: _line.name, initialKurus: _price);
    if (value != null && mounted) setState(() => _price = value);
  }

  void _save() {
    Navigator.of(context).pop(OrderLineEdit(
      quantity: _quantity,
      priceKurus: _price == _line.unitPriceKurus ? null : _price,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final name = _line.name;
    final menuPrice = widget.item?.priceKurus;
    final total = _line.isComplimentary ? 0 : _price * _quantity - _line.discountKurus;
    Widget action(String id, IconData icon, String label, {Color? color}) => OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 44),
            foregroundColor: color ?? AppColors.ink,
            side: BorderSide(color: (color ?? AppColors.border).withValues(alpha: color == null ? 1 : 0.5)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: () => Navigator.of(context).pop(OrderLineEdit(quantity: _line.quantity, action: id)),
          icon: Icon(icon, size: 18),
          label: Text(label, style: const TextStyle(fontSize: 13)),
        );

    return AppSheet(
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: ClipOval(
              child: SizedBox(
                width: 110,
                height: 110,
                child: MenuImage(path: widget.item?.imagePath, name: name),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(name,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, height: 1.1)),
          Center(
            child: TextButton.icon(
              onPressed: _canPrice ? _pricePad : null,
              icon: Icon(_canPrice ? Icons.edit_rounded : Icons.sell_outlined, size: 16),
              label: Text(
                [
                  'Fiyat ${formatKurus(_price)}',
                  if (menuPrice != null && menuPrice != _price) '(menüde ${formatKurus(menuPrice)})',
                ].join(' '),
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ),
          if (_line.note != null && _line.note!.isNotEmpty)
            Text('Not: ${_line.note}', textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
          if (_paid)
            Text('${_line.paidQuantity} adedi ödendi',
                textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: _quantity > _minQuantity ? () => setState(() => _quantity--) : null,
                  child: const Icon(Icons.remove_rounded, size: 28),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: SizedBox(
                  height: 64,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.ink,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: _pad,
                    child: Text('$_quantity', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              SizedBox(
                width: 64,
                height: 64,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: _quantity < 999 ? () => setState(() => _quantity++) : null,
                  child: const Icon(Icons.add_rounded, size: 28),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              for (var n = 1; n <= 5; n++) ...[
                if (n > 1) const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        backgroundColor: _quantity == n ? AppColors.primary : AppColors.primary.withValues(alpha: 0.12),
                        foregroundColor: _quantity == n ? Colors.white : AppColors.primaryDeep,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: n < _minQuantity ? null : () => setState(() => _quantity = n),
                      child: Text('$n', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.center,
            children: [
              if (_line.status != ItemStatus.served) action('served', Icons.room_service_outlined, 'Servis edildi'),
              if (widget.canManage && !_paid)
                action('complimentary', Icons.card_giftcard, _line.isComplimentary ? 'İkramı kaldır' : 'İkram'),
              if (widget.canManage && !_paid && !_line.isComplimentary)
                action('discount', Icons.percent, _line.discountKurus > 0 ? 'İndirimi değiştir' : 'İndirim'),
              if (widget.canManage && _line.unpaidQuantity > 0)
                action('cancel', Icons.cancel_outlined, 'İptal et', color: AppColors.red),
            ],
          ),
        ],
      ),
      actions: [
        FilledButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.check_rounded),
          label: Text('Kaydet (${formatKurus(total < 0 ? 0 : total)})'),
        ),
      ],
    );
  }
}

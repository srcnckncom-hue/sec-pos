import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../core/supabase/menu_images.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/order_models.dart';

/// Adet tuş takımı (alttan açılır): "CORONA - Adet". Seçilen adedi döndürür.
Future<int?> showQuantityPad(BuildContext context, {required String title, int initial = 0, int max = 999}) {
  return showAppSheet<int>(
    context: context,
    builder: (context) => _QuantityPad(title: title, initial: initial, max: max),
  );
}

class _QuantityPad extends StatefulWidget {
  const _QuantityPad({required this.title, required this.initial, required this.max});

  final String title;
  final int initial;
  final int max;

  @override
  State<_QuantityPad> createState() => _QuantityPadState();
}

class _QuantityPadState extends State<_QuantityPad> {
  // İlk tuşta eski değerin yerine yazılır.
  String _text = '';
  bool _fresh = true;

  String get _shown => _text.isEmpty ? (_fresh ? '${widget.initial}' : '0') : _text;

  void _press(String key) {
    setState(() {
      if (_fresh) {
        _text = '';
        _fresh = false;
      }
      final next = (_text + key).replaceFirst(RegExp(r'^0+'), '');
      if (next.isEmpty) {
        _text = '';
      } else if ((int.tryParse(next) ?? widget.max + 1) <= widget.max) {
        _text = next;
      }
    });
  }

  void _delete() => setState(() {
        _fresh = false;
        if (_text.isNotEmpty) _text = _text.substring(0, _text.length - 1);
      });

  @override
  Widget build(BuildContext context) {
    final value = int.tryParse(_shown) ?? 0;
    Widget key(String label) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: SizedBox(
              height: 64,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.ink,
                  side: const BorderSide(color: Color(0xFF8E97A3)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => _press(label),
                child: Text(label, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600)),
              ),
            ),
          ),
        );

    return AppSheet(
      title: Text('${widget.title} - Adet'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 76,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F2F5),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              _shown,
              style: TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.w700,
                color: _fresh ? AppColors.muted : AppColors.ink,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.red,
                backgroundColor: AppColors.red.withValues(alpha: 0.1),
                side: BorderSide(color: AppColors.red.withValues(alpha: 0.35)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _delete,
              icon: const Icon(Icons.backspace_rounded),
              label: const Text('Sil', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(children: [for (final k in row) key(k)]),
          Row(children: [key('00'), key('0'), const Expanded(child: SizedBox())]),
        ],
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('İptal')),
        FilledButton(
          onPressed: value <= 0 ? null : () => Navigator.of(context).pop(value),
          child: const Text('Tamam'),
        ),
      ],
    );
  }
}

/// Sepetteki ürünü düzenleme: adet, hızlı adet, sipariş notu, ekstra ücret.
/// Kaydet ile [line] güncellenir ve true döner.
Future<bool> showCartLineEditor(BuildContext context, CartLine line) async {
  final saved = await showAppSheet<bool>(
    context: context,
    builder: (context) => _CartLineEditor(line: line),
  );
  return saved ?? false;
}

class _CartLineEditor extends StatefulWidget {
  const _CartLineEditor({required this.line});

  final CartLine line;

  @override
  State<_CartLineEditor> createState() => _CartLineEditorState();
}

class _CartLineEditorState extends State<_CartLineEditor> {
  late int _quantity = widget.line.quantity;
  late final _note = TextEditingController(text: widget.line.note ?? '');
  late final _extra = TextEditingController(
    text: widget.line.extraKurus > 0 ? kurusToInput(widget.line.extraKurus) : '',
  );
  String? _extraError;

  int get _extraKurus => _extra.text.trim().isEmpty ? 0 : (parseKurus(_extra.text) ?? -1);
  int get _total => (widget.line.item.priceKurus + (_extraKurus < 0 ? 0 : _extraKurus)) * _quantity;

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
      ..extraKurus = extra;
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
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, height: 1.1)),
          const SizedBox(height: 4),
          Text('Fiyat ${formatKurus(item.priceKurus)}',
              textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted, fontSize: 15)),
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

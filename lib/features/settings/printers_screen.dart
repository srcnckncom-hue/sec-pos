import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/supabase/supabase.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/settings_data.dart';
import '../auth/session.dart';
import 'settings_widgets.dart';

const _deviceAutoPrintKey = 'device_manages_auto_print';

/// Yazıcılar: yazıcı listesi, kategoriye göre yazıcı atama, otomatik
/// yazdırma seçimleri ve fiş ayarları. (Cihazdan yazıcıya gerçek çıktı
/// bir sonraki sürümde; ayarlar şimdiden kaydedilir.)
class PrintersScreen extends ConsumerStatefulWidget {
  const PrintersScreen({super.key});

  @override
  ConsumerState<PrintersScreen> createState() => _PrintersScreenState();
}

class _PrintersScreenState extends ConsumerState<PrintersScreen> {
  bool _deviceAuto = false;
  BusinessSettings? _draft;
  final _wait = TextEditingController();
  final _logo = TextEditingController();
  final _footer = TextEditingController();
  bool _busy = false;

  String get _businessId => ref.read(staffSessionProvider).requireValue!.businessId;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _deviceAuto = p.getBool(_deviceAutoPrintKey) ?? false);
    });
  }

  @override
  void dispose() {
    _wait.dispose();
    _logo.dispose();
    _footer.dispose();
    super.dispose();
  }

  void _load(BusinessSettings s) {
    if (_draft != null) return;
    _draft = s;
    _wait.text = '${s.printerWaitSeconds}';
    _logo.text = s.receiptLogoUrl ?? '';
    _footer.text = s.receiptFooter ?? '';
  }

  Future<void> _saveSetting(Map<String, Object?> values) async {
    final ok = await runAction(context, () => saveBusinessSettings(_businessId, values));
    if (ok) ref.invalidate(businessSettingsProvider);
  }

  Future<void> _saveReceipt(BusinessSettings d) async {
    final wait = int.tryParse(_wait.text.trim());
    if (wait == null || wait < 1 || wait > 60) {
      showMessage(context, 'Bekleme süresi 1-60 saniye olmalı');
      return;
    }
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      () => saveBusinessSettings(_businessId, {
        'printer_wait_seconds': wait,
        'hide_order_notes': d.hideOrderNotes,
        'hide_item_options': d.hideItemOptions,
        'show_qr_on_delivery': d.showQrOnDelivery,
        'show_customer_order_count': d.showCustomerOrderCount,
        'hide_prices': d.hidePrices,
        'receipt_logo_url': _logo.text.trim().isEmpty ? null : _logo.text.trim(),
        'receipt_footer': _footer.text.trim().isEmpty ? null : _footer.text.trim(),
      }),
      success: 'Fiş ayarları kaydedildi',
    );
    if (mounted) setState(() => _busy = false);
    if (ok) ref.invalidate(businessSettingsProvider);
  }

  Future<void> _editPrinter({Printer? printer, int nextOrder = 0}) async {
    final result = await showAppSheet<_PrinterEdit>(
      context: context,
      builder: (_) => _PrinterSheet(printer: printer),
    );
    if (result == null || !mounted) return;
    if (result.delete && printer != null) {
      final confirmed = await confirmDialog(
        context,
        title: 'Yazıcıyı sil',
        message: '"${printer.name}" silinsin mi? Kategori atamaları da kaldırılır.',
      );
      if (!confirmed || !mounted) return;
      final ok = await runAction(context, () async {
        await supabase.from('category_printers').delete().eq('printer_id', printer.id);
        await supabase.from('printers').update({'active': false}).eq('id', printer.id);
      });
      if (ok) _reloadAll();
      return;
    }
    final values = {
      'name': result.name,
      'connection': result.connection,
      'address': result.address,
      'port': result.port,
      'paper_width': result.paperWidth,
    };
    final ok = await runAction(context, () async {
      if (printer == null) {
        await supabase.from('printers').insert({...values, 'business_id': _businessId, 'sort_order': nextOrder});
      } else {
        await supabase.from('printers').update(values).eq('id', printer.id);
      }
    }, success: 'Yazıcı kaydedildi');
    if (ok) ref.invalidate(printersProvider);
  }

  void _reloadAll() {
    ref.invalidate(printersProvider);
    ref.invalidate(categoryPrintersProvider);
    ref.invalidate(businessSettingsProvider);
  }

  Future<void> _assign(MenuCategory category, List<Printer> printers, Set<String> current) async {
    final selected = await showAppSheet<Set<String>>(
      context: context,
      builder: (_) => _AssignSheet(category: category, printers: printers, initial: current),
    );
    if (selected == null || !mounted) return;
    final ok = await runAction(context, () async {
      await supabase.from('category_printers').delete().eq('category_id', category.id);
      if (selected.isNotEmpty) {
        await supabase.from('category_printers').insert([
          for (final id in selected)
            {'category_id': category.id, 'printer_id': id, 'business_id': _businessId},
        ]);
      }
    }, success: '${category.name} yazıcıları kaydedildi');
    if (ok) ref.invalidate(categoryPrintersProvider);
  }

  @override
  Widget build(BuildContext context) {
    final printers = ref.watch(printersProvider).value ?? const <Printer>[];
    final settingsAsync = ref.watch(businessSettingsProvider);
    final categories = ref.watch(menuCategoriesProvider).value ?? const <MenuCategory>[];
    final assignments = ref.watch(categoryPrintersProvider).value ?? const <String, Set<String>>{};
    final settings = settingsAsync.value;
    if (settings != null) _load(settings);
    final d = _draft ?? const BusinessSettings();
    Printer? byId(String? id) => printers.where((p) => p.id == id).firstOrNull;

    final ids = {for (final c in categories) c.id};
    final roots = categories.where((c) => c.parentId == null || !ids.contains(c.parentId)).toList();

    return SettingsPage(
      title: 'Yazıcılar',
      icon: Icons.print_rounded,
      children: [
        const InfoBanner(
          text: 'Ayarlar şimdiden kaydedilir. Cihazdan yazıcıya çıktı alma bir sonraki '
              'sürümde etkinleşecek.',
        ),
        SettingsSection(
          title: 'Yazıcı Listesi',
          icon: Icons.print_rounded,
          trailing: printers.length > 1
              ? IconButton(
                  tooltip: 'Sırala',
                  icon: const Icon(Icons.swap_vert_rounded),
                  onPressed: () async {
                    final order = await showReorderSheet<Printer>(
                      context,
                      title: 'Yazıcıları sırala',
                      items: printers,
                      id: (p) => p.id,
                      label: (p) => p.name,
                    );
                    if (order == null || !context.mounted) return;
                    final ok = await runAction(context, () => saveSortOrder('printers', order));
                    if (ok) ref.invalidate(printersProvider);
                  },
                )
              : null,
          children: [
            if (printers.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: AppSpacing.md),
                child: Text('Henüz yazıcı yok.', style: TextStyle(color: AppColors.muted)),
              ),
            for (final p in printers)
              Container(
                margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.background.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border, width: 1.5),
                ),
                child: ListTile(
                  leading: const Icon(Icons.print_outlined, color: AppColors.primaryDeep),
                  title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text([
                    p.connectionLabel,
                    if (p.address != null) p.connection == 'network' ? '${p.address}:${p.port}' : p.address!,
                    '${p.paperWidth} mm',
                  ].join(' · ')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _editPrinter(printer: p),
                ),
              ),
            OutlinedButton.icon(
              onPressed: () => _editPrinter(nextOrder: printers.length + 1),
              icon: const Icon(Icons.add),
              label: const Text('Yazıcı ekle'),
            ),
          ],
        ),
        SettingsSection(
          title: 'Kategoriye Göre Yazıcı',
          icon: Icons.category_rounded,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.md),
              child: Text(
                'Bir kategorinin siparişleri seçilen yazıcıdan çıkar. Alt kategoriye atama '
                'yapılmazsa üst kategorininki kullanılır.',
                style: TextStyle(color: AppColors.muted),
              ),
            ),
            if (categories.isEmpty)
              const Text('Önce kategori ekleyin.', style: TextStyle(color: AppColors.muted)),
            for (final root in roots) ...[
              _CategoryRow(
                category: root,
                printers: printers,
                assigned: assignments[root.id] ?? const {},
                onTap: printers.isEmpty
                    ? () => showMessage(context, 'Önce yazıcı ekleyin')
                    : () => _assign(root, printers, assignments[root.id] ?? const {}),
              ),
              for (final child in categories.where((c) => c.parentId == root.id))
                _CategoryRow(
                  category: child,
                  indent: true,
                  printers: printers,
                  assigned: assignments[child.id] ?? const {},
                  onTap: printers.isEmpty
                      ? () => showMessage(context, 'Önce yazıcı ekleyin')
                      : () => _assign(child, printers, assignments[child.id] ?? const {}),
                ),
            ],
          ],
        ),
        SettingsSection(
          title: 'Otomatik Yazdırma',
          icon: Icons.bolt_rounded,
          children: [
            PickerField<Printer>(
              label: 'Masa kapanınca adisyonu yazdır',
              value: byId(d.closeReceiptPrinterId),
              options: printers,
              optionLabel: (p) => p.name,
              allowNone: true,
              noneLabel: 'Yazdırma',
              onChanged: (p) {
                setState(() => _draft = _copy(d, closeReceiptPrinterId: p?.id, clearClose: p == null));
                _saveSetting({'close_receipt_printer_id': p?.id});
              },
            ),
            PickerField<Printer>(
              label: 'Entegrasyonlardan gelen siparişleri otomatik yazdır',
              value: byId(d.integrationPrinterId),
              options: printers,
              optionLabel: (p) => p.name,
              allowNone: true,
              noneLabel: 'Yazdırma',
              onChanged: (p) {
                setState(() => _draft = _copy(d, integrationPrinterId: p?.id, clearIntegration: p == null));
                _saveSetting({'integration_printer_id': p?.id});
              },
            ),
            LabeledField(
              label: 'Yazıcı bekleme süresi, saniye (önerilen: 5)',
              controller: _wait,
              keyboardType: TextInputType.number,
            ),
            ToggleRow(
              label: 'Bu cihaz otomatik yazdırmaları yönetsin',
              subtitle: 'Yalnız bu cihazda geçerli; işletmede bir cihazda açık olmalı.',
              value: _deviceAuto,
              onChanged: (v) async {
                setState(() => _deviceAuto = v);
                final prefs = await SharedPreferences.getInstance();
                await prefs.setBool(_deviceAutoPrintKey, v);
              },
            ),
          ],
        ),
        CollapsibleCard(
          title: 'Fiş Yazı ve Boyut Ayarları',
          children: [
            ToggleRow(
              label: 'Sipariş notlarını gizle',
              value: d.hideOrderNotes,
              onChanged: (v) => setState(() => _draft = _copy(d, hideOrderNotes: v)),
            ),
            ToggleRow(
              label: 'Ek seçenekleri gizle',
              value: d.hideItemOptions,
              onChanged: (v) => setState(() => _draft = _copy(d, hideItemOptions: v)),
            ),
            ToggleRow(
              label: 'Paket siparişlerde fişte QR kod göster',
              value: d.showQrOnDelivery,
              onChanged: (v) => setState(() => _draft = _copy(d, showQrOnDelivery: v)),
            ),
            ToggleRow(
              label: 'Fişte müşterinin kaçıncı siparişi olduğunu göster',
              value: d.showCustomerOrderCount,
              onChanged: (v) => setState(() => _draft = _copy(d, showCustomerOrderCount: v)),
            ),
            ToggleRow(
              label: 'Fiyat gizle',
              value: d.hidePrices,
              onChanged: (v) => setState(() => _draft = _copy(d, hidePrices: v)),
            ),
            LabeledField(label: 'Fişte logo adresi (URL)', controller: _logo, maxLines: 2),
            LabeledField(label: 'Fiş alt yazısı', controller: _footer, hint: 'ör. Bizi tercih ettiğiniz için teşekkürler'),
            SaveButton(onPressed: () => _saveReceipt(_draft ?? d), busy: _busy),
          ],
        ),
      ],
    );
  }

  static BusinessSettings _copy(
    BusinessSettings s, {
    String? closeReceiptPrinterId,
    bool clearClose = false,
    String? integrationPrinterId,
    bool clearIntegration = false,
    bool? hideOrderNotes,
    bool? hideItemOptions,
    bool? showQrOnDelivery,
    bool? showCustomerOrderCount,
    bool? hidePrices,
  }) {
    return BusinessSettings(
      closeReceiptPrinterId: clearClose ? null : (closeReceiptPrinterId ?? s.closeReceiptPrinterId),
      integrationPrinterId: clearIntegration ? null : (integrationPrinterId ?? s.integrationPrinterId),
      printerWaitSeconds: s.printerWaitSeconds,
      hideOrderNotes: hideOrderNotes ?? s.hideOrderNotes,
      hideItemOptions: hideItemOptions ?? s.hideItemOptions,
      showQrOnDelivery: showQrOnDelivery ?? s.showQrOnDelivery,
      showCustomerOrderCount: showCustomerOrderCount ?? s.showCustomerOrderCount,
      hidePrices: hidePrices ?? s.hidePrices,
      receiptLogoUrl: s.receiptLogoUrl,
      receiptFooter: s.receiptFooter,
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.printers,
    required this.assigned,
    required this.onTap,
    this.indent = false,
  });

  final MenuCategory category;
  final List<Printer> printers;
  final Set<String> assigned;
  final VoidCallback onTap;
  final bool indent;

  @override
  Widget build(BuildContext context) {
    final names = [for (final p in printers) if (assigned.contains(p.id)) p.name];
    return Padding(
      padding: EdgeInsets.only(left: indent ? AppSpacing.xl : 0, bottom: AppSpacing.sm),
      child: Material(
        color: AppColors.background.withValues(alpha: 0.6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.border),
        ),
        child: ListTile(
          onTap: onTap,
          title: Text(indent ? '↳ ${category.name}' : category.name,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(
            names.isEmpty ? (indent ? 'Üst kategorininki kullanılır' : 'Yazıcı seçilmedi') : names.join(', '),
            style: TextStyle(color: names.isEmpty ? AppColors.muted : AppColors.primaryDeep),
          ),
          trailing: const Icon(Icons.print_outlined),
        ),
      ),
    );
  }
}

class _AssignSheet extends StatefulWidget {
  const _AssignSheet({required this.category, required this.printers, required this.initial});

  final MenuCategory category;
  final List<Printer> printers;
  final Set<String> initial;

  @override
  State<_AssignSheet> createState() => _AssignSheetState();
}

class _AssignSheetState extends State<_AssignSheet> {
  late final Set<String> _selected = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: Text('${widget.category.name} yazıcıları'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final p in widget.printers)
            ToggleRow(
              label: p.name,
              subtitle: p.connectionLabel,
              value: _selected.contains(p.id),
              onChanged: (v) => setState(() => v ? _selected.add(p.id) : _selected.remove(p.id)),
            ),
        ],
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: () => Navigator.of(context).pop(_selected), child: const Text('Kaydet')),
      ],
    );
  }
}

class _PrinterEdit {
  const _PrinterEdit({
    this.name = '',
    this.connection = 'network',
    this.address,
    this.port = 9100,
    this.paperWidth = 80,
    this.delete = false,
  });

  final String name;
  final String connection;
  final String? address;
  final int port;
  final int paperWidth;
  final bool delete;
}

class _PrinterSheet extends StatefulWidget {
  const _PrinterSheet({this.printer});

  final Printer? printer;

  @override
  State<_PrinterSheet> createState() => _PrinterSheetState();
}

class _PrinterSheetState extends State<_PrinterSheet> {
  late final _name = TextEditingController(text: widget.printer?.name ?? '');
  late final _address = TextEditingController(text: widget.printer?.address ?? '');
  late final _port = TextEditingController(text: '${widget.printer?.port ?? 9100}');
  late String _connection = widget.printer?.connection ?? 'network';
  late int _paper = widget.printer?.paperWidth ?? 80;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _port.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 9100;
    if (name.isEmpty) {
      setState(() => _error = 'Yazıcı adını yazın (ör. Mutfak)');
      return;
    }
    if (_connection == 'network' && _address.text.trim().isEmpty) {
      setState(() => _error = 'IP adresini yazın (ör. 192.168.1.50)');
      return;
    }
    Navigator.of(context).pop(_PrinterEdit(
      name: name,
      connection: _connection,
      address: _address.text.trim().isEmpty ? null : _address.text.trim(),
      port: port,
      paperWidth: _paper,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppSheet(
      title: Text(widget.printer == null ? 'Yazıcı ekle' : 'Yazıcıyı düzenle'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          LabeledField(label: 'Yazıcı adı', controller: _name, hint: 'ör. Mutfak, Bar, Kasa'),
          const Text('Bağlantı', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
          const SizedBox(height: AppSpacing.sm),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'network', label: Text('Ağ'), icon: Icon(Icons.wifi)),
              ButtonSegment(value: 'bluetooth', label: Text('Bluetooth'), icon: Icon(Icons.bluetooth)),
              ButtonSegment(value: 'usb', label: Text('USB'), icon: Icon(Icons.usb)),
            ],
            selected: {_connection},
            onSelectionChanged: (s) => setState(() => _connection = s.first),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (_connection == 'network')
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: LabeledField(
                    label: 'IP adresi',
                    controller: _address,
                    hint: '192.168.1.50',
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  flex: 2,
                  child: LabeledField(label: 'Port', controller: _port, keyboardType: TextInputType.number),
                ),
              ],
            )
          else
            LabeledField(label: 'Cihaz adı / adresi (isteğe bağlı)', controller: _address),
          const Text('Kâğıt genişliği', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
          const SizedBox(height: AppSpacing.sm),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 58, label: Text('58 mm')),
              ButtonSegment(value: 80, label: Text('80 mm')),
            ],
            selected: {_paper},
            onSelectionChanged: (s) => setState(() => _paper = s.first),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(_error!, style: TextStyle(color: scheme.error)),
            ),
        ],
      ),
      actions: [
        if (widget.printer != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            onPressed: () => Navigator.of(context).pop(const _PrinterEdit(delete: true)),
            child: const Text('Sil'),
          ),
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: const Text('Kaydet')),
      ],
    );
  }
}

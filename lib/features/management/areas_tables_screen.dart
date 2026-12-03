import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/supabase.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';
import 'qr_codes_screen.dart';

/// Bölümler (Salon, Bahçe...) ve masalar: ekle, düzenle, sil.
class AreasTablesScreen extends ConsumerWidget {
  const AreasTablesScreen({super.key});

  String _businessId(WidgetRef ref) => ref.read(staffSessionProvider).requireValue!.businessId;

  void _reload(WidgetRef ref) {
    ref.invalidate(areasProvider);
    ref.invalidate(tablesProvider);
  }

  Future<void> _addArea(BuildContext context, WidgetRef ref, int nextOrder) async {
    final name = await nameDialog(context, title: 'Bölüm ekle', label: 'Bölüm adı (ör. Bahçe)');
    if (name == null || !context.mounted) return;
    final ok = await runAction(context, () async {
      await supabase.from('areas').insert({
        'business_id': _businessId(ref),
        'name': name,
        'sort_order': nextOrder,
      });
    });
    if (ok) _reload(ref);
  }

  Future<void> _editArea(BuildContext context, WidgetRef ref, Area area) async {
    final name = await nameDialog(context, title: 'Bölümü düzenle', initial: area.name);
    if (name == null || !context.mounted) return;
    final ok = await runAction(context, () async {
      await supabase.from('areas').update({'name': name}).eq('id', area.id);
    });
    if (ok) _reload(ref);
  }

  Future<void> _deleteArea(
    BuildContext context,
    WidgetRef ref,
    Area area,
    int tableCount,
  ) async {
    if (tableCount > 0) {
      showMessage(context, 'Önce bu bölümdeki masaları silin ya da taşıyın.');
      return;
    }
    final confirmed = await confirmDialog(
      context,
      title: 'Bölümü sil',
      message: '"${area.name}" silinsin mi?',
    );
    if (!confirmed || !context.mounted) return;
    final ok = await runAction(context, () async {
      await supabase.from('areas').update({'active': false}).eq('id', area.id);
    });
    if (ok) _reload(ref);
  }

  Future<void> _addTables(
    BuildContext context,
    WidgetRef ref,
    List<Area> areas,
    Area area,
    int existingCount,
  ) async {
    final result = await showAppSheet<_NewTables>(
      context: context,
      builder: (_) => _AddTablesDialog(areaName: area.name, startNumber: existingCount + 1),
    );
    if (result == null || !context.mounted) return;
    final businessId = _businessId(ref);
    final ok = await runAction(context, () async {
      await supabase.from('tables').insert([
        for (var i = 0; i < result.count; i++)
          {
            'business_id': businessId,
            'area_id': area.id,
            'name': result.count == 1 && result.prefix.isNotEmpty && result.single
                ? result.prefix
                : '${result.prefix} ${result.start + i}'.trim(),
            'sort_order': existingCount + i + 1,
          },
      ]);
    });
    if (ok) _reload(ref);
  }

  Future<void> _editTable(
    BuildContext context,
    WidgetRef ref,
    List<Area> areas,
    DiningTable table,
  ) async {
    final result = await showAppSheet<_TableEdit>(
      context: context,
      builder: (_) => _EditTableDialog(table: table, areas: areas),
    );
    if (result == null || !context.mounted) return;

    if (result.delete) {
      final hasOpenOrder = await supabase
          .from('orders')
          .select('id')
          .eq('table_id', table.id)
          .eq('status', 'open')
          .limit(1);
      if (!context.mounted) return;
      if (hasOpenOrder.isNotEmpty) {
        showMessage(context, 'Bu masada açık adisyon var; önce kapatın.');
        return;
      }
      final confirmed = await confirmDialog(
        context,
        title: 'Masayı sil',
        message: '"${table.name}" silinsin mi?',
      );
      if (!confirmed || !context.mounted) return;
      final ok = await runAction(context, () async {
        await supabase.from('tables').update({'active': false}).eq('id', table.id);
      });
      if (ok) _reload(ref);
      return;
    }

    final ok = await runAction(context, () async {
      await supabase.from('tables').update({
        'name': result.name,
        'area_id': result.areaId,
        'seats': result.seats,
      }).eq('id', table.id);
    });
    if (ok) _reload(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final areas = ref.watch(areasProvider);
    final tables = ref.watch(tablesProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bölümler ve masalar'),
        actions: [
          IconButton(
            tooltip: 'Masa QR kodları',
            icon: const Icon(Icons.qr_code_2_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const QrCodesScreen()),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addArea(context, ref, (areas.value?.length ?? 0) + 1),
        icon: const Icon(Icons.add),
        label: const Text('Bölüm ekle'),
      ),
      body: AsyncView<List<Area>>(
        value: areas,
        onRetry: () => _reload(ref),
        builder: (areaList) {
          if (areaList.isEmpty) {
            return const EmptyState(
              icon: Icons.grid_view_outlined,
              message: 'Henüz bölüm yok.\nÖnce "Bölüm ekle" ile Salon, Bahçe gibi bölümleri açın.',
            );
          }
          final tableList = tables.value ?? const <DiningTable>[];
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 96),
            children: [
              for (final area in areaList)
                Builder(builder: (context) {
                  final areaTables = tableList.where((t) => t.areaId == area.id).toList();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${area.name}  (${areaTables.length})',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Düzenle',
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () => _editArea(context, ref, area),
                                ),
                                IconButton(
                                  tooltip: 'Sil',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () =>
                                      _deleteArea(context, ref, area, areaTables.length),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.sm,
                              children: [
                                for (final table in areaTables)
                                  ActionChip(
                                    label: Text(
                                      table.seats == null
                                          ? table.name
                                          : '${table.name} · ${table.seats} kişi',
                                    ),
                                    onPressed: () =>
                                        _editTable(context, ref, areaList, table),
                                  ),
                                ActionChip(
                                  avatar: const Icon(Icons.add, size: 18),
                                  label: const Text('Masa ekle'),
                                  onPressed: () => _addTables(
                                      context, ref, areaList, area, areaTables.length),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
            ],
          );
        },
      ),
    );
  }
}

class _NewTables {
  const _NewTables({
    required this.prefix,
    required this.start,
    required this.count,
    required this.single,
  });

  final String prefix;
  final int start;
  final int count;

  /// Tek masa ve numarasız ad (ör. "Bar önü").
  final bool single;
}

class _AddTablesDialog extends StatefulWidget {
  const _AddTablesDialog({required this.areaName, required this.startNumber});

  final String areaName;
  final int startNumber;

  @override
  State<_AddTablesDialog> createState() => _AddTablesDialogState();
}

class _AddTablesDialogState extends State<_AddTablesDialog> {
  late final _prefix = TextEditingController(text: 'Masa');
  late final _start = TextEditingController(text: '${widget.startNumber}');
  final _count = TextEditingController(text: '1');
  bool _numbered = true;

  @override
  void dispose() {
    _prefix.dispose();
    _start.dispose();
    _count.dispose();
    super.dispose();
  }

  void _submit() {
    final prefix = _prefix.text.trim();
    final start = int.tryParse(_start.text.trim());
    final count = _numbered ? int.tryParse(_count.text.trim()) : 1;
    if (prefix.isEmpty && !_numbered) return;
    if (_numbered && (start == null || start < 0 || count == null || count < 1 || count > 100)) {
      return;
    }
    Navigator.of(context).pop(_NewTables(
      prefix: prefix,
      start: start ?? 1,
      count: count ?? 1,
      single: !_numbered,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final preview = _numbered
        ? () {
            final start = int.tryParse(_start.text) ?? 1;
            final count = int.tryParse(_count.text) ?? 1;
            final p = _prefix.text.trim();
            return count <= 1 ? '$p $start' : '$p $start … $p ${start + count - 1}';
          }()
        : _prefix.text.trim();

    return AppSheet(
      title: Text('${widget.areaName}: masa ekle'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Numaralı (toplu ekleme)'),
              value: _numbered,
              onChanged: (v) => setState(() => _numbered = v),
            ),
            TextField(
              controller: _prefix,
              decoration: InputDecoration(labelText: _numbered ? 'Ad öneki' : 'Masa adı'),
              onChanged: (_) => setState(() {}),
            ),
            if (_numbered) ...[
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _start,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'İlk numara'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: TextField(
                      controller: _count,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Adet'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Text('Eklenecek: $preview', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: const Text('Ekle')),
      ],
    );
  }
}

class _TableEdit {
  const _TableEdit({
    this.name = '',
    this.areaId = '',
    this.seats,
    this.delete = false,
  });

  final String name;
  final String areaId;
  final int? seats;
  final bool delete;
}

class _EditTableDialog extends StatefulWidget {
  const _EditTableDialog({required this.table, required this.areas});

  final DiningTable table;
  final List<Area> areas;

  @override
  State<_EditTableDialog> createState() => _EditTableDialogState();
}

class _EditTableDialogState extends State<_EditTableDialog> {
  late final _name = TextEditingController(text: widget.table.name);
  late final _seats = TextEditingController(text: widget.table.seats?.toString() ?? '');
  late String _areaId = widget.table.areaId;

  @override
  void dispose() {
    _name.dispose();
    _seats.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final seats = int.tryParse(_seats.text.trim());
    Navigator.of(context).pop(_TableEdit(
      name: name,
      areaId: _areaId,
      seats: seats != null && seats > 0 ? seats : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppSheet(
      title: const Text('Masayı düzenle'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Masa adı'),
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String>(
              initialValue: _areaId,
              decoration: const InputDecoration(labelText: 'Bölüm'),
              items: [
                for (final area in widget.areas)
                  DropdownMenuItem(value: area.id, child: Text(area.name)),
              ],
              onChanged: (v) => setState(() => _areaId = v ?? _areaId),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _seats,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Kişi sayısı (isteğe bağlı)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: scheme.error),
          onPressed: () => Navigator.of(context).pop(const _TableEdit(delete: true)),
          child: const Text('Sil'),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: const Text('Kaydet')),
      ],
    );
  }
}

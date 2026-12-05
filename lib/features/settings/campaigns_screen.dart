import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/supabase.dart';
import '../../core/text/normalize.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/campaigns.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';
import 'settings_widgets.dart';

/// Kampanyalar: happy hour gibi gün + saat bazlı yüzde indirimler.
/// Açık kampanya geçerli saatte seçili kategori / ürünlerin fiyatını düşürür
/// (personel siparişi, QR sipariş ve QR menü).
class CampaignsScreen extends ConsumerWidget {
  const CampaignsScreen({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref, {Campaign? campaign}) async {
    final categories = await ref.read(menuCategoriesProvider.future);
    final items = await ref.read(menuItemsProvider.future);
    if (!context.mounted) return;
    final values = await showAppSheet<Map<String, Object?>>(
      context: context,
      maxWidth: 640,
      builder: (_) => _CampaignEditor(campaign: campaign, categories: categories, items: items),
    );
    if (values == null || !context.mounted) return;
    final businessId = ref.read(staffSessionProvider).requireValue!.businessId;
    final ok = await runAction(context, () async {
      if (campaign == null) {
        await supabase.from('campaigns').insert({...values, 'business_id': businessId});
      } else {
        await supabase.from('campaigns').update(values).eq('id', campaign.id);
      }
    }, success: 'Kampanya kaydedildi');
    if (ok) ref.invalidate(campaignsProvider);
  }

  Future<void> _toggle(BuildContext context, WidgetRef ref, Campaign c, bool value) async {
    final ok = await runAction(
      context,
      () async => supabase.from('campaigns').update({'active': value}).eq('id', c.id),
      success: value ? '${c.name} açıldı' : '${c.name} kapatıldı',
    );
    if (ok) ref.invalidate(campaignsProvider);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Campaign c) async {
    final confirmed = await confirmDialog(context, title: 'Kampanyayı sil', message: '"${c.name}" silinsin mi?');
    if (!confirmed || !context.mounted) return;
    final ok = await runAction(
      context,
      () async => supabase.from('campaigns').delete().eq('id', c.id),
      success: 'Kampanya silindi',
    );
    if (ok) ref.invalidate(campaignsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final campaigns = ref.watch(campaignsProvider);
    final categories = {for (final c in ref.watch(menuCategoriesProvider).value ?? const <MenuCategory>[]) c.id: c.name};
    final itemNames = {for (final i in ref.watch(menuItemsProvider).value ?? const <MenuItem>[]) i.id: i.name};
    final now = DateTime.now();

    return SettingsPage(
      title: 'Kampanyalar',
      icon: Icons.sell_rounded,
      bottom: SaveButton(onPressed: () => _edit(context, ref), label: 'Yeni kampanya'),
      children: [
        const InfoBanner(
          text: 'Örnek: "Happy Hour" — her gün 16:00–18:00 arası Biralar kategorisinde %20 indirim. '
              'Kampanya açıkken ve saati geldiğinde fiyatlar kendiliğinden düşer; saat bitince eski fiyata döner.',
        ),
        AsyncView<List<Campaign>>(
          value: campaigns,
          onRetry: () => ref.invalidate(campaignsProvider),
          builder: (list) {
            if (list.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: Text('Henüz kampanya yok.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
              );
            }
            return Column(
              children: [
                for (final c in list)
                  _CampaignCard(
                    campaign: c,
                    running: c.runningAt(now),
                    targets: c.allItems
                        ? 'Tüm ürünler'
                        : [
                            for (final id in c.categoryIds)
                              if (categories[id] != null) categories[id]!,
                            for (final id in c.itemIds)
                              if (itemNames[id] != null) itemNames[id]!,
                          ].join(', '),
                    onToggle: (v) => _toggle(context, ref, c, v),
                    onEdit: () => _edit(context, ref, campaign: c),
                    onDelete: () => _delete(context, ref, c),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _CampaignCard extends StatelessWidget {
  const _CampaignCard({
    required this.campaign,
    required this.running,
    required this.targets,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final Campaign campaign;
  final bool running;
  final String targets;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: running ? AppColors.primary : AppColors.border, width: running ? 1.5 : 1),
      ),
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(gradient: campaign.active ? AppColors.orangeGradient : null, color: AppColors.chip),
                child: Text('%${campaign.percent}',
                    style: TextStyle(
                        color: campaign.active ? Colors.white : AppColors.muted, fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(campaign.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        ),
                        if (running) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            color: AppColors.primary,
                            child: const Text('ŞU AN GEÇERLİ',
                                style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(campaign.scheduleLabel, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    Text(targets.isEmpty ? 'Ürün seçilmedi' : targets,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  ],
                ),
              ),
              Switch(value: campaign.active, onChanged: onToggle),
              IconButton(
                tooltip: 'Sil',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.red),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CampaignEditor extends StatefulWidget {
  const _CampaignEditor({required this.campaign, required this.categories, required this.items});

  final Campaign? campaign;
  final List<MenuCategory> categories;
  final List<MenuItem> items;

  @override
  State<_CampaignEditor> createState() => _CampaignEditorState();
}

class _CampaignEditorState extends State<_CampaignEditor> {
  late final _name = TextEditingController(text: widget.campaign?.name ?? 'Happy Hour');
  late final _percent = TextEditingController(text: '${widget.campaign?.percent ?? 20}');
  late final Set<int> _days = widget.campaign == null ? {1, 2, 3, 4, 5, 6, 7} : {...widget.campaign!.days};
  late TimeOfDay? _start = widget.campaign == null ? const TimeOfDay(hour: 16, minute: 0) : widget.campaign!.startTime;
  late TimeOfDay? _end = widget.campaign == null ? const TimeOfDay(hour: 18, minute: 0) : widget.campaign!.endTime;
  late bool _allDay = widget.campaign != null && widget.campaign!.startTime == null;
  late bool _allItems = widget.campaign?.allItems ?? false;
  late final Set<String> _categoryIds = {...?widget.campaign?.categoryIds};
  late final Set<String> _itemIds = {...?widget.campaign?.itemIds};
  late bool _active = widget.campaign?.active ?? true;
  String? _error;

  static const _dayNames = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];

  @override
  void dispose() {
    _name.dispose();
    _percent.dispose();
    super.dispose();
  }

  Future<void> _pickTime(bool start) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: (start ? _start : _end) ?? const TimeOfDay(hour: 18, minute: 0),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null && mounted) setState(() => start ? _start = picked : _end = picked);
  }

  Future<void> _pickItems() async {
    final selected = await showAppSheet<Set<String>>(
      context: context,
      maxWidth: 560,
      builder: (_) => _ItemPicker(items: widget.items, selected: {..._itemIds}),
    );
    if (selected != null && mounted) {
      setState(() => _itemIds
        ..clear()
        ..addAll(selected));
    }
  }

  String _hm(TimeOfDay? t) => t == null ? '--:--' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  void _save() {
    final name = _name.text.trim();
    final percent = int.tryParse(_percent.text.trim()) ?? 0;
    if (name.isEmpty) return setState(() => _error = 'Kampanya adını yazın');
    if (percent < 1 || percent > 100) return setState(() => _error = 'İndirim 1 ile 100 arasında olmalı');
    if (_days.isEmpty) return setState(() => _error = 'En az bir gün seçin');
    if (!_allDay && (_start == null || _end == null || _start == _end)) {
      return setState(() => _error = 'Başlangıç ve bitiş saatini seçin');
    }
    if (!_allItems && _categoryIds.isEmpty && _itemIds.isEmpty) {
      return setState(() => _error = 'Kategori ya da ürün seçin (veya "Tüm ürünler")');
    }
    String? t(TimeOfDay? v) => v == null ? null : '${_hm(v)}:00';
    Navigator.of(context).pop(<String, Object?>{
      'name': name,
      'percent': percent,
      'active': _active,
      'days': (_days.toList()..sort()),
      'start_time': _allDay ? null : t(_start),
      'end_time': _allDay ? null : t(_end),
      'all_items': _allItems,
      'category_ids': _allItems ? <String>[] : _categoryIds.toList(),
      'item_ids': _allItems ? <String>[] : _itemIds.toList(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final roots = widget.categories.where((c) => c.parentId == null).toList();
    final children = widget.categories.where((c) => c.parentId != null).toList();
    const label = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
    return AppSheet(
      title: Text(widget.campaign == null ? 'Yeni kampanya' : 'Kampanyayı düzenle'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(controller: _name, decoration: const InputDecoration(labelText: 'Kampanya adı')),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: TextField(
                    controller: _percent,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'İndirim', prefixText: '% '),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                for (final p in const [10, 15, 20, 25, 30, 50])
                  ChoiceChip(
                    label: Text('%$p'),
                    selected: _percent.text.trim() == '$p',
                    onSelected: (_) => setState(() => _percent.text = '$p'),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            const Text('Günler', style: label),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    label: Text(_dayNames[d - 1]),
                    selected: _days.contains(d),
                    onSelected: (v) => setState(() => v ? _days.add(d) : _days.remove(d)),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                const Text('Saat', style: label),
                const Spacer(),
                const Text('Tüm gün', style: TextStyle(fontSize: 13)),
                Switch(value: _allDay, onChanged: (v) => setState(() => _allDay = v)),
              ],
            ),
            if (!_allDay)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickTime(true),
                      icon: const Icon(Icons.schedule_rounded, size: 18),
                      label: Text('Başlangıç ${_hm(_start)}'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickTime(false),
                      icon: const Icon(Icons.schedule_rounded, size: 18),
                      label: Text('Bitiş ${_hm(_end)}'),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                const Text('Hangi ürünlerde', style: label),
                const Spacer(),
                const Text('Tüm ürünler', style: TextStyle(fontSize: 13)),
                Switch(value: _allItems, onChanged: (v) => setState(() => _allItems = v)),
              ],
            ),
            if (!_allItems) ...[
              const Text('Kategoriler', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final c in [...roots, ...children])
                    FilterChip(
                      label: Text(c.parentId == null ? c.name : '↳ ${c.name}'),
                      selected: _categoryIds.contains(c.id),
                      onSelected: (v) => setState(() => v ? _categoryIds.add(c.id) : _categoryIds.remove(c.id)),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                onPressed: _pickItems,
                icon: const Icon(Icons.checklist_rounded, size: 18),
                label: Text(_itemIds.isEmpty ? 'Tek tek ürün seç' : '${_itemIds.length} ürün seçili'),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Kampanya açık', style: TextStyle(fontSize: 14)),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: AppColors.red, fontSize: 13)),
          ],
        ),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _save, child: const Text('Kaydet')),
      ],
    );
  }
}

class _ItemPicker extends StatefulWidget {
  const _ItemPicker({required this.items, required this.selected});

  final List<MenuItem> items;
  final Set<String> selected;

  @override
  State<_ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<_ItemPicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = foldForSearch(_search.text);
    final list = widget.items.where((i) => q.isEmpty || foldForSearch(i.name).contains(q)).toList();
    return AppSheet(
      title: Text('Ürün seç (${widget.selected.length})'),
      content: Column(
        children: [
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Ürün ara'),
          ),
          const SizedBox(height: AppSpacing.sm),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final i in list)
                  CheckboxListTile(
                    dense: true,
                    value: widget.selected.contains(i.id),
                    onChanged: (v) => setState(() => v == true ? widget.selected.add(i.id) : widget.selected.remove(i.id)),
                    title: Text(i.name, style: const TextStyle(fontSize: 13)),
                    secondary: Text(formatKurus(i.priceKurus), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        FilledButton(onPressed: () => Navigator.of(context).pop(widget.selected), child: const Text('Tamam')),
      ],
    );
  }
}

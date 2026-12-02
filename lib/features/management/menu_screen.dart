import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/supabase.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';

/// Kategoriler ve ürünler: ekle, düzenle, sil, stokta yok işareti.
class MenuScreen extends ConsumerWidget {
  const MenuScreen({super.key});

  String _businessId(WidgetRef ref) => ref.read(staffSessionProvider).requireValue!.businessId;

  void _reload(WidgetRef ref) {
    ref.invalidate(menuCategoriesProvider);
    ref.invalidate(menuItemsProvider);
  }

  Future<void> _editCategory(
    BuildContext context,
    WidgetRef ref, {
    MenuCategory? category,
    int nextOrder = 0,
  }) async {
    final result = await showDialog<_CategoryEdit>(
      context: context,
      builder: (_) => _CategoryDialog(category: category),
    );
    if (result == null || !context.mounted) return;
    final ok = await runAction(context, () async {
      if (category == null) {
        await supabase.from('menu_categories').insert({
          'business_id': _businessId(ref),
          'name': result.name,
          'station': result.station.name,
          'sort_order': nextOrder,
        });
      } else {
        await supabase
            .from('menu_categories')
            .update({'name': result.name, 'station': result.station.name})
            .eq('id', category.id);
      }
    });
    if (ok) _reload(ref);
  }

  Future<void> _deleteCategory(
    BuildContext context,
    WidgetRef ref,
    MenuCategory category,
    int itemCount,
  ) async {
    if (itemCount > 0) {
      showMessage(context, 'Önce bu kategorideki ürünleri silin ya da taşıyın.');
      return;
    }
    final confirmed = await confirmDialog(
      context,
      title: 'Kategoriyi sil',
      message: '"${category.name}" silinsin mi?',
    );
    if (!confirmed || !context.mounted) return;
    final ok = await runAction(context, () async {
      await supabase.from('menu_categories').update({'active': false}).eq('id', category.id);
    });
    if (ok) _reload(ref);
  }

  Future<void> _editItem(
    BuildContext context,
    WidgetRef ref, {
    required List<MenuCategory> categories,
    required String categoryId,
    MenuItem? item,
    int nextOrder = 0,
  }) async {
    final result = await showDialog<_ItemEdit>(
      context: context,
      builder: (_) => _ItemDialog(item: item, categories: categories, categoryId: categoryId),
    );
    if (result == null || !context.mounted) return;

    if (result.delete && item != null) {
      final confirmed = await confirmDialog(
        context,
        title: 'Ürünü sil',
        message: '"${item.name}" silinsin mi?',
      );
      if (!confirmed || !context.mounted) return;
      final ok = await runAction(context, () async {
        await supabase.from('menu_items').update({'active': false}).eq('id', item.id);
      });
      if (ok) _reload(ref);
      return;
    }

    final values = {
      'name': result.name,
      'category_id': result.categoryId,
      'price_kurus': result.priceKurus,
      'description': result.description,
      'available': result.available,
    };
    final ok = await runAction(context, () async {
      if (item == null) {
        await supabase.from('menu_items').insert({
          ...values,
          'business_id': _businessId(ref),
          'sort_order': nextOrder,
        });
      } else {
        await supabase.from('menu_items').update(values).eq('id', item.id);
      }
    });
    if (ok) _reload(ref);
  }

  Future<void> _toggleAvailable(BuildContext context, WidgetRef ref, MenuItem item, bool value) async {
    final ok = await runAction(context, () async {
      await supabase.from('menu_items').update({'available': value}).eq('id', item.id);
    });
    if (ok) ref.invalidate(menuItemsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(menuCategoriesProvider);
    final items = ref.watch(menuItemsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Kategoriler ve ürünler')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editCategory(
          context,
          ref,
          nextOrder: (categories.value?.length ?? 0) + 1,
        ),
        icon: const Icon(Icons.add),
        label: const Text('Kategori ekle'),
      ),
      body: AsyncView<List<MenuCategory>>(
        value: categories,
        onRetry: () => _reload(ref),
        builder: (categoryList) {
          if (categoryList.isEmpty) {
            return const EmptyState(
              icon: Icons.restaurant_menu_outlined,
              message: 'Henüz kategori yok.\nÖnce "Kategori ekle" ile Sıcak içecekler, Tatlılar gibi kategorileri açın.',
            );
          }
          final itemList = items.value ?? const <MenuItem>[];
          return ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 96),
            children: [
              for (final category in categoryList)
                Builder(builder: (context) {
                  final categoryItems =
                      itemList.where((i) => i.categoryId == category.id).toList();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                    child: Card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                                AppSpacing.lg, AppSpacing.sm, AppSpacing.sm, 0),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    category.name,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                Chip(
                                  label: Text(category.station.label),
                                  visualDensity: VisualDensity.compact,
                                ),
                                IconButton(
                                  tooltip: 'Düzenle',
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () =>
                                      _editCategory(context, ref, category: category),
                                ),
                                IconButton(
                                  tooltip: 'Sil',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => _deleteCategory(
                                      context, ref, category, categoryItems.length),
                                ),
                              ],
                            ),
                          ),
                          for (final item in categoryItems)
                            ListTile(
                              title: Text(item.name),
                              subtitle: Text(
                                item.available ? formatKurus(item.priceKurus) : '${formatKurus(item.priceKurus)} · Stokta yok',
                              ),
                              trailing: Switch(
                                value: item.available,
                                onChanged: (v) => _toggleAvailable(context, ref, item, v),
                              ),
                              onTap: () => _editItem(
                                context,
                                ref,
                                categories: categoryList,
                                categoryId: category.id,
                                item: item,
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.all(AppSpacing.sm),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () => _editItem(
                                  context,
                                  ref,
                                  categories: categoryList,
                                  categoryId: category.id,
                                  nextOrder: categoryItems.length + 1,
                                ),
                                icon: const Icon(Icons.add),
                                label: const Text('Ürün ekle'),
                              ),
                            ),
                          ),
                        ],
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

class _CategoryEdit {
  const _CategoryEdit(this.name, this.station);

  final String name;
  final Station station;
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({this.category});

  final MenuCategory? category;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final _name = TextEditingController(text: widget.category?.name ?? '');
  late Station _station = widget.category?.station ?? Station.kitchen;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(_CategoryEdit(name, _station));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.category == null ? 'Kategori ekle' : 'Kategoriyi düzenle'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Kategori adı'),
          ),
          const SizedBox(height: AppSpacing.lg),
          const Text('Siparişler nereye düşsün?'),
          const SizedBox(height: AppSpacing.sm),
          SegmentedButton<Station>(
            segments: [
              for (final station in Station.values)
                ButtonSegment(value: station, label: Text(station.label)),
            ],
            selected: {_station},
            onSelectionChanged: (s) => setState(() => _station = s.first),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: const Text('Kaydet')),
      ],
    );
  }
}

class _ItemEdit {
  const _ItemEdit({
    this.name = '',
    this.categoryId = '',
    this.priceKurus = 0,
    this.description,
    this.available = true,
    this.delete = false,
  });

  final String name;
  final String categoryId;
  final int priceKurus;
  final String? description;
  final bool available;
  final bool delete;
}

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({this.item, required this.categories, required this.categoryId});

  final MenuItem? item;
  final List<MenuCategory> categories;
  final String categoryId;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _name = TextEditingController(text: widget.item?.name ?? '');
  late final _price = TextEditingController(
    text: widget.item == null ? '' : kurusToInput(widget.item!.priceKurus),
  );
  late final _description = TextEditingController(text: widget.item?.description ?? '');
  late String _categoryId = widget.item?.categoryId ?? widget.categoryId;
  late bool _available = widget.item?.available ?? true;
  String? _priceError;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final price = parseKurus(_price.text);
    if (price == null) {
      setState(() => _priceError = 'Fiyatı yazın (ör. 45 ya da 42,50)');
      return;
    }
    if (name.isEmpty) return;
    final description = _description.text.trim();
    Navigator.of(context).pop(_ItemEdit(
      name: name,
      categoryId: _categoryId,
      priceKurus: price,
      description: description.isEmpty ? null : description,
      available: _available,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.item == null ? 'Ürün ekle' : 'Ürünü düzenle'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: widget.item == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Ürün adı'),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Fiyat',
                suffixText: '₺',
                errorText: _priceError,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String>(
              initialValue: _categoryId,
              decoration: const InputDecoration(labelText: 'Kategori'),
              items: [
                for (final c in widget.categories)
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v ?? _categoryId),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _description,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Açıklama (isteğe bağlı)'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Satışta'),
              subtitle: const Text('Kapalıysa "stokta yok" görünür'),
              value: _available,
              onChanged: (v) => setState(() => _available = v),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.item != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            onPressed: () => Navigator.of(context).pop(const _ItemEdit(delete: true)),
            child: const Text('Sil'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: const Text('Kaydet')),
      ],
    );
  }
}

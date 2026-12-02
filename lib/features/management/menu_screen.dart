import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/menu_images.dart';
import '../../core/supabase/supabase.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';

/// Kategoriler (alt kategorili), ürünler, fotoğraflar, favoriler.
/// Siparişin mutfağa/bara yönlendirilmesi burada sorulmaz; yazıcı
/// ayarlarından belirlenecek (TODO).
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
    required List<MenuCategory> all,
    MenuCategory? category,
    String? parentId,
    int nextOrder = 0,
  }) async {
    final result = await showAppSheet<_CategoryEdit>(
      context: context,
      builder: (_) => _CategoryDialog(
        category: category,
        all: all,
        parentId: category?.parentId ?? parentId,
        businessId: _businessId(ref),
      ),
    );
    if (result == null || !context.mounted) return;
    final values = {
      'name': result.name,
      'parent_id': result.parentId,
      'image_path': result.imagePath,
    };
    final ok = await runAction(context, () async {
      if (category == null) {
        await supabase.from('menu_categories').insert({
          ...values,
          'business_id': _businessId(ref),
          'sort_order': nextOrder,
        });
      } else {
        await supabase.from('menu_categories').update(values).eq('id', category.id);
        if (category.imagePath != result.imagePath) await deleteMenuImage(category.imagePath);
      }
    });
    if (ok) _reload(ref);
  }

  Future<void> _deleteCategory(
    BuildContext context,
    WidgetRef ref,
    MenuCategory category, {
    required int itemCount,
    required int childCount,
  }) async {
    if (itemCount > 0 || childCount > 0) {
      showMessage(context, 'Önce bu kategorideki ürünleri ve alt kategorileri silin ya da taşıyın.');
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
    final result = await showAppSheet<_ItemEdit>(
      context: context,
      builder: (_) => _ItemDialog(
        item: item,
        categories: categories,
        categoryId: categoryId,
        businessId: _businessId(ref),
      ),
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
      'is_favorite': result.isFavorite,
      'image_path': result.imagePath,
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
        if (item.imagePath != result.imagePath) await deleteMenuImage(item.imagePath);
      }
    });
    if (ok) _reload(ref);
  }

  Future<void> _sort<T>(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required String table,
    required List<T> items,
    required String Function(T) id,
    required String Function(T) label,
  }) async {
    final ids = await showReorderSheet<T>(context, title: title, items: items, id: id, label: label);
    if (ids == null || !context.mounted) return;
    final ok = await runAction(context, () => saveSortOrder(table, ids), success: 'Sıralama kaydedildi');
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

    final all = categories.value ?? const <MenuCategory>[];
    final allIds = {for (final c in all) c.id};
    final rootList = all.where((c) => c.parentId == null || !allIds.contains(c.parentId)).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kategoriler ve ürünler'),
        actions: [
          if (rootList.length > 1)
            IconButton(
              tooltip: 'Kategorileri sırala',
              icon: const Icon(Icons.swap_vert_rounded),
              onPressed: () => _sort<MenuCategory>(
                context,
                ref,
                title: 'Kategorileri sırala',
                table: 'menu_categories',
                items: rootList,
                id: (c) => c.id,
                label: (c) => c.name,
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editCategory(
          context,
          ref,
          all: categories.value ?? const [],
          nextOrder: (categories.value?.length ?? 0) + 1,
        ),
        icon: const Icon(Icons.add),
        label: const Text('Kategori ekle'),
      ),
      body: AsyncView<List<MenuCategory>>(
        value: categories,
        onRetry: () => _reload(ref),
        builder: (all) {
          if (all.isEmpty) {
            return const EmptyState(
              icon: Icons.restaurant_menu_outlined,
              message: 'Henüz kategori yok.\n"Kategori ekle" ile Alkollü içecekler, Tatlılar gibi kategorileri açın.',
            );
          }
          final ids = {for (final c in all) c.id};
          final roots = all.where((c) => c.parentId == null || !ids.contains(c.parentId)).toList();
          final itemList = items.value ?? const <MenuItem>[];

          Widget section(MenuCategory category, int depth) {
            final children = all.where((c) => c.parentId == category.id).toList();
            final categoryItems = itemList.where((i) => i.categoryId == category.id).toList();
            return _CategorySection(
              category: category,
              depth: depth,
              items: categoryItems,
              onEdit: () => _editCategory(context, ref, all: all, category: category),
              onDelete: () => _deleteCategory(
                context,
                ref,
                category,
                itemCount: categoryItems.length,
                childCount: children.length,
              ),
              onAddSub: depth == 0
                  ? () => _editCategory(
                        context,
                        ref,
                        all: all,
                        parentId: category.id,
                        nextOrder: children.length + 1,
                      )
                  : null,
              onAddItem: () => _editItem(
                context,
                ref,
                categories: all,
                categoryId: category.id,
                nextOrder: categoryItems.length + 1,
              ),
              onEditItem: (item) =>
                  _editItem(context, ref, categories: all, categoryId: category.id, item: item),
              onToggleItem: (item, value) => _toggleAvailable(context, ref, item, value),
              onSortItems: categoryItems.length > 1
                  ? () => _sort<MenuItem>(
                        context,
                        ref,
                        title: '${category.name}: ürünleri sırala',
                        table: 'menu_items',
                        items: categoryItems,
                        id: (i) => i.id,
                        label: (i) => i.name,
                      )
                  : null,
              onSortChildren: children.length > 1
                  ? () => _sort<MenuCategory>(
                        context,
                        ref,
                        title: '${category.name}: alt kategorileri sırala',
                        table: 'menu_categories',
                        items: children,
                        id: (c) => c.id,
                        label: (c) => c.name,
                      )
                  : null,
              children: [for (final child in children) section(child, depth + 1)],
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 96),
            children: [
              for (final root in roots)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                  child: Card(child: section(root, 0)),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _CategorySection extends StatelessWidget {
  const _CategorySection({
    required this.category,
    required this.depth,
    required this.items,
    required this.onEdit,
    required this.onDelete,
    required this.onAddSub,
    required this.onAddItem,
    required this.onEditItem,
    required this.onToggleItem,
    required this.onSortItems,
    required this.onSortChildren,
    required this.children,
  });

  final MenuCategory category;
  final int depth;
  final List<MenuItem> items;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onAddSub;
  final VoidCallback onAddItem;
  final void Function(MenuItem item) onEditItem;
  final void Function(MenuItem item, bool value) onToggleItem;
  final VoidCallback? onSortItems;
  final VoidCallback? onSortChildren;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(left: depth * AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.sm, 0),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: MenuImage(path: category.imagePath, name: category.name),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    depth == 0 ? category.name : '↳ ${category.name}',
                    style: (depth == 0 ? theme.textTheme.titleMedium : theme.textTheme.titleSmall)
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Düzenle',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: onEdit,
                ),
                IconButton(
                  tooltip: 'Sil',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: onDelete,
                ),
              ],
            ),
          ),
          for (final item in items)
            ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: MenuImage(path: item.imagePath, name: item.name),
                ),
              ),
              title: Row(
                children: [
                  Flexible(child: Text(item.name)),
                  if (item.isFavorite) ...[
                    const SizedBox(width: AppSpacing.xs),
                    const Icon(Icons.star, size: 16, color: Color(0xFFF2A541)),
                  ],
                ],
              ),
              subtitle: Text(
                item.available
                    ? formatKurus(item.priceKurus)
                    : '${formatKurus(item.priceKurus)} · Stokta yok',
              ),
              trailing: Switch(value: item.available, onChanged: (v) => onToggleItem(item, v)),
              onTap: () => onEditItem(item),
            ),
          ...children,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            child: Wrap(
              spacing: AppSpacing.sm,
              children: [
                TextButton.icon(
                  onPressed: onAddItem,
                  icon: const Icon(Icons.add),
                  label: Text(depth == 0 ? 'Ürün ekle' : '${category.name}: ürün ekle'),
                ),
                if (onAddSub != null)
                  TextButton.icon(
                    onPressed: onAddSub,
                    icon: const Icon(Icons.subdirectory_arrow_right),
                    label: const Text('Alt kategori ekle'),
                  ),
                if (onSortItems != null)
                  TextButton.icon(
                    onPressed: onSortItems,
                    icon: const Icon(Icons.swap_vert_rounded),
                    label: const Text('Ürünleri sırala'),
                  ),
                if (onSortChildren != null)
                  TextButton.icon(
                    onPressed: onSortChildren,
                    icon: const Icon(Icons.swap_vert_rounded),
                    label: const Text('Alt kategorileri sırala'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Fotoğraf seç / değiştir / kaldır alanı (dialoglarda).
class _PhotoField extends StatefulWidget {
  const _PhotoField({
    required this.path,
    required this.name,
    required this.businessId,
    required this.folder,
    required this.id,
    required this.onChanged,
  });

  final String? path;
  final String name;
  final String businessId;
  final String folder;
  final String id;
  final ValueChanged<String?> onChanged;

  @override
  State<_PhotoField> createState() => _PhotoFieldState();
}

class _PhotoFieldState extends State<_PhotoField> {
  bool _busy = false;

  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      final path = await pickAndUploadMenuImage(
        businessId: widget.businessId,
        folder: widget.folder,
        id: widget.id,
      );
      if (path != null) widget.onChanged(path);
    } catch (e) {
      if (mounted) showMessage(context, 'Fotoğraf yüklenemedi: ${errorMessage(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: SizedBox(
            width: 72,
            height: 72,
            child: _busy
                ? const Center(child: CircularProgressIndicator())
                : MenuImage(path: widget.path, name: widget.name.isEmpty ? '?' : widget.name),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Wrap(
            spacing: AppSpacing.sm,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(widget.path == null ? 'Fotoğraf seç' : 'Değiştir'),
              ),
              if (widget.path != null)
                TextButton(
                  onPressed: _busy ? null : () => widget.onChanged(null),
                  child: const Text('Kaldır'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CategoryEdit {
  const _CategoryEdit({required this.name, required this.parentId, required this.imagePath});

  final String name;
  final String? parentId;
  final String? imagePath;
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({
    required this.category,
    required this.all,
    required this.parentId,
    required this.businessId,
  });

  final MenuCategory? category;
  final List<MenuCategory> all;
  final String? parentId;
  final String businessId;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final _name = TextEditingController(text: widget.category?.name ?? '');
  late String? _parentId = widget.parentId;
  late String? _imagePath = widget.category?.imagePath;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(_CategoryEdit(name: name, parentId: _parentId, imagePath: _imagePath));
  }

  @override
  Widget build(BuildContext context) {
    final selfId = widget.category?.id;
    final hasChildren = selfId != null && widget.all.any((c) => c.parentId == selfId);
    // Üst kategori olabilecekler: kendisi ve alt kategoriler hariç ana kategoriler.
    final parents = widget.all.where((c) => c.parentId == null && c.id != selfId).toList();

    return AppSheet(
      title: Text(widget.category == null ? 'Kategori ekle' : 'Kategoriyi düzenle'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: widget.category == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Kategori adı'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String?>(
              initialValue: _parentId,
              decoration: InputDecoration(
                labelText: 'Üst kategori',
                helperText: hasChildren ? 'Alt kategorisi olan kategori ana kategori kalır' : null,
              ),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Yok (ana kategori)')),
                if (!hasChildren)
                  for (final c in parents) DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _parentId = v),
            ),
            const SizedBox(height: AppSpacing.lg),
            _PhotoField(
              path: _imagePath,
              name: _name.text,
              businessId: widget.businessId,
              folder: 'categories',
              id: selfId ?? 'yeni',
              onChanged: (p) => setState(() => _imagePath = p),
            ),
          ],
        ),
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
    this.isFavorite = false,
    this.imagePath,
    this.delete = false,
  });

  final String name;
  final String categoryId;
  final int priceKurus;
  final String? description;
  final bool available;
  final bool isFavorite;
  final String? imagePath;
  final bool delete;
}

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({
    this.item,
    required this.categories,
    required this.categoryId,
    required this.businessId,
  });

  final MenuItem? item;
  final List<MenuCategory> categories;
  final String categoryId;
  final String businessId;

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
  late bool _favorite = widget.item?.isFavorite ?? false;
  late String? _imagePath = widget.item?.imagePath;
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
      isFavorite: _favorite,
      imagePath: _imagePath,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final byId = {for (final c in widget.categories) c.id: c};
    String label(MenuCategory c) {
      final parent = c.parentId == null ? null : byId[c.parentId];
      return parent == null ? c.name : '${parent.name} › ${c.name}';
    }

    return AppSheet(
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
              onChanged: (_) => setState(() {}),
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
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Kategori'),
              items: [
                for (final c in widget.categories)
                  DropdownMenuItem(value: c.id, child: Text(label(c), overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _categoryId = v ?? _categoryId),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _description,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Açıklama (isteğe bağlı)'),
            ),
            const SizedBox(height: AppSpacing.md),
            _PhotoField(
              path: _imagePath,
              name: _name.text,
              businessId: widget.businessId,
              folder: 'items',
              id: widget.item?.id ?? 'yeni',
              onChanged: (p) => setState(() => _imagePath = p),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Favori'),
              subtitle: const Text('Sipariş ekranında "Favoriler"de görünür'),
              value: _favorite,
              onChanged: (v) => setState(() => _favorite = v),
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

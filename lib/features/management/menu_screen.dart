import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/menu_images.dart';
import '../../core/supabase/supabase.dart';
import '../../core/text/normalize.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';
import '../../core/widgets/stock_badge.dart';
import '../../data/settings_data.dart';
import 'qr_visibility_screen.dart';

// Siparişin mutfağa/bara yönlendirilmesi burada sorulmaz; yazıcı ayarlarından
// (Ayarlar > Yazıcılar > Kategoriye göre yazıcı) belirlenir.

String _bizId(WidgetRef ref) => ref.read(staffSessionProvider).requireValue!.businessId;

void _reloadMenu(WidgetRef ref) {
  ref.invalidate(menuCategoriesProvider);
  ref.invalidate(menuItemsProvider);
}

List<MenuCategory> _roots(List<MenuCategory> all) {
  final ids = {for (final c in all) c.id};
  return all.where((c) => c.parentId == null || !ids.contains(c.parentId)).toList();
}

/// Ana kategoriler, hemen arkasından alt kategorileri ("Üst › Alt").
List<(MenuCategory, String)> _flatCategories(List<MenuCategory> all) => [
      for (final root in _roots(all)) ...[
        (root, root.name),
        for (final child in all.where((c) => c.parentId == root.id)) (child, '${root.name} › ${child.name}'),
      ],
    ];

Future<void> _editCategory(
  BuildContext context,
  WidgetRef ref, {
  required List<MenuCategory> all,
  MenuCategory? category,
  String? parentId,
  int nextOrder = 0,
}) async {
  final printers = await ref.read(printersProvider.future).catchError((_) => const <Printer>[]);
  final assigned = category == null
      ? const <String>{}
      : (await ref.read(categoryPrintersProvider.future).catchError((_) => const <String, Set<String>>{}))[category.id] ??
          const <String>{};
  if (!context.mounted) return;
  final result = await showAppSheet<_CategoryEdit>(
    context: context,
    builder: (_) => _CategoryDialog(
      category: category,
      all: all,
      parentId: category?.parentId ?? parentId,
      businessId: _bizId(ref),
      printers: printers,
      printerIds: assigned,
    ),
  );
  if (result == null || !context.mounted) return;
  final values = {'name': result.name, 'parent_id': result.parentId, 'image_path': result.imagePath};
  final businessId = _bizId(ref);
  final ok = await runAction(context, () async {
    String categoryId;
    if (category == null) {
      final row = await supabase
          .from('menu_categories')
          .insert({...values, 'business_id': businessId, 'sort_order': nextOrder})
          .select('id')
          .single();
      categoryId = row['id'] as String;
    } else {
      categoryId = category.id;
      await supabase.from('menu_categories').update(values).eq('id', category.id);
      if (category.imagePath != result.imagePath) await deleteMenuImage(category.imagePath);
    }
    if (category == null || result.printerIds.length != assigned.length || !result.printerIds.containsAll(assigned)) {
      await supabase.from('category_printers').delete().eq('category_id', categoryId);
      if (result.printerIds.isNotEmpty) {
        await supabase.from('category_printers').insert([
          for (final id in result.printerIds) {'category_id': categoryId, 'printer_id': id, 'business_id': businessId},
        ]);
      }
    }
  }, success: 'Kategori kaydedildi');
  if (ok) {
    _reloadMenu(ref);
    ref.invalidate(categoryPrintersProvider);
  }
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
  final confirmed = await confirmDialog(context, title: 'Kategoriyi sil', message: '"${category.name}" silinsin mi?');
  if (!confirmed || !context.mounted) return;
  final ok = await runAction(context, () async {
    await supabase.from('menu_categories').update({'active': false}).eq('id', category.id);
  });
  if (ok) _reloadMenu(ref);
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
      businessId: _bizId(ref),
    ),
  );
  if (result == null || !context.mounted) return;

  if (result.delete && item != null) {
    final confirmed = await confirmDialog(context, title: 'Ürünü sil', message: '"${item.name}" silinsin mi?');
    if (!confirmed || !context.mounted) return;
    final ok = await runAction(context, () async {
      await supabase.from('menu_items').update({'active': false}).eq('id', item.id);
    });
    if (ok) _reloadMenu(ref);
    return;
  }

  final values = {
    'name': result.name,
    'category_id': result.categoryId,
    'price_kurus': result.priceKurus,
    'hotel_price_kurus': result.hotelPriceKurus,
    'description': result.description,
    'available': result.available,
    'is_favorite': result.isFavorite,
    'image_path': result.imagePath,
    'track_stock': result.trackStock,
    if (result.stockQty != null) 'stock_qty': result.stockQty,
  };
  final ok = await runAction(context, () async {
    if (item == null) {
      await supabase.from('menu_items').insert({...values, 'business_id': _bizId(ref), 'sort_order': nextOrder});
    } else {
      await supabase.from('menu_items').update(values).eq('id', item.id);
      if (item.imagePath != result.imagePath) await deleteMenuImage(item.imagePath);
    }
  }, success: 'Ürün kaydedildi');
  if (ok) _reloadMenu(ref);
}

Future<void> _updateItem(BuildContext context, WidgetRef ref, MenuItem item, Map<String, Object> values) async {
  final ok = await runAction(context, () async {
    await supabase.from('menu_items').update(values).eq('id', item.id);
  });
  if (ok) ref.invalidate(menuItemsProvider);
}

/// Ürün kartından doğrudan fotoğraf ekle / değiştir.
Future<void> _setItemPhoto(BuildContext context, WidgetRef ref, MenuItem item) async {
  String? path;
  final ok = await runAction(context, () async {
    path = await pickAndUploadMenuImage(businessId: _bizId(ref), folder: 'items', id: item.id);
    if (path == null) return;
    await supabase.from('menu_items').update({'image_path': path}).eq('id', item.id);
    await deleteMenuImage(item.imagePath);
  });
  if (ok && path != null) {
    ref.invalidate(menuItemsProvider);
    if (context.mounted) showMessage(context, '${item.name} fotoğrafı kaydedildi');
  }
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
  if (items.length < 2) {
    showMessage(context, 'Sıralanacak en az iki kayıt olmalı');
    return;
  }
  final ids = await showReorderSheet<T>(context, title: title, items: items, id: id, label: label);
  if (ids == null || !context.mounted) return;
  final ok = await runAction(context, () => saveSortOrder(table, ids), success: 'Sıralama kaydedildi');
  if (ok) _reloadMenu(ref);
}

/// Hızlı ürün ekle: her satır "Ürün adı fiyat" (ör. "Türk kahvesi 60").
Future<void> _quickAdd(
  BuildContext context,
  WidgetRef ref, {
  required List<MenuCategory> categories,
  required String categoryId,
  required int existingCount,
}) async {
  final result = await showAppSheet<(String, List<(String, int)>)>(
    context: context,
    builder: (_) => _QuickAddSheet(categories: categories, categoryId: categoryId),
  );
  if (result == null || result.$2.isEmpty || !context.mounted) return;
  final (targetId, rows) = result;
  final ok = await runAction(context, () async {
    await supabase.from('menu_items').insert([
      for (final (i, row) in rows.indexed)
        {
          'business_id': _bizId(ref),
          'category_id': targetId,
          'name': row.$1,
          'price_kurus': row.$2,
          'sort_order': existingCount + i + 1,
        },
    ]);
  }, success: '${rows.length} ürün eklendi');
  if (ok) _reloadMenu(ref);
}

// ===================================================================
// Ürünler ekranı
// ===================================================================

const _all = '__tumu__';
const _fav = '__favori__';

/// Ürünler: işlem düğmeleri, toplam, kategori filtreleri, ürün kartları.
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  final _search = TextEditingController();
  String _filter = _all;
  bool _list = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String? _defaultCategory(List<MenuCategory> all) {
    if (_filter != _all && _filter != _fav && all.any((c) => c.id == _filter)) return _filter;
    return all.isEmpty ? null : all.first.id;
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(menuCategoriesProvider);
    final items = ref.watch(menuItemsProvider).value ?? const <MenuItem>[];
    final name = ref.watch(staffSessionProvider).value?.businessName ?? 'S';

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            BrandTopBar(
              badge: name.isEmpty ? 'S' : name[0].toUpperCase(),
              onBack: () => Navigator.of(context).maybePop(),
              search: _search,
              searchHint: 'Ürün ara',
              onSearchChanged: () => setState(() {}),
              trailing: SquareIconButton(
                icon: Icons.category_outlined,
                color: AppColors.primary,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const CategoriesScreen()),
                ),
              ),
            ),
            Expanded(
              child: AsyncView<List<MenuCategory>>(
                value: categories,
                onRetry: () => _reloadMenu(ref),
                builder: (all) => _body(context, all, items),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, List<MenuCategory> all, List<MenuItem> items) {
    final flat = _flatCategories(all);
    final childrenOf = <String, List<String>>{};
    for (final c in all) {
      if (c.parentId != null) (childrenOf[c.parentId!] ??= []).add(c.id);
    }
    final q = foldForSearch(_search.text);

    var visible = switch (_filter) {
      _all => items,
      _fav => items.where((i) => i.isFavorite).toList(),
      final id => items.where((i) => i.categoryId == id || (childrenOf[id] ?? const []).contains(i.categoryId)).toList(),
    };
    if (q.isNotEmpty) visible = visible.where((i) => foldForSearch(i.name).contains(q)).toList();
    final defaultCategory = _defaultCategory(all);
    final filterCategory = all.where((c) => c.id == _filter).firstOrNull;

    void needCategory() => showMessage(context, 'Önce bir kategori ekleyin');

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        // İşlem düğmeleri
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.zero,
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              // Sabit yükseklikte düğmeler: telefonda 2, bilgisayarda 5-6 sütun.
              GridView(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 220,
                  mainAxisExtent: 44,
                  mainAxisSpacing: AppSpacing.sm,
                  crossAxisSpacing: AppSpacing.sm,
                ),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _ActionTile(
                    icon: Icons.add,
                    label: 'Yeni Ürün Ekle',
                    primary: true,
                    onTap: defaultCategory == null
                        ? needCategory
                        : () => _editItem(context, ref, categories: all, categoryId: defaultCategory, nextOrder: items.length + 1),
                  ),
                  _ActionTile(
                    icon: Icons.add,
                    label: 'Yeni Kategori Ekle',
                    onTap: () => _editCategory(context, ref, all: all, nextOrder: _roots(all).length + 1),
                  ),
                  _ActionTile(
                    icon: Icons.bolt_rounded,
                    label: 'Hızlı Ürün Ekle',
                    onTap: defaultCategory == null
                        ? needCategory
                        : () => _quickAdd(
                              context,
                              ref,
                              categories: all,
                              categoryId: defaultCategory,
                              existingCount: items.length,
                            ),
                  ),
                  _ActionTile(
                    icon: Icons.qr_code_2_rounded,
                    label: 'QR Menü İçeriği',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const QrVisibilityScreen()),
                    ),
                  ),
                  _ActionTile(
                    icon: Icons.category_outlined,
                    label: 'Kategoriler',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const CategoriesScreen()),
                    ),
                  ),
                  _ActionTile(
                    icon: _list ? Icons.grid_view_rounded : Icons.format_list_bulleted,
                    label: _list ? 'Kart Görünüm' : 'Liste Görünüm',
                    onTap: () => setState(() => _list = !_list),
                  ),
                  _ActionTile(
                    icon: Icons.swap_vert_rounded,
                    label: 'Sıralamayı Düzenle',
                    onTap: () {
                      if (filterCategory == null) {
                        _sort<MenuCategory>(
                          context,
                          ref,
                          title: 'Kategorileri sırala',
                          table: 'menu_categories',
                          items: _roots(all),
                          id: (c) => c.id,
                          label: (c) => c.name,
                        );
                      } else {
                        _sort<MenuItem>(
                          context,
                          ref,
                          title: '${filterCategory.name}: ürünleri sırala',
                          table: 'menu_items',
                          items: items.where((i) => i.categoryId == filterCategory.id).toList(),
                          id: (i) => i.id,
                          label: (i) => i.name,
                        );
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.inventory_2_rounded, color: AppColors.primary, size: 20),
                  const SizedBox(width: 6),
                  Text('${items.length} Toplam Ürün', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        // Kategori filtreleri
        Container(
          height: 56,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.zero,
            border: Border.all(color: AppColors.border),
          ),
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
            children: [
              _FilterPill(label: 'Tümü', selected: _filter == _all, onTap: () => setState(() => _filter = _all)),
              _FilterPill(
                label: 'Favoriler',
                icon: Icons.star_rounded,
                selected: _filter == _fav,
                onTap: () => setState(() => _filter = _fav),
              ),
              for (final (c, label) in flat)
                _FilterPill(
                  label: label.toUpperCase(),
                  selected: _filter == c.id,
                  onTap: () => setState(() => _filter = c.id),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: Text(
                '${visible.length} ürün${filterCategory == null ? '' : ' · ${filterCategory.name}'}',
                style: const TextStyle(fontSize: 15, color: AppColors.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (all.isEmpty)
          const EmptyState(
            icon: Icons.restaurant_menu_outlined,
            message: 'Henüz kategori yok.\n"Yeni Kategori Ekle" ile başlayın.',
          )
        else if (visible.isEmpty)
          const EmptyState(message: 'Bu filtrede ürün yok.')
        else if (_list)
          for (final item in visible)
            _ProductRow(
              item: item,
              onEdit: () => _editItem(context, ref, categories: all, categoryId: item.categoryId, item: item),
              onToggle: (v) => _updateItem(context, ref, item, {'available': v}),
            )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              mainAxisSpacing: AppSpacing.md,
              crossAxisSpacing: AppSpacing.md,
              childAspectRatio: 0.66,
            ),
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final item = visible[index];
              return _ProductCard(
                item: item,
                onEdit: () => _editItem(context, ref, categories: all, categoryId: item.categoryId, item: item),
                onToggleAvailable: () => _updateItem(context, ref, item, {'available': !item.available}),
                onToggleFavorite: () => _updateItem(context, ref, item, {'is_favorite': !item.isFavorite}),
                onPhoto: () => _setItemPhoto(context, ref, item),
              );
            },
          ),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.icon, required this.label, required this.onTap, this.primary = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: primary ? null : AppColors.background.withValues(alpha: 0.6),
          gradient: primary ? AppColors.orangeGradient : null,
          borderRadius: BorderRadius.zero,
          border: primary ? null : Border.all(color: AppColors.border, width: 1.5),
          boxShadow: primary ? AppColors.orangeGlow : null,
        ),
        child: InkWell(
          borderRadius: BorderRadius.zero,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: primary ? Colors.white : AppColors.ink),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: primary ? Colors.white : AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({required this.label, required this.selected, required this.onTap, this.icon});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? null : Colors.white,
            gradient: selected ? AppColors.orangeGradient : null,
            borderRadius: BorderRadius.zero,
            border: Border.all(color: selected ? Colors.transparent : AppColors.border, width: 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: selected ? Colors.white : AppColors.ink),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: selected ? Colors.white : AppColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.item,
    required this.onEdit,
    required this.onToggleAvailable,
    required this.onToggleFavorite,
    required this.onPhoto,
  });

  final VoidCallback onPhoto;
  final MenuItem item;
  final VoidCallback onEdit;
  final VoidCallback onToggleAvailable;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.zero,
        border: Border.all(
          color: item.isFavorite ? AppColors.primary.withValues(alpha: 0.6) : AppColors.border,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              children: [
                Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: GestureDetector(
                      onTap: onEdit,
                      child: ClipRRect(
                        borderRadius: BorderRadius.zero,
                        child: Opacity(
                          opacity: item.available ? 1 : 0.45,
                          child: MenuImage(path: item.imagePath, name: item.name),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: GestureDetector(
                    onTap: onToggleFavorite,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      child: Icon(
                        item.isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
                        color: item.isFavorite ? AppColors.amber : AppColors.muted,
                      ),
                    ),
                  ),
                ),
                Positioned(top: 4, left: 4, child: StockBadge(item: item)),
                Positioned(
                  bottom: 4,
                  right: 4,
                  child: Material(
                    color: Colors.white.withValues(alpha: 0.92),
                    child: IconButton(
                      tooltip: item.imagePath == null ? 'Fotoğraf ekle' : 'Fotoğrafı değiştir',
                      visualDensity: VisualDensity.compact,
                      onPressed: onPhoto,
                      icon: Icon(
                        item.imagePath == null ? Icons.add_a_photo_outlined : Icons.photo_camera_outlined,
                        size: 20,
                        color: AppColors.primaryDeep,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            item.name.toUpperCase(),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.15),
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            height: 46,
            child: Material(
              color: Colors.transparent,
              child: Ink(
                decoration: BoxDecoration(
                  gradient: AppColors.orangeGradient,
                  borderRadius: BorderRadius.zero,
                ),
                child: InkWell(
                  borderRadius: BorderRadius.zero,
                  onTap: onEdit,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            formatKurus(item.priceKurus),
                            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                          if (item.hotelPriceKurus != null)
                            Text(
                              '  Otel ${formatKurus(item.hotelPriceKurus!)}',
                              style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w500),
                            ),
                          const SizedBox(width: 6),
                          const Icon(Icons.edit, color: Colors.white, size: 18),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            height: 38,
            child: OutlinedButton.icon(
              onPressed: onToggleAvailable,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: EdgeInsets.zero,
                backgroundColor: (item.available ? AppColors.green : AppColors.red).withValues(alpha: 0.08),
                foregroundColor: item.available ? AppColors.green : AppColors.red,
                side: BorderSide(color: (item.available ? AppColors.green : AppColors.red).withValues(alpha: 0.5)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
                textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              icon: Icon(item.available ? Icons.check_circle_outline : Icons.remove_shopping_cart_outlined, size: 18),
              label: Text(item.available ? 'Satışta' : 'Satışta değil'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.item, required this.onEdit, required this.onToggle});

  final MenuItem item;
  final VoidCallback onEdit;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: AppColors.border),
      ),
      child: ListTile(
        onTap: onEdit,
        leading: ClipRRect(
          borderRadius: BorderRadius.zero,
          child: SizedBox(width: 48, height: 48, child: MenuImage(path: item.imagePath, name: item.name)),
        ),
        title: Row(
          children: [
            Flexible(child: Text(item.name, style: const TextStyle(fontWeight: FontWeight.w600))),
            if (item.isFavorite) ...[
              const SizedBox(width: 4),
              const Icon(Icons.star_rounded, size: 16, color: AppColors.amber),
            ],
          ],
        ),
        subtitle: Text([
          formatKurus(item.priceKurus),
          if (item.hotelPriceKurus != null) 'Otel ${formatKurus(item.hotelPriceKurus!)}',
          if (!item.showInQr) 'QR menüde yok',
          if (!item.available) 'Satışta değil',
          if (item.trackStock) 'Stok ${item.stockQty}',
        ].join(' · ')),
        trailing: Switch(value: item.available, onChanged: onToggle),
      ),
    );
  }
}

// ===================================================================
// Kategoriler ekranı (ekle, düzenle, sil, alt kategori, sırala)
// ===================================================================

class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(menuCategoriesProvider);
    final items = ref.watch(menuItemsProvider).value ?? const <MenuItem>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kategoriler'),
        actions: [
          IconButton(
            tooltip: 'Kategorileri sırala',
            icon: const Icon(Icons.swap_vert_rounded),
            onPressed: () => _sort<MenuCategory>(
              context,
              ref,
              title: 'Kategorileri sırala',
              table: 'menu_categories',
              items: _roots(categories.value ?? const []),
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
          nextOrder: _roots(categories.value ?? const []).length + 1,
        ),
        icon: const Icon(Icons.add),
        label: const Text('Kategori ekle'),
      ),
      body: AsyncView<List<MenuCategory>>(
        value: categories,
        onRetry: () => _reloadMenu(ref),
        builder: (all) {
          if (all.isEmpty) {
            return const EmptyState(icon: Icons.category_outlined, message: 'Henüz kategori yok.');
          }
          Widget tile(MenuCategory c, {required bool child}) {
            final children = all.where((x) => x.parentId == c.id).toList();
            final count = items.where((i) => i.categoryId == c.id).length;
            return Container(
              margin: EdgeInsets.only(left: child ? AppSpacing.xl : 0, bottom: AppSpacing.sm),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.zero,
                border: Border.all(color: AppColors.border),
              ),
              child: ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.zero,
                  child: SizedBox(width: 44, height: 44, child: MenuImage(path: c.imagePath, name: c.name)),
                ),
                title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text([
                  '$count ürün',
                  if (children.isNotEmpty) '${children.length} alt kategori',
                ].join(' · ')),
                onTap: () => _editCategory(context, ref, all: all, category: c),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) {
                    switch (v) {
                      case 'sub':
                        _editCategory(context, ref, all: all, parentId: c.id, nextOrder: children.length + 1);
                      case 'sortsub':
                        _sort<MenuCategory>(
                          context,
                          ref,
                          title: '${c.name}: alt kategorileri sırala',
                          table: 'menu_categories',
                          items: children,
                          id: (x) => x.id,
                          label: (x) => x.name,
                        );
                      case 'delete':
                        _deleteCategory(context, ref, c, itemCount: count, childCount: children.length);
                    }
                  },
                  itemBuilder: (_) => [
                    if (!child) const PopupMenuItem(value: 'sub', child: Text('Alt kategori ekle')),
                    if (children.length > 1) const PopupMenuItem(value: 'sortsub', child: Text('Alt kategorileri sırala')),
                    const PopupMenuItem(value: 'delete', child: Text('Sil')),
                  ],
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 96),
            children: [
              for (final root in _roots(all)) ...[
                tile(root, child: false),
                for (final c in all.where((x) => x.parentId == root.id)) tile(c, child: true),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _QuickAddSheet extends StatefulWidget {
  const _QuickAddSheet({required this.categories, required this.categoryId});

  final List<MenuCategory> categories;
  final String categoryId;

  @override
  State<_QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<_QuickAddSheet> {
  final _text = TextEditingController();
  late String _categoryId = widget.categoryId;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// "Türk kahvesi 60" / "Su 15,50" → (ad, kuruş). Fiyatsız satır atlanır.
  List<(String, int)> get _rows {
    final rows = <(String, int)>[];
    for (final raw in _text.text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final match = RegExp(r'^(.*?)[\s;:\-]+(₺?\s*[\d.,]+)\s*(₺|TL)?$').firstMatch(line);
      if (match == null) continue;
      final name = match.group(1)!.trim();
      final price = parseKurus(match.group(2)!);
      if (name.isEmpty || price == null) continue;
      rows.add((name, price));
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final flat = _flatCategories(widget.categories);
    return AppSheet(
      title: const Text('Hızlı ürün ekle'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _categoryId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Kategori'),
            items: [for (final (c, label) in flat) DropdownMenuItem(value: c.id, child: Text(label))],
            onChanged: (v) => setState(() => _categoryId = v ?? _categoryId),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _text,
            autofocus: true,
            minLines: 6,
            maxLines: 12,
            decoration: const InputDecoration(
              labelText: 'Her satıra bir ürün: ad ve fiyat',
              hintText: 'Türk kahvesi 60\nÇay 20\nSu 15,50',
              alignLabelWithHint: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            rows.isEmpty ? 'Satır sonuna fiyat yazın.' : '${rows.length} ürün eklenecek',
            style: const TextStyle(color: AppColors.muted),
          ),
        ],
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(
          onPressed: rows.isEmpty ? null : () => Navigator.of(context).pop((_categoryId, rows)),
          child: const Text('Ekle'),
        ),
      ],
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
          borderRadius: BorderRadius.zero,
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
  const _CategoryEdit({
    required this.name,
    required this.parentId,
    required this.imagePath,
    required this.printerIds,
  });

  final String name;
  final String? parentId;
  final String? imagePath;

  /// Siparişi gönderince fişin çıkacağı yazıcılar (mutfak, bar...).
  final Set<String> printerIds;
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({
    required this.category,
    required this.all,
    required this.parentId,
    required this.businessId,
    this.printers = const [],
    this.printerIds = const {},
  });

  final MenuCategory? category;
  final List<MenuCategory> all;
  final String? parentId;
  final String businessId;
  final List<Printer> printers;
  final Set<String> printerIds;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final _name = TextEditingController(text: widget.category?.name ?? '');
  late String? _parentId = widget.parentId;
  late String? _imagePath = widget.category?.imagePath;
  late final Set<String> _printerIds = {...widget.printerIds};

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(
      _CategoryEdit(name: name, parentId: _parentId, imagePath: _imagePath, printerIds: _printerIds),
    );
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
            const Text('Fiş yazıcısı (siparişi gönderince)', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: AppSpacing.xs),
            if (widget.printers.isEmpty)
              const Text('Yazıcı yok. Ayarlar > Yazıcılar bölümünden ekleyin.', style: TextStyle(color: AppColors.muted))
            else ...[
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final p in widget.printers)
                    FilterChip(
                      label: Text(p.name),
                      selected: _printerIds.contains(p.id),
                      onSelected: (v) => setState(() => v ? _printerIds.add(p.id) : _printerIds.remove(p.id)),
                    ),
                ],
              ),
              if (_parentId != null && _printerIds.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: AppSpacing.xs),
                  child: Text('Seçilmezse üst kategorinin yazıcısı kullanılır.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12)),
                ),
            ],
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
    this.hotelPriceKurus,
    this.description,
    this.available = true,
    this.isFavorite = false,
    this.imagePath,
    this.trackStock = false,
    this.stockQty,
    this.delete = false,
  });

  final String name;
  final String categoryId;
  final int priceKurus;

  /// Otel müşterisine özel fiyat; null: yok (normal fiyat).
  final int? hotelPriceKurus;
  final String? description;
  final bool available;
  final bool isFavorite;
  final String? imagePath;
  final bool trackStock;

  /// Elle girilen stok adedi; null ise stok sayısı değiştirilmez
  /// (satışlar arada stoğu düşürmüş olabilir).
  final int? stockQty;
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
  late final _hotelPrice = TextEditingController(
    text: widget.item?.hotelPriceKurus == null ? '' : kurusToInput(widget.item!.hotelPriceKurus!),
  );
  late bool _hasHotelPrice = widget.item?.hotelPriceKurus != null;
  String? _hotelPriceError;
  late final _description = TextEditingController(text: widget.item?.description ?? '');
  late String _categoryId = widget.item?.categoryId ?? widget.categoryId;
  late bool _available = widget.item?.available ?? true;
  late bool _favorite = widget.item?.isFavorite ?? false;
  late String? _imagePath = widget.item?.imagePath;
  late bool _trackStock = widget.item?.trackStock ?? false;
  late final _stock = TextEditingController(text: '${widget.item?.stockQty ?? 0}');
  late final String _initialStock = _stock.text;
  String? _priceError;
  String? _stockError;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _hotelPrice.dispose();
    _description.dispose();
    _stock.dispose();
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
    final hotelPrice = _hasHotelPrice ? parseKurus(_hotelPrice.text) : null;
    if (_hasHotelPrice && hotelPrice == null) {
      setState(() => _hotelPriceError = 'Otel fiyatını yazın (ör. 40 ya da 37,50)');
      return;
    }
    final stockText = _stock.text.trim();
    final stock = int.tryParse(stockText.replaceAll('−', '-'));
    if (_trackStock && stock == null) {
      setState(() => _stockError = 'Stok adedini tam sayı yazın (ör. 24 ya da -3)');
      return;
    }
    final description = _description.text.trim();
    Navigator.of(context).pop(_ItemEdit(
      name: name,
      categoryId: _categoryId,
      priceKurus: price,
      hotelPriceKurus: hotelPrice,
      description: description.isEmpty ? null : description,
      available: _available,
      isFavorite: _favorite,
      imagePath: _imagePath,
      trackStock: _trackStock,
      stockQty: _trackStock && (widget.item == null || stockText != _initialStock || !widget.item!.trackStock) ? stock : null,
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
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Otel fiyatı'),
              subtitle: const Text('Otel müşterisi adisyonunda bu fiyat uygulanır'),
              value: _hasHotelPrice,
              onChanged: (v) => setState(() => _hasHotelPrice = v),
            ),
            if (_hasHotelPrice)
              TextField(
                controller: _hotelPrice,
                autofocus: _hotelPrice.text.isEmpty,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Otel fiyatı',
                  suffixText: '₺',
                  errorText: _hotelPriceError,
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
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Stok takibi'),
              subtitle: const Text('Her satışta düşer, iptalde geri gelir. Eksiye düşse de satış devam eder.'),
              value: _trackStock,
              onChanged: (v) => setState(() => _trackStock = v),
            ),
            if (_trackStock)
              TextField(
                controller: _stock,
                keyboardType: const TextInputType.numberWithOptions(signed: true),
                decoration: InputDecoration(
                  labelText: 'Stok adedi',
                  helperText: 'Şu anki elinizdeki adet',
                  errorText: _stockError,
                ),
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

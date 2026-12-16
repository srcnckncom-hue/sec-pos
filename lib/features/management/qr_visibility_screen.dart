import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/supabase.dart';
import '../../core/text/normalize.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../settings/settings_widgets.dart';

/// QR Menü İçeriği: hangi kategori ve ürünlerin QR menüde görüneceği.
/// Kategori kapalıysa içindeki ürünler ve alt kategoriler QR menüde görünmez.
/// Adisyon (garson, kasa) tarafında her şey görünmeye devam eder.
/// Sunucu: `set_qr_visibility`, `qr_item_visible`.
class QrVisibilityScreen extends ConsumerStatefulWidget {
  const QrVisibilityScreen({super.key});

  @override
  ConsumerState<QrVisibilityScreen> createState() => _QrVisibilityScreenState();
}

class _QrVisibilityScreenState extends ConsumerState<QrVisibilityScreen> {
  final _search = TextEditingController();
  final Set<String> _open = {};
  bool _busy = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _set({List<String> categories = const [], List<String> items = const [], required bool show}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await runAction(context, () async {
      await supabase.rpc('set_qr_visibility', params: {
        'p_category_ids': categories,
        'p_item_ids': items,
        'p_show': show,
      });
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      ref.invalidate(menuCategoriesProvider);
      ref.invalidate(menuItemsProvider);
    }
  }

  Future<void> _all(List<MenuCategory> cats, List<MenuItem> items, bool show) async {
    final confirmed = await confirmDialog(
      context,
      title: show ? 'Tümünü QR menüde göster' : 'Tümünü QR menüden kaldır',
      message: show
          ? 'Bütün kategoriler ve ürünler QR menüde görünecek. Emin misiniz?'
          : 'QR menü boş kalacak; sonra istediğiniz kategori ve ürünleri açarsınız. Emin misiniz?',
      confirmLabel: show ? 'Evet, göster' : 'Evet, kaldır',
    );
    if (!confirmed) return;
    await _set(categories: [for (final c in cats) c.id], items: [for (final i in items) i.id], show: show);
  }

  @override
  Widget build(BuildContext context) {
    final cats = ref.watch(menuCategoriesProvider);
    final items = ref.watch(menuItemsProvider);
    return SettingsPage(
      title: 'QR Menü İçeriği',
      icon: Icons.qr_code_2_rounded,
      children: [
        AsyncView<List<MenuCategory>>(
          value: cats,
          onRetry: () => ref.invalidate(menuCategoriesProvider),
          builder: (allCats) => AsyncView<List<MenuItem>>(
            value: items,
            onRetry: () => ref.invalidate(menuItemsProvider),
            builder: (allItems) => _body(allCats, allItems),
          ),
        ),
      ],
    );
  }

  Widget _body(List<MenuCategory> cats, List<MenuItem> items) {
    final ids = {for (final c in cats) c.id};
    final roots = cats.where((c) => c.parentId == null || !ids.contains(c.parentId)).toList();
    final childrenOf = <String, List<MenuCategory>>{};
    for (final c in cats) {
      if (c.parentId != null && ids.contains(c.parentId)) (childrenOf[c.parentId!] ??= []).add(c);
    }
    final itemsOf = <String, List<MenuItem>>{};
    for (final i in items) {
      (itemsOf[i.categoryId] ??= []).add(i);
    }
    final catById = {for (final c in cats) c.id: c};
    bool visible(MenuItem i) {
      final c = catById[i.categoryId];
      if (c == null || !c.showInQr || !i.showInQr) return false;
      final p = c.parentId == null ? null : catById[c.parentId];
      return p == null || p.showInQr;
    }

    final shown = items.where(visible).length;
    final q = foldForSearch(_search.text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const InfoBanner(
          text: 'QR menüde yalnız açık olan kategoriler ve ürünler görünür. Kategori kapalıysa içindeki '
              'ürünler de görünmez. Garson ve kasa ekranlarında her şey görünmeye devam eder.',
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: Text(
                'QR menüde $shown / ${items.length} ürün görünüyor',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _all(cats, items, false),
              child: const Text('Tümünü kaldır'),
            ),
            const SizedBox(width: AppSpacing.sm),
            FilledButton(
              onPressed: _busy ? null : () => _all(cats, items, true),
              child: const Text('Tümünü göster'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Ürün ara'),
        ),
        const SizedBox(height: AppSpacing.md),
        if (q.isNotEmpty)
          for (final i in items.where((i) => foldForSearch(i.name).contains(q)))
            _ItemRow(
              item: i,
              subtitle: catById[i.categoryId]?.name,
              blockedByCategory: i.showInQr && !visible(i),
              busy: _busy,
              onChanged: (v) => _set(items: [i.id], show: v),
            )
        else
          for (final root in roots)
            _CategoryBlock(
              category: root,
              children: childrenOf[root.id] ?? const [],
              itemsOf: itemsOf,
              visible: visible,
              open: _open.contains(root.id),
              busy: _busy,
              onToggleOpen: () => setState(() => _open.contains(root.id) ? _open.remove(root.id) : _open.add(root.id)),
              onCategory: (c, v) => _set(categories: [c.id], show: v),
              onItem: (i, v) => _set(items: [i.id], show: v),
              onCategoryItems: (list, v) => _set(items: [for (final i in list) i.id], show: v),
            ),
      ],
    );
  }
}

class _CategoryBlock extends StatelessWidget {
  const _CategoryBlock({
    required this.category,
    required this.children,
    required this.itemsOf,
    required this.visible,
    required this.open,
    required this.busy,
    required this.onToggleOpen,
    required this.onCategory,
    required this.onItem,
    required this.onCategoryItems,
  });

  final MenuCategory category;
  final List<MenuCategory> children;
  final Map<String, List<MenuItem>> itemsOf;
  final bool Function(MenuItem) visible;
  final bool open;
  final bool busy;
  final VoidCallback onToggleOpen;
  final void Function(MenuCategory, bool) onCategory;
  final void Function(MenuItem, bool) onItem;
  final void Function(List<MenuItem>, bool) onCategoryItems;

  @override
  Widget build(BuildContext context) {
    final all = [
      ...?itemsOf[category.id],
      for (final c in children) ...?itemsOf[c.id],
    ];
    final shown = all.where(visible).length;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: category.showInQr ? AppColors.primary.withValues(alpha: 0.5) : AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggleOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, 6, AppSpacing.sm, 6),
              child: Row(
                children: [
                  Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: AppColors.muted),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(category.name.toUpperCase(),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        Text(
                          category.showInQr ? 'QR menüde $shown / ${all.length} ürün' : 'QR menüde görünmüyor',
                          style: const TextStyle(fontSize: 11, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  Switch(value: category.showInQr, onChanged: busy ? null : (v) => onCategory(category, v)),
                ],
              ),
            ),
          ),
          if (open) ...[
            const Divider(height: 1, color: AppColors.border),
            if (all.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, 6, AppSpacing.md, 0),
                child: Row(
                  children: [
                    const Spacer(),
                    TextButton(
                      onPressed: busy ? null : () => onCategoryItems(all, false),
                      child: const Text('Ürünleri kaldır'),
                    ),
                    TextButton(
                      onPressed: busy ? null : () => onCategoryItems(all, true),
                      child: const Text('Ürünleri göster'),
                    ),
                  ],
                ),
              ),
            for (final i in itemsOf[category.id] ?? const <MenuItem>[])
              _ItemRow(
                item: i,
                blockedByCategory: i.showInQr && !visible(i),
                busy: busy,
                onChanged: (v) => onItem(i, v),
              ),
            for (final sub in children) ...[
              Container(
                color: AppColors.background.withValues(alpha: 0.6),
                padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 4, AppSpacing.sm, 4),
                child: Row(
                  children: [
                    const Icon(Icons.subdirectory_arrow_right_rounded, size: 16, color: AppColors.muted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(sub.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                    Switch(value: sub.showInQr, onChanged: busy ? null : (v) => onCategory(sub, v)),
                  ],
                ),
              ),
              for (final i in itemsOf[sub.id] ?? const <MenuItem>[])
                _ItemRow(
                  item: i,
                  indent: true,
                  blockedByCategory: i.showInQr && !visible(i),
                  busy: busy,
                  onChanged: (v) => onItem(i, v),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.blockedByCategory,
    required this.busy,
    required this.onChanged,
    this.subtitle,
    this.indent = false,
  });

  final MenuItem item;
  final bool blockedByCategory;
  final bool busy;
  final ValueChanged<bool> onChanged;
  final String? subtitle;
  final bool indent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(indent ? 52 : 36, 0, AppSpacing.sm, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name, style: const TextStyle(fontSize: 13)),
                Text(
                  [
                    formatKurus(item.priceKurus),
                    ?subtitle,
                    if (blockedByCategory) 'kategori kapalı',
                  ].join(' · '),
                  style: TextStyle(fontSize: 11, color: blockedByCategory ? const Color(0xFFE08A2E) : AppColors.muted),
                ),
              ],
            ),
          ),
          Switch(value: item.showInQr, onChanged: busy ? null : onChanged),
        ],
      ),
    );
  }
}

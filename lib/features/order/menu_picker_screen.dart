import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../data/models.dart';
import '../../data/order_models.dart';
import '../../data/providers.dart';

/// Ürün seçimi: kategori sekmeleri + ürün kartları. Dokunulan ürün sepete
/// eklenir; "Gönder" ile sepet sipariş ekranına döner.
class MenuPickerScreen extends ConsumerStatefulWidget {
  const MenuPickerScreen({super.key, required this.title});

  final String title;

  @override
  ConsumerState<MenuPickerScreen> createState() => _MenuPickerScreenState();
}

class _MenuPickerScreenState extends ConsumerState<MenuPickerScreen> {
  final Map<String, CartLine> _cart = {};

  int get _count => _cart.values.fold(0, (sum, l) => sum + l.quantity);
  int get _total => _cart.values.fold(0, (sum, l) => sum + l.totalKurus);

  void _add(MenuItem item) {
    setState(() {
      final line = _cart[item.id];
      if (line == null) {
        _cart[item.id] = CartLine(item: item);
      } else {
        line.quantity++;
      }
    });
  }

  Future<void> _openCart() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          void update(VoidCallback change) {
            setState(change);
            setSheetState(() {});
          }

          final lines = _cart.values.toList();
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.75,
              ),
              child: lines.isEmpty
                  ? const SizedBox(height: 160, child: EmptyState(message: 'Sepet boş.'))
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final line in lines)
                          ListTile(
                            title: Text(line.item.name),
                            subtitle: Text(
                              [
                                formatKurus(line.totalKurus),
                                if (line.note != null && line.note!.isNotEmpty) 'Not: ${line.note}',
                              ].join(' · '),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Not',
                                  icon: const Icon(Icons.sticky_note_2_outlined),
                                  onPressed: () async {
                                    final note = await _noteDialog(context, line.note);
                                    if (note != null) update(() => line.note = note);
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline),
                                  onPressed: () => update(() {
                                    if (line.quantity > 1) {
                                      line.quantity--;
                                    } else {
                                      _cart.remove(line.item.id);
                                    }
                                  }),
                                ),
                                Text('${line.quantity}',
                                    style: Theme.of(context).textTheme.titleMedium),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () => update(() => line.quantity++),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }

  Future<String?> _noteDialog(BuildContext context, String? initial) {
    final controller = TextEditingController(text: initial ?? '');
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ürün notu'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'ör. Az şekerli, buzsuz'),
          onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Tamam'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(menuCategoriesProvider);
    final items = ref.watch(menuItemsProvider);
    final theme = Theme.of(context);

    return Material(
      child: AsyncView<List<MenuCategory>>(
      value: categories,
      onRetry: () => ref.invalidate(menuCategoriesProvider),
      builder: (categoryList) {
        final itemList = items.value ?? const <MenuItem>[];
        return DefaultTabController(
          length: categoryList.isEmpty ? 1 : categoryList.length,
          child: Scaffold(
            appBar: AppBar(
              title: Text(widget.title),
              bottom: categoryList.isEmpty
                  ? null
                  : TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      tabs: [for (final c in categoryList) Tab(text: c.name)],
                    ),
            ),
            body: categoryList.isEmpty
                ? const EmptyState(
                    icon: Icons.restaurant_menu_outlined,
                    message: 'Menüde ürün yok.\nSol menü > Kategoriler ve ürünler.',
                  )
                : TabBarView(
                    children: [
                      for (final category in categoryList)
                        _ItemGrid(
                          items: itemList.where((i) => i.categoryId == category.id).toList(),
                          cart: _cart,
                          onTap: _add,
                        ),
                    ],
                  ),
            bottomNavigationBar: _cart.isEmpty
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _openCart,
                              child: Text(
                                'Sepet: $_count ürün · ${formatKurus(_total)}',
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          FilledButton.icon(
                            onPressed: () =>
                                Navigator.of(context).pop(_cart.values.toList()),
                            icon: const Icon(Icons.send),
                            label: const Text('Gönder'),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        );
      },
      ),
    );
  }
}

class _ItemGrid extends StatelessWidget {
  const _ItemGrid({required this.items, required this.cart, required this.onTap});

  final List<MenuItem> items;
  final Map<String, CartLine> cart;
  final void Function(MenuItem item) onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (items.isEmpty) return const EmptyState(message: 'Bu kategoride ürün yok.');
    return GridView.builder(
      padding: const EdgeInsets.all(AppSpacing.md),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 180,
        mainAxisSpacing: AppSpacing.sm,
        crossAxisSpacing: AppSpacing.sm,
        childAspectRatio: 1.3,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final quantity = cart[item.id]?.quantity ?? 0;
        return Card(
          clipBehavior: Clip.antiAlias,
          color: quantity > 0 ? theme.colorScheme.primaryContainer : null,
          child: InkWell(
            onTap: item.available ? () => onTap(item) : null,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: item.available ? null : theme.disabledColor,
                          ),
                        ),
                      ),
                      if (quantity > 0)
                        CircleAvatar(
                          radius: 13,
                          backgroundColor: theme.colorScheme.primary,
                          child: Text(
                            '$quantity',
                            style: TextStyle(
                              color: theme.colorScheme.onPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    item.available ? formatKurus(item.priceKurus) : 'Stokta yok',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: item.available ? null : theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

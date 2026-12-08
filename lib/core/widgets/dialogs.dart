import 'dart:async';

import 'package:flutter/material.dart';

import '../platform/desktop.dart';
import '../supabase/supabase.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Geniş ekranda (bilgisayar programı, yatay tablet) pencereler ortada açılır.
bool useCenteredDialogs(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;

/// Uygulamadaki tüm açılır pencereler: telefonda alttan gelir, bilgisayarda
/// ortada açılır (modal). `showDialog` yerine bu kullanılır.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = 560,
}) {
  if (useCenteredDialogs(context)) {
    return showDialog<T>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.lg),
            child: builder(dialogContext),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.zero,
    ),
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(sheetContext).viewInsets.bottom),
      child: builder(sheetContext),
    ),
  );
}

/// AlertDialog ile aynı parametreler; alttan açılan pencere görünümü:
/// başlık + kapat (X), kaydırılabilir içerik, altta tam genişlik düğmeler.
class AppSheet extends StatelessWidget {
  const AppSheet({super.key, this.title, this.content, this.actions = const []});

  final Widget? title;
  final Widget? content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.lg, AppSpacing.md),
              child: Row(
                children: [
                  Expanded(
                    child: DefaultTextStyle(
                      style: theme.textTheme.titleMedium!.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
                      child: title!,
                    ),
                  ),
                  SheetCloseButton(onPressed: () => Navigator.of(context).pop()),
                ],
              ),
            ),
          if (content != null)
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                child: content,
              ),
            ),
          if (actions.isNotEmpty)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.lg, AppSpacing.xl, AppSpacing.lg),
                child: Row(
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(width: AppSpacing.sm),
                      Expanded(child: SizedBox(height: 52, child: actions[i])),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class SheetCloseButton extends StatelessWidget {
  const SheetCloseButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      height: 48,
      child: Material(
        color: AppColors.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: const BorderSide(color: AppColors.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.zero,
          onTap: onPressed,
          child: const Icon(Icons.close, color: AppColors.muted),
        ),
      ),
    );
  }
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Sil',
  bool destructive = true,
}) async {
  final result = await showAppSheet<bool>(
    context: context,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return AppSheet(
        title: Text(title),
        content: Text(message, style: const TextStyle(fontSize: 16)),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError)
                : null,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

OverlayEntry? _toast;
Timer? _toastTimer;

/// Kısa bildirim: ekranın en üstünde, beyaz zemin üzerine siyah yazı.
void showMessage(BuildContext context, String message) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _toastTimer?.cancel();
  _toast?.remove();
  final entry = OverlayEntry(builder: (_) => _Toast(message: message));
  _toast = entry;
  overlay.insert(entry);
  unawaited(playAlertSound());
  _toastTimer = Timer(const Duration(milliseconds: 3200), () {
    if (_toast == entry) {
      entry.remove();
      _toast = null;
    }
  });
}

class _Toast extends StatelessWidget {
  const _Toast({required this.message});

  final String message;

  /// Hata / uyarı mesajı mı (turuncu kutu)?
  bool get _isProblem {
    final m = message.toLowerCase();
    return const ['amadı', 'emedi', 'amaz', 'emez', 'hata', 'yok', 'geçersiz', 'dolmuş', 'önce ', 'kontrol edin']
        .any(m.contains);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final wide = media.size.width >= 600;
    // Beyaz kutu; üstte renkli şerit (başarı: turkuaz, uyarı: turuncu).
    final tone = _isProblem ? const Color(0xFFE08A2E) : AppColors.primary;
    final box = Container(
      width: wide ? 210 : null,
      height: wide ? 170 : null,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: tone, width: 4)),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 18, offset: Offset(0, 8))],
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      child: Column(
        mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(_isProblem ? 'UYARI' : 'BİLGİ',
                  style: TextStyle(color: tone, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.5)),
              const Spacer(),
              Icon(_isProblem ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
                  color: tone, size: 20),
            ],
          ),
          if (wide) const Spacer() else const SizedBox(height: 10),
          Text(
            message,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.ink, fontSize: 13, fontWeight: FontWeight.w500, height: 1.3),
          ),
          if (wide) const Spacer(),
        ],
      ),
    );
    return Positioned(
      right: wide ? 24 : 16,
      left: wide ? null : 16,
      bottom: media.padding.bottom + (wide ? 24 : 16),
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(offset: Offset(0, 24 * (1 - t)), child: child),
          ),
          child: Material(type: MaterialType.transparency, child: box),
        ),
      ),
    );
  }
}

/// Sunucu işlemini çalıştırır; hata olursa mesaj gösterir.
/// Başarılıysa true döner.
Future<bool> runAction(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
}) async {
  try {
    await action();
    if (success != null && context.mounted) showMessage(context, success);
    return true;
  } catch (e) {
    if (context.mounted) showMessage(context, errorMessage(e));
    return false;
  }
}

/// Tek alanlı ad girişi (bölüm, kategori, not gibi).
Future<String?> nameDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String label = 'Ad',
  bool allowEmpty = false,
}) {
  return showAppSheet<String>(
    context: context,
    builder: (context) => _NameDialog(
      title: title,
      initial: initial,
      label: label,
      allowEmpty: allowEmpty,
    ),
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.label,
    required this.allowEmpty,
  });

  final String title;
  final String initial;
  final String label;
  final bool allowEmpty;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty && !widget.allowEmpty) return;
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: widget.label),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Kaydet')),
      ],
    );
  }
}

/// Sürükleyerek sıralama. Dönen değer yeni sıradaki id'ler; vazgeçilirse null.
Future<List<String>?> showReorderSheet<T>(
  BuildContext context, {
  required String title,
  required List<T> items,
  required String Function(T item) id,
  required String Function(T item) label,
}) {
  return showAppSheet<List<String>>(
    context: context,
    builder: (_) => _ReorderSheet<T>(title: title, items: items, id: id, label: label),
  );
}

class _ReorderSheet<T> extends StatefulWidget {
  const _ReorderSheet({required this.title, required this.items, required this.id, required this.label});

  final String title;
  final List<T> items;
  final String Function(T item) id;
  final String Function(T item) label;

  @override
  State<_ReorderSheet<T>> createState() => _ReorderSheetState<T>();
}

class _ReorderSheetState<T> extends State<_ReorderSheet<T>> {
  late final List<T> _items = [...widget.items];

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.lg, AppSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
                SheetCloseButton(onPressed: () => Navigator.of(context).pop()),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.xl),
            child: Text('Oklarla ya da sağdaki tutamaktan sürükleyerek sıralayın.', style: TextStyle(color: AppColors.muted)),
          ),
          const SizedBox(height: AppSpacing.sm),
          Flexible(
            child: ReorderableListView.builder(
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              itemCount: _items.length,
              // onReorderItem: newIndex, taşınan öğe çıkarıldıktan sonraki yerdir
              // (eski onReorder'daki "newIndex--" düzeltmesi gerekmez).
              onReorderItem: (oldIndex, newIndex) => setState(() {
                _items.insert(newIndex.clamp(0, _items.length - 1), _items.removeAt(oldIndex));
              }),
              itemBuilder: (context, index) {
                final item = _items[index];
                return Container(
                  key: ValueKey(widget.id(item)),
                  margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.zero,
                    border: Border.all(color: AppColors.border),
                  ),
                  child: ListTile(
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: AppColors.primary,
                      child: Text('${index + 1}',
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                    title: Text(widget.label(item)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Yukarı',
                          visualDensity: VisualDensity.compact,
                          onPressed: index == 0 ? null : () => setState(() => _items.insert(index - 1, _items.removeAt(index))),
                          icon: const Icon(Icons.keyboard_arrow_up_rounded),
                        ),
                        IconButton(
                          tooltip: 'Aşağı',
                          visualDensity: VisualDensity.compact,
                          onPressed: index == _items.length - 1
                              ? null
                              : () => setState(() => _items.insert(index + 1, _items.removeAt(index))),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                        ReorderableDragStartListener(
                          index: index,
                          child: const Padding(
                            padding: EdgeInsets.all(8),
                            child: Icon(Icons.drag_handle_rounded),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop([for (final i in _items) widget.id(i)]),
                  child: const Text('Sırayı kaydet'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Sıralamayı sunucuya kaydeder (yalnız patron).
Future<void> saveSortOrder(String table, List<String> ids) async {
  await supabase.rpc('set_sort_order', params: {'p_table': table, 'p_ids': ids});
}

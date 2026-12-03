import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/qr/qr_export.dart';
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

/// Masa QR kodları: her masanın kendine özel QR'ı; masaüstünde PNG olarak
/// tek tek, PDF olarak toplu indirilir. Yenilenen QR'ın eskisi geçersizdir.
class QrCodesScreen extends ConsumerStatefulWidget {
  const QrCodesScreen({super.key});

  @override
  ConsumerState<QrCodesScreen> createState() => _QrCodesScreenState();
}

class _QrCodesScreenState extends ConsumerState<QrCodesScreen> {
  String? _areaId;
  bool _busy = false;

  String get _code => ref.read(staffSessionProvider).value?.businessCode ?? '';
  String _url(DiningTable t) => tableQrUrl(_code, t);

  Future<void> _downloadBusinessPng(String businessName) async {
    setState(() => _busy = true);
    try {
      final bytes = await tableQrPng(url: businessQrUrl(_code), title: businessName, subtitle: 'Menü');
      final saved = await saveBytesWithDialog(
        bytes: bytes,
        suggestedName: 'qr-${fileSafe(businessName)}-menu.png',
        mimeType: 'image/png',
        extension: 'png',
        typeLabel: 'PNG resmi',
      );
      if (saved && mounted) showMessage(context, 'Menü QR kodu kaydedildi');
    } catch (e) {
      if (mounted) showMessage(context, 'Kaydedilemedi: ${errorMessage(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _downloadPng(DiningTable table, String areaName) async {
    setState(() => _busy = true);
    try {
      final bytes = await tableQrPng(url: _url(table), title: table.name, subtitle: areaName);
      final saved = await saveBytesWithDialog(
        bytes: bytes,
        suggestedName: 'qr-${fileSafe(table.name)}.png',
        mimeType: 'image/png',
        extension: 'png',
        typeLabel: 'PNG resmi',
      );
      if (saved && mounted) showMessage(context, '${table.name} QR kodu kaydedildi');
    } catch (e) {
      if (mounted) showMessage(context, 'Kaydedilemedi: ${errorMessage(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _downloadPdf(List<DiningTable> tables, Map<String, String> areaNames) async {
    if (tables.isEmpty) return;
    final business = ref.read(staffSessionProvider).value?.businessName ?? 'SEC POS';
    setState(() => _busy = true);
    try {
      final bytes = await tablesQrPdf(
        businessName: business,
        items: [
          for (final t in tables)
            QrPdfItem(title: t.name, subtitle: areaNames[t.areaId] ?? '', url: _url(t)),
        ],
      );
      final saved = await saveBytesWithDialog(
        bytes: bytes,
        suggestedName: 'qr-kodlari-${fileSafe(business)}.pdf',
        mimeType: 'application/pdf',
        extension: 'pdf',
        typeLabel: 'PDF',
      );
      if (saved && mounted) showMessage(context, '${tables.length} masanın QR kodu kaydedildi');
    } catch (e) {
      if (mounted) showMessage(context, 'Kaydedilemedi: ${errorMessage(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _regenerate(DiningTable table) async {
    final confirmed = await confirmDialog(
      context,
      title: 'QR kodunu yenile',
      message: '${table.name} için yeni QR kodu oluşturulacak. Masadaki eski QR artık çalışmaz; '
          'yenisini indirip değiştirmeniz gerekir.',
      confirmLabel: 'Yenile',
      destructive: false,
    );
    if (!confirmed || !mounted) return;
    final ok = await runAction(
      context,
      () async {
        await supabase.rpc('regenerate_table_qr', params: {'p_table_id': table.id});
      },
      success: '${table.name} QR kodu yenilendi',
    );
    if (ok) ref.invalidate(tablesProvider);
  }

  void _preview(DiningTable table, String areaName) {
    showAppSheet<void>(
      context: context,
      builder: (context) => AppSheet(
        title: Text(table.name),
        content: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.border),
              ),
              child: QrImageView(data: _url(table), size: 260, backgroundColor: Colors.white),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(areaName, style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: AppSpacing.xs),
            SelectableText(_url(table), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ],
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Kapat')),
          if (canSaveFiles)
            FilledButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                _downloadPng(table, areaName);
              },
              icon: const Icon(Icons.download_rounded),
              label: const Text('PNG indir'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final areas = ref.watch(areasProvider).value ?? const <Area>[];
    final tables = ref.watch(tablesProvider);
    final name = ref.watch(staffSessionProvider).value?.businessName ?? 'S';
    final areaNames = {for (final a in areas) a.id: a.name};

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            BrandTopBar(
              badge: name.isEmpty ? 'S' : name[0].toUpperCase(),
              onBack: () => Navigator.of(context).maybePop(),
              title: 'Masa QR Kodları',
              trailing: _busy
                  ? const SizedBox(
                      width: 48,
                      height: 48,
                      child: Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : null,
            ),
            PillTabs(
              labels: ['Tümü', for (final a in areas) a.name],
              selected: _areaId == null ? 0 : areas.indexWhere((a) => a.id == _areaId) + 1,
              onSelect: (i) => setState(() => _areaId = i == 0 ? null : areas[i - 1].id),
            ),
            Expanded(
              child: AsyncView<List<DiningTable>>(
                value: tables,
                onRetry: () => ref.invalidate(tablesProvider),
                builder: (list) {
                  final visible = (_areaId == null ? [...list] : list.where((t) => t.areaId == _areaId).toList())
                    ..sort((a, b) => naturalCompare(a.name, b.name));
                  if (visible.isEmpty) {
                    return const EmptyState(
                      icon: Icons.qr_code_2_rounded,
                      message: 'Masa yok.\nAyarlar > Oturma Düzeni ile masa ekleyin.',
                    );
                  }
                  return ListView(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: AppColors.primary, width: 1.5),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 96,
                              height: 96,
                              child: QrImageView(data: businessQrUrl(_code), backgroundColor: Colors.white),
                            ),
                            const SizedBox(width: AppSpacing.lg),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('İşletme menü QR',
                                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: AppSpacing.xs),
                                  const Text('Masasız menü: vitrin, kapı, paket servis. Garson çağırma yoktur.',
                                      style: TextStyle(color: AppColors.muted, fontSize: 13)),
                                  const SizedBox(height: AppSpacing.xs),
                                  SelectableText(businessQrUrl(_code),
                                      style: const TextStyle(color: AppColors.primaryDeep, fontSize: 12)),
                                ],
                              ),
                            ),
                            if (canSaveFiles)
                              IconButton.filled(
                                tooltip: 'PNG indir',
                                onPressed: _busy ? null : () => _downloadBusinessPng(name),
                                icon: const Icon(Icons.download_rounded),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '${visible.length} masa · her masanın QR kodu farklıdır',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            if (canSaveFiles)
                              SizedBox(
                                height: 52,
                                child: FilledButton.icon(
                                  onPressed: _busy ? null : () => _downloadPdf(visible, areaNames),
                                  icon: const Icon(Icons.picture_as_pdf_rounded),
                                  label: Text(_areaId == null ? 'Tümünü PDF indir' : 'Bu bölümü PDF indir'),
                                ),
                              )
                            else
                              const Text(
                                'QR kodlarını indirmek ve yazdırmak için masaüstü programını kullanın.',
                                style: TextStyle(color: AppColors.muted),
                              ),
                          ],
                        ),
                      ),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 230,
                          mainAxisSpacing: AppSpacing.md,
                          crossAxisSpacing: AppSpacing.md,
                          childAspectRatio: 0.72,
                        ),
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final t = visible[index];
                          final areaName = areaNames[t.areaId] ?? '';
                          return Container(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: AppColors.border, width: 1.5),
                            ),
                            child: Column(
                              children: [
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => _preview(t, areaName),
                                    child: QrImageView(data: _url(t), backgroundColor: Colors.white),
                                  ),
                                ),
                                Text(t.name.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                                Text(areaName, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                                const SizedBox(height: AppSpacing.sm),
                                Row(
                                  children: [
                                    if (canSaveFiles)
                                      Expanded(
                                        child: FilledButton(
                                          style: FilledButton.styleFrom(
                                            minimumSize: const Size(0, 40),
                                            padding: EdgeInsets.zero,
                                          ),
                                          onPressed: _busy ? null : () => _downloadPng(t, areaName),
                                          child: const Icon(Icons.download_rounded),
                                        ),
                                      ),
                                    if (canSaveFiles) const SizedBox(width: AppSpacing.sm),
                                    Expanded(
                                      child: OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 40),
                                          padding: EdgeInsets.zero,
                                        ),
                                        onPressed: _busy ? null : () => _regenerate(t),
                                        child: const Icon(Icons.autorenew_rounded),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

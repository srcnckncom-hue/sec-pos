import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// "QR" etiketi: ürün ya da masa siparişi müşterinin QR menüsünden geldi.
class QrSourceChip extends StatelessWidget {
  const QrSourceChip({super.key, this.onDark = false, this.label = 'QR'});

  /// Turkuaz/koyu kart üstünde beyaz zemin.
  final bool onDark;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: onDark ? Colors.white : AppColors.green.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.qr_code_2_rounded, size: 12, color: AppColors.green),
          const SizedBox(width: 2),
          Text(label,
              style: const TextStyle(color: AppColors.green, fontSize: 11, fontWeight: FontWeight.w800, height: 1.1)),
        ],
      ),
    );
  }
}

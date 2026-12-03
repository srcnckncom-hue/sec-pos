import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../theme/app_colors.dart';

/// Stok takibi açık üründe kalan adet. 0 ve altı kırmızı (satış durmaz).
class StockBadge extends StatelessWidget {
  const StockBadge({super.key, required this.item});

  final MenuItem item;

  @override
  Widget build(BuildContext context) {
    if (!item.trackStock) return const SizedBox.shrink();
    final low = item.stockQty <= 0;
    final color = low ? AppColors.red : AppColors.ink;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: low ? AppColors.red.withValues(alpha: 0.12) : Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        'Stok ${item.stockQty}',
        style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

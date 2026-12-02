import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Masa ve sipariş durum renkleri. Temaya eklenir:
/// `context.statusColors.waiterCalled`
@immutable
class StatusColors extends ThemeExtension<StatusColors> {
  const StatusColors({
    required this.empty,
    required this.occupied,
    required this.billRequested,
    required this.waiterCalled,
  });

  final Color empty;
  final Color occupied;
  final Color billRequested;
  final Color waiterCalled;

  static const StatusColors light = StatusColors(
    empty: AppColors.statusEmpty,
    occupied: AppColors.statusOccupied,
    billRequested: AppColors.statusBillRequested,
    waiterCalled: AppColors.statusWaiterCalled,
  );

  static const StatusColors dark = StatusColors(
    empty: AppColors.statusEmptyDark,
    occupied: AppColors.statusOccupiedDark,
    billRequested: AppColors.statusBillRequestedDark,
    waiterCalled: AppColors.statusWaiterCalledDark,
  );

  @override
  StatusColors copyWith({
    Color? empty,
    Color? occupied,
    Color? billRequested,
    Color? waiterCalled,
  }) {
    return StatusColors(
      empty: empty ?? this.empty,
      occupied: occupied ?? this.occupied,
      billRequested: billRequested ?? this.billRequested,
      waiterCalled: waiterCalled ?? this.waiterCalled,
    );
  }

  @override
  StatusColors lerp(StatusColors? other, double t) {
    if (other == null) return this;
    return StatusColors(
      empty: Color.lerp(empty, other.empty, t)!,
      occupied: Color.lerp(occupied, other.occupied, t)!,
      billRequested: Color.lerp(billRequested, other.billRequested, t)!,
      waiterCalled: Color.lerp(waiterCalled, other.waiterCalled, t)!,
    );
  }
}

extension StatusColorsContext on BuildContext {
  StatusColors get statusColors =>
      Theme.of(this).extension<StatusColors>() ?? StatusColors.light;
}

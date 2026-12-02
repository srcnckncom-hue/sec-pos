import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Ekranların üst çubuğu: kare menü/geri düğmesi, turuncu rozet, isteğe bağlı
/// arama ve sağda işlem düğmesi (örnek ekranlardaki düzen).
class BrandTopBar extends StatelessWidget {
  const BrandTopBar({
    super.key,
    required this.badge,
    this.onMenu,
    this.onBack,
    this.search,
    this.searchHint = 'Ara',
    this.onSearchChanged,
    this.trailing,
    this.title,
  });

  final String badge;
  final VoidCallback? onMenu;
  final VoidCallback? onBack;
  final TextEditingController? search;
  final String searchHint;
  final VoidCallback? onSearchChanged;
  final Widget? trailing;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          if (onMenu != null) SquareIconButton(icon: Icons.menu_rounded, onPressed: onMenu!),
          if (onBack != null) SquareIconButton(icon: Icons.arrow_back_rounded, onPressed: onBack!),
          const SizedBox(width: AppSpacing.sm),
          BrandBadge(text: badge),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: search != null
                ? SearchPill(controller: search!, hint: searchHint, onChanged: onSearchChanged)
                : Text(
                    title ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
          ),
          if (trailing != null) ...[const SizedBox(width: AppSpacing.sm), trailing!],
        ],
      ),
    );
  }
}

class SquareIconButton extends StatelessWidget {
  const SquareIconButton({super.key, required this.icon, required this.onPressed, this.color});

  final IconData icon;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      height: 48,
      child: Material(
        color: AppColors.chip,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: const BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Icon(icon, color: color ?? AppColors.ink),
        ),
      ),
    );
  }
}

class BrandBadge extends StatelessWidget {
  const BrandBadge({super.key, required this.text, this.size = 48});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: AppColors.orangeGradient,
        borderRadius: BorderRadius.circular(AppRadius.md),
        boxShadow: AppColors.orangeGlow,
      ),
      child: FittedBox(
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Text(
            text,
            style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }
}

class SearchPill extends StatelessWidget {
  const SearchPill({super.key, required this.controller, required this.hint, this.onChanged});

  final TextEditingController controller;
  final String hint;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: const BorderSide(color: AppColors.border),
    );
    return SizedBox(
      height: 48,
      child: TextField(
        controller: controller,
        onChanged: (_) => onChanged?.call(),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search, color: AppColors.muted),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    controller.clear();
                    onChanged?.call();
                  },
                ),
          filled: true,
          fillColor: AppColors.chip,
          contentPadding: EdgeInsets.zero,
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(borderSide: const BorderSide(color: AppColors.primary)),
        ),
      ),
    );
  }
}

/// Hap şeklinde yatay sekmeler (seçili olan turuncu).
class PillTabs extends StatelessWidget {
  const PillTabs({super.key, required this.labels, required this.selected, required this.onSelect});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 68,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm + 2),
        itemCount: labels.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          final isSelected = index == selected;
          return GestureDetector(
            onTap: () => onSelect(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected ? null : AppColors.chip,
                gradient: isSelected ? AppColors.orangeGradient : null,
                borderRadius: BorderRadius.circular(AppRadius.md),
                boxShadow: isSelected ? AppColors.orangeGlow : null,
              ),
              child: Text(
                labels[index].toUpperCase(),
                style: TextStyle(
                  color: isSelected ? Colors.white : const Color(0xFF374151),
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Turuncu yuvarlak köşeli ikon kutusu (bölüm başlıklarında).
class IconBox extends StatelessWidget {
  const IconBox({super.key, required this.icon, this.color, this.size = 44});

  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        gradient: color == null ? AppColors.orangeGradient : null,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Icon(icon, color: Colors.white, size: size * 0.55),
    );
  }
}

/// Beyaz, yuvarlak köşeli bölüm kartı: ikon + başlık + içerik.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
    this.trailing,
    this.iconColor,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBox(icon: icon, color: iconColor),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const Divider(height: AppSpacing.xl),
          child,
        ],
      ),
    );
  }
}

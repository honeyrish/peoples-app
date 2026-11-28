import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Shared building blocks for the app's look: gradient hero headers, soft
/// panels, tinted icon badges, stat tiles and friendly empty states.

/// System bars for screens with a gradient header: a transparent status bar
/// with white icons, and navigation-bar icons that suit the screen bottom
/// ([gradientBottom]: the gradient reaches the bottom too, as in the tour).
/// Plain `SystemUiOverlayStyle.light` tints the bars on Android 9 and older.
SystemUiOverlayStyle heroBars(BuildContext context, {bool gradientBottom = false}) {
  final darkBottom = gradientBottom || Theme.of(context).brightness == Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: const Color(0x00000000),
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: const Color(0x00000000),
    systemNavigationBarIconBrightness: darkBottom ? Brightness.light : Brightness.dark,
  );
}

/// The accent gradient used for hero headers and highlights.
LinearGradient brandGradient(ColorScheme scheme) {
  final hsl = HSLColor.fromColor(scheme.primary);
  final shifted = hsl
      .withHue((hsl.hue + 28) % 360)
      .withLightness((hsl.lightness + 0.06).clamp(0.0, 1.0))
      .toColor();
  return LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [scheme.primary, shifted],
  );
}

/// A rounded, softly elevated surface. Tappable when [onTap] is set.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final Color? color;
  final Gradient? gradient;
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    this.onTap,
    this.color,
    this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(22);
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: gradient == null ? (color ?? scheme.surfaceContainerLowest) : null,
          gradient: gradient,
          borderRadius: radius,
          border: gradient == null
              ? Border.all(color: scheme.outlineVariant.withValues(alpha: dark ? 0.3 : 0.45))
              : null,
          boxShadow: dark
              ? null
              : [
                  BoxShadow(
                    color: const Color(0xFF1B2430).withValues(alpha: 0.05),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// A section: heading row (with optional action) above its content.
class SectionTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const SectionTitle(this.title, {super.key, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 12, 6),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.titleMedium),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(subtitle!, style: theme.textTheme.bodySmall),
              ),
          ]),
        ),
        ?trailing,
      ]),
    );
  }
}

/// A rounded-square icon on a tinted background.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final double size;
  const IconBadge(this.icon, {super.key, this.color, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(icon, color: c, size: size * 0.52),
    );
  }
}

/// A friendly placeholder for empty lists.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(gradient: brandGradient(theme.colorScheme), shape: BoxShape.circle),
          child: Icon(icon, color: Colors.white, size: 34),
        ),
        const SizedBox(height: 16),
        Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
        const SizedBox(height: 6),
        Text(message, style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
        if (action != null) ...[const SizedBox(height: 16), action!],
      ]),
    );
  }
}

/// A compact number-with-label tile, for hero headers and summaries.
class StatTile extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  final bool onGradient;
  final VoidCallback? onTap;
  const StatTile({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
    this.onGradient = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = onGradient ? Colors.white : theme.colorScheme.onSurface;
    final bg = onGradient
        ? Colors.white.withValues(alpha: 0.16)
        : theme.colorScheme.surfaceContainerLowest;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: fg.withValues(alpha: 0.85), size: 18),
            const SizedBox(height: 6),
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(color: fg, height: 1.1)),
            const SizedBox(height: 2),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(color: fg.withValues(alpha: 0.8))),
          ]),
        ),
      ),
    );
  }
}

/// Small rounded label, e.g. "Due today".
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  const Pill(this.text, {super.key, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color, fontSize: 11.5)),
      );
}

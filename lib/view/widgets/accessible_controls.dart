import 'package:material_ui/material_ui.dart';

/// Shared accessible icon button wrapping [IconButton] from `material_ui`.
///
/// Enforces a non-empty [label] at debug time so icon-only controls always
/// expose a programmatically determined accessible name (WCAG 2.2 SC 4.1.2 /
/// SC 1.1.1). When [semanticLabel] differs from [label], the visual [Tooltip]
/// is excluded from semantics (`excludeFromSemantics: true`) and an explicit
/// [Semantics] wrapper exposes only [semanticLabel] to prevent double
/// announcements on TalkBack, Narrator, and NVDA.
class LabeledIconButton extends StatelessWidget {
  LabeledIconButton({
    super.key,
    required this.icon,
    required this.label,
    this.semanticLabel,
    required this.onPressed,
  }) : assert(label.trim().isNotEmpty, 'label must not be empty.'),
       assert(
         semanticLabel == null || semanticLabel.trim().isNotEmpty,
         'semanticLabel must not be empty when provided.',
       );

  final Widget icon;

  /// Concise visual tooltip label (also used as the accessible name when
  /// [semanticLabel] is omitted or identical).
  final String label;

  /// Optional context-specific accessible name for assistive technologies
  /// (for example, `'刪除 頻道名稱'` while keeping [label] as `'刪除'`).
  final String? semanticLabel;

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final trimmedLabel = label.trim();
    final trimmedSemantic = semanticLabel?.trim();
    final hasDistinctSemanticLabel =
        trimmedSemantic != null && trimmedSemantic != trimmedLabel;

    if (!hasDistinctSemanticLabel) {
      return IconButton(
        icon: icon,
        tooltip: trimmedLabel,
        onPressed: onPressed,
      );
    }

    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        label: trimmedSemantic,
        child: Tooltip(
          message: trimmedLabel,
          excludeFromSemantics: true,
          child: IconButton(
            icon: icon,
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}

/// Shared accessible action tile wrapping [ListTile] from `material_ui`.
///
/// When interactive ([enabled] is true and [onTap] is non-null) and
/// [actionLabel] is provided, exposes [actionLabel] and button semantics
/// alongside the tile's text content. Decorative leading or trailing icons are
/// excluded from the semantics tree so screen readers do not announce unnamed
/// graphics.
class SemanticActionTile extends StatelessWidget {
  SemanticActionTile({
    super.key,
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.actionLabel,
    this.excludeLeadingSemantics,
    this.excludeTrailingSemantics,
  }) : assert(
         actionLabel == null || actionLabel.trim().isNotEmpty,
         'actionLabel must not be empty when provided.',
       );

  final Widget? leading;
  final Widget? title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  /// Accessible action label announced when this tile is enabled and tappable.
  final String? actionLabel;

  /// Whether to exclude [leading] from the semantics tree.
  /// Defaults to `true` when [leading] is an [Icon].
  final bool? excludeLeadingSemantics;

  /// Whether to exclude [trailing] from the semantics tree.
  /// Defaults to `true` when [trailing] is an [Icon].
  final bool? excludeTrailingSemantics;

  @override
  Widget build(BuildContext context) {
    final shouldExcludeLeading = excludeLeadingSemantics ?? (leading is Icon);
    final shouldExcludeTrailing =
        excludeTrailingSemantics ?? (trailing is Icon);

    final effectiveLeading = leading == null
        ? null
        : (shouldExcludeLeading ? ExcludeSemantics(child: leading) : leading);
    final effectiveTrailing = trailing == null
        ? null
        : (shouldExcludeTrailing
              ? ExcludeSemantics(child: trailing)
              : trailing);

    final tile = ListTile(
      leading: effectiveLeading,
      title: title,
      subtitle: subtitle,
      trailing: effectiveTrailing,
      enabled: enabled,
      onTap: enabled ? onTap : null,
    );

    final isInteractive = enabled && onTap != null;
    final trimmedActionLabel = actionLabel?.trim();
    if (!isInteractive || trimmedActionLabel == null) {
      return tile;
    }

    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: true,
        label: trimmedActionLabel,
        child: tile,
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/widgets/glass_controls.dart';

/// The one header every screen uses: an optional Back (or Close) button,
/// the screen's name, and its actions on the right.
///
/// Tab screens pass [large] and no [onBack]; screens you arrive at from
/// somewhere else pass [onBack], so "how do I get out of here?" always has
/// the same answer in the same corner.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({
    required this.title,
    this.subtitle,
    this.onBack,
    this.close = false,
    this.large = false,
    this.actions = const [],
    super.key,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;

  /// Show an "X" instead of a chevron: this screen is a task you leave,
  /// not a page you came from.
  final bool close;
  final bool large;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    final c = context.stage;
    return Row(
      children: [
        if (onBack case final back?) ...[
          GlassIconButton(
            icon: close ? Icons.close_rounded : Icons.arrow_back_ios_new_rounded,
            semantics: close ? 'Close' : 'Back',
            onTap: back,
          ),
          const SizedBox(width: Space.md),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: large
                    ? FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(title, style: t.display),
                      )
                    : Text(title, style: t.heading, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              if (subtitle case final s?)
                Text(
                  s,
                  style: t.caption.copyWith(color: c.textTertiary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        for (final a in actions) ...[const SizedBox(width: Space.sm), a],
      ],
    );
  }
}

/// A labelled row that takes you somewhere: icon, name, one line saying
/// what's there. Rows sit straight on the page with a hairline between them;
/// glass is kept for the one thing to do and for controls that float.
class NavRow extends StatelessWidget {
  const NavRow({
    required this.title,
    required this.detail,
    required this.onTap,
    this.icon,
    this.leading,
    this.trailing,
    this.semantics,
    this.last = false,
    super.key,
  });

  final IconData? icon;

  /// Instead of [icon].
  final Widget? leading;
  final String title;
  final String? detail;

  /// A short fact on the right, in place of the chevron.
  final String? trailing;
  final String? semantics;
  final VoidCallback onTap;

  /// No line under the last row.
  final bool last;

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    final c = context.stage;
    return Semantics(
      container: true,
      button: true,
      label: semantics ?? '$title. $detail',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(vertical: Space.md),
          decoration: last
              ? null
              : BoxDecoration(
                  border: Border(bottom: BorderSide(color: c.glassBorder)),
                ),
          child: Row(
            children: [
              if (leading ?? (icon == null ? null : Icon(icon, size: 24, color: c.textSecondary))
                  case final lead?) ...[
                SizedBox(
                  width: 44,
                  child: Align(alignment: Alignment.centerLeft, child: lead),
                ),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.heading, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (detail case final d?)
                      Text(d, style: t.caption, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              if (trailing case final text?)
                Text(text, style: t.caption)
              else
                Icon(Icons.chevron_right_rounded, color: c.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Nothing here yet: says so, and offers the next step.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.message,
    required this.action,
    required this.onAction,
    super.key,
  });

  final String message;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Space.lg),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, style: context.stageText.bodySecondary, textAlign: TextAlign.center),
        const SizedBox(height: Space.md),
        GlassPill(label: action, semantics: action, onTap: onAction),
      ],
    ),
  );
}

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/haptics.dart';

/// Whether rows leave out their icon to give the title its room: at large
/// text sizes (over 150%) a long word such as "diagnostics" could otherwise
/// only break mid-word on a narrow phone. The icons only decorate.
bool _textFirst(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 15;

/// Rows of one list on a single flat surface, separated by hairlines.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // The hairlines start where the titles do.
    final indent = _textFirst(context) ? Space.screen : 60.0;
    return MghCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: indent),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// One plain statement about the person's data: a small muted icon, a short
/// title and a sentence or two. Read by a screen reader as one item.
class FactRow extends StatelessWidget {
  const FactRow({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 20, color: BrandColors.muted),
          ),
          const SizedBox(width: Space.l),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.titleMedium),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: t.bodyMedium?.copyWith(
                    color: BrandColors.muted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One row of a [SettingsGroup]: small muted icon, title, optional detail.
/// At large text sizes the icon is left out, so the title has room.
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.color,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// Replaces the chevron (for example, an "opens elsewhere" arrow).
  final Widget? trailing;

  /// Overrides the icon and title colour (used for the one destructive row).
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.screen),
      minLeadingWidth: 24,
      horizontalTitleGap: Space.l,
      minVerticalPadding: Space.m,
      leading: _textFirst(context)
          ? null
          : Icon(icon, size: 22, color: color ?? BrandColors.muted),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: color,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: const TextStyle(color: BrandColors.muted, fontSize: 13),
            ),
      trailing:
          trailing ??
          (onTap == null
              ? null
              : const Icon(
                  Icons.chevron_right_rounded,
                  color: BrandColors.faint,
                )),
      onTap: onTap == null
          ? null
          : () {
              Haptics.tap();
              onTap!();
            },
    );
  }
}

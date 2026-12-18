import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';

/// One-row page header for pushed screens that would otherwise stack an
/// [AppBar] above their own controls: a `<` back button, then [child]
/// (e.g. a summary), then [trailing] (e.g. filter chips). Use it in place
/// of `Scaffold.appBar` to save vertical space.
class CompactPageHeader extends StatelessWidget {
  final Widget? child;
  final Widget? trailing;
  final VoidCallback? onBack;

  const CompactPageHeader({super.key, this.child, this.trailing, this.onBack});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppUiSizes.xs,
          AppUiSizes.xs,
          AppUiSizes.lg,
          AppUiSizes.xs,
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.chevron_left),
              onPressed: onBack ?? () => Navigator.of(context).maybePop(),
            ),
            Expanded(child: child ?? const SizedBox.shrink()),
            if (trailing != null) ...[
              const SizedBox(width: AppUiSizes.sm),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

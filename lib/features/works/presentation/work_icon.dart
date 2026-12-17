import 'package:flutter/material.dart';

import 'work_icon_catalog.g.dart';

class WorkIcon extends StatelessWidget {
  const WorkIcon({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final label = name.trim();
    final normalized = label.toLowerCase();
    final assetKey = workIconAssetKeys[normalized];
    final scheme = Theme.of(context).colorScheme;
    final colors = [
      (scheme.primaryContainer, scheme.onPrimaryContainer),
      (scheme.secondaryContainer, scheme.onSecondaryContainer),
      (scheme.tertiaryContainer, scheme.onTertiaryContainer),
    ];
    final colorIndex = normalized.codeUnits.fold(
      0,
      (hash, unit) => (hash * 31 + unit) % colors.length,
    );
    final (background, foreground) = colors[colorIndex];
    final fallback = ColoredBox(
      color: background,
      child: Center(
        child: Text(
          label.isEmpty ? '？' : label.characters.first.toUpperCase(),
          maxLines: 1,
          style: TextStyle(color: foreground, fontSize: 15),
        ),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 32,
        child: assetKey == null
            ? fallback
            : Image.asset(
                'assets/work_icons/$assetKey.png',
                filterQuality: FilterQuality.none,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

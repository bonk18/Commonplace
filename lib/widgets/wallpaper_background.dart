import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Pick once per process launch, not once per page or on app resume.
class WallpaperBackground extends StatelessWidget {
  const WallpaperBackground({super.key, required this.child});

  final Widget child;

  static const assets = <String>[
    'assets/wallpapers/1.webp',
    'assets/wallpapers/2.webp',
    'assets/wallpapers/3.webp',
    'assets/wallpapers/4.webp',
    'assets/wallpapers/5.webp',
    'assets/wallpapers/6.webp',
    'assets/wallpapers/7.webp',
    'assets/wallpapers/8.webp',
    'assets/wallpapers/9.webp',
    'assets/wallpapers/10.webp',
  ];

  static final selectedAsset = assets[Random().nextInt(assets.length)];

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: Image.asset(selectedAsset, fit: BoxFit.cover)),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors:
                  selectedAsset == 'assets/wallpapers/2.webp' ||
                      selectedAsset == 'assets/wallpapers/8.webp'
                  ? const [
                      Color(0xC91A1E23),
                      Color(0xAA1A1E23),
                      Color(0xB91A1E23),
                    ]
                  : const [
                      Color(0xB91A1E23),
                      Color(0x801A1E23),
                      Color(0xA91A1E23),
                    ],
              stops: const [0, 0.45, 1],
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

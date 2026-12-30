import 'package:flutter/material.dart';

enum LogoTone { ink, gold }

/// The My Garage Hero house-and-wrench mark, drawn from the official logo
/// (assets/brand). The app is an OBD2 scanner first: the logo appears only
/// where the company itself is meant (the maker's line on first run, about,
/// shop, support), never as page decoration.
class MghMark extends StatelessWidget {
  const MghMark({super.key, this.size = 28, this.tone = LogoTone.ink});
  final double size;
  final LogoTone tone;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/brand/mgh_icon_${tone.name}.png',
    width: size,
    height: size,
    fit: BoxFit.contain,
    filterQuality: FilterQuality.high,
    semanticLabel: 'My Garage Hero',
  );
}

/// The "MY GARAGE HERO" lettering from the official logo.
class MghWordmark extends StatelessWidget {
  const MghWordmark({super.key, this.height = 13, this.tone = LogoTone.ink});
  final double height;
  final LogoTone tone;

  static const _aspect = 1200 / 141;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/brand/mgh_wordmark_${tone.name}.png',
    width: height * _aspect,
    height: height,
    fit: BoxFit.contain,
    filterQuality: FilterQuality.high,
    semanticLabel: 'My Garage Hero',
  );
}

import 'package:flutter/material.dart';

import 'luxe_tivoo_logo.dart';

/// The Tivoo logo on the start, login, sign-up and password screens: the logo picture, sized
/// from the old text logo's font size so those screens keep their layout.
class TivooLogo extends StatelessWidget {
  final double fontSize;

  /// Kept for older callers; the logo picture is the same in every case.
  final bool isUppercase;
  final bool showPlayIcons;

  const TivooLogo({super.key, this.fontSize = 44, this.isUppercase = false, this.showPlayIcons = true});

  @override
  Widget build(BuildContext context) => TivooLogoImage(height: fontSize * 2.6);
}

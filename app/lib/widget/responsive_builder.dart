import 'package:flutter/material.dart';

class SizingInformation {
  final double width;
  final double height;
  final double shortestSide;
  final bool isMobile;
  final bool isTabletOrDesktop;
  final bool isDesktop;
  final bool isLandscape;
  final bool isTablet;
  final bool isTabletLandscape;

  const SizingInformation(
    this.width, {
    this.height = 800,
    this.shortestSide = 0,
  }) : isMobile = width < 700,
       isTabletOrDesktop = width >= 700,
       isDesktop = width >= 800,
       isLandscape = width > height,
       isTablet = (shortestSide > 0 ? shortestSide : width) >= 600,
       isTabletLandscape = (shortestSide > 0 ? shortestSide : width) >= 600 && width >= 840;
}

class ResponsiveBuilder extends StatelessWidget {
  final Widget Function(SizingInformation sizingInformation) builder;

  const ResponsiveBuilder({required this.builder});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return builder(SizingInformation(size.width, height: size.height, shortestSide: size.shortestSide));
  }
}

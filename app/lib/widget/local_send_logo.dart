import 'package:flutter/material.dart';
import 'package:localsend_app/config/brand.dart';
import 'package:localsend_app/gen/assets.gen.dart';

class LocalSendLogo extends StatelessWidget {
  final bool withText;

  final double size;
  const LocalSendLogo({required this.withText, this.size = 200});

  @override
  Widget build(BuildContext context) {
    final logo = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).brightness == Brightness.dark ? Colors.white : null,
      ),
      child: Assets.img.logo512.image(
        width: size,
        height: size,
        excludeFromSemantics: withText,
        semanticLabel: withText ? null : appDisplayName,
      ),
    );

    if (!withText) return logo;

    return Column(
      children: [
        logo,
        const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            appDisplayName,
            style: TextStyle(fontSize: 36, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}

import 'package:flutter/widgets.dart';

class GarageLogo extends StatelessWidget {
  const GarageLogo({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/app_icon.png',
    width: size,
    height: size,
    cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
    excludeFromSemantics: true,
  );
}

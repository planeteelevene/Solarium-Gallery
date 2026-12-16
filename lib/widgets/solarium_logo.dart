import 'package:material_ui/material_ui.dart';

class SolariumLogo extends StatelessWidget {
  const SolariumLogo({super.key, this.size = 38});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          'asset/solarium_logo.png',
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
        ),
      ),
    );
  }
}

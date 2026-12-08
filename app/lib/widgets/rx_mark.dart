import 'package:material_ui/material_ui.dart';

/// An icon for prescriptions: the letters "Rx", sized and coloured like the
/// icons around it (it takes their colour and size from the icon theme).
class RxMark extends StatelessWidget {
  const RxMark({super.key, this.selected = false});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final icon = IconTheme.of(context);
    final size = icon.size ?? 24;
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: Text(
          'Rx',
          textScaler: TextScaler.noScaling, // An icon, so it keeps its size like the others.
          style: TextStyle(
            color: icon.color,
            fontSize: size * 0.8,
            height: 1,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            letterSpacing: -0.5,
          ),
        ),
      ),
    );
  }
}

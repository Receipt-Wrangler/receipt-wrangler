import 'package:material_ui/material_ui.dart';

class ListItemTrailingStatus extends StatefulWidget {
  const ListItemTrailingStatus({
    super.key,
    required this.color,
    required this.text,
    this.height = 50,
    this.labelColor,
    this.backgroundColor,
  });

  /// The status tint the pill fades into. May be translucent (the dark
  /// theme's tints are), in which case it is composited over
  /// [backgroundColor] so the fade ends on the colour the row actually shows.
  final Color color;

  final String text;

  final double height;

  /// The label's colour. Null keeps the inherited text colour, which is what
  /// the light theme's pale tints are built for.
  final Color? labelColor;

  /// The surface the row sits on, which the pill fades *from*. Defaults to the
  /// scaffold's canvas; a row on a card passes the card's colour.
  final Color? backgroundColor;

  @override
  _ListItemTrailingStatusState createState() {
    return _ListItemTrailingStatusState();
  }
}

class _ListItemTrailingStatusState extends State<ListItemTrailingStatus> {
  @override
  Widget build(BuildContext context) {
    final backgroundColor =
        widget.backgroundColor ?? Theme.of(context).scaffoldBackgroundColor;
    final labelColor = widget.labelColor;

    return Container(
      width: 100,
      height: widget.height,
      decoration: BoxDecoration(
          gradient: LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        // alphaBlend returns an opaque tint unchanged, so light is untouched.
        colors: [
          backgroundColor,
          Color.alphaBlend(widget.color, backgroundColor),
        ],
      )),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        labelColor == null
            ? Text(widget.text)
            : Text(widget.text, style: TextStyle(color: labelColor)),
      ]),
    );
  }
}

import 'package:flutter/material.dart';

import 'design_tokens.dart';

/// 6 px progress track. The filled part is the brand gradient, left to right.
class IdProgressBar extends StatelessWidget {
  const IdProgressBar({super.key, this.value, this.minHeight = 6});

  /// Null draws an indeterminate bar (waiting).
  final double? value;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final track = IdGlass.border(Theme.of(context).brightness);
    final v = value;
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: minHeight,
        width: double.infinity,
        child: v == null
            ? LinearProgressIndicator(
                minHeight: minHeight,
                backgroundColor: track,
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: track),
                  if (v > 0)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: v.clamp(0.001, 1.0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: IdColors.gradientFor(
                              dark ? Brightness.dark : Brightness.light,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

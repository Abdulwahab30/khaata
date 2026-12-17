import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// A floating capsule of glass: what is behind it is blurred and made richer,
/// a light rim catches the top edge, and the selected capsule slides.
/// ponytail: no edge refraction; that needs a fragment shader that web cannot run.
class LiquidNavBar extends StatelessWidget {
  const LiquidNavBar({super.key, required this.index, required this.onTap, required this.items});
  final int index;
  final ValueChanged<int> onTap;
  final List<(IconData, IconData, String)> items;

  /// Boosts colour saturation of the backdrop, which is what separates glass from fog.
  static const _vivid = ColorFilter.matrix([
    1.63, -0.57, -0.06, 0, 0, //
    -0.17, 1.23, -0.06, 0, 0,
    -0.17, -0.57, 1.74, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final t = context.t;
    const shape = BorderRadius.all(Radius.circular(34));
    final still = MediaQuery.disableAnimationsOf(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: shape, boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: dark ? .45 : .12), blurRadius: 24, offset: const Offset(0, 8)),
              ]),
              child: ClipRRect(
                borderRadius: shape,
                child: BackdropFilter(
                  filter: ImageFilter.compose(outer: _vivid, inner: ImageFilter.blur(sigmaX: 22, sigmaY: 22)),
                  child: CustomPaint(
                    foregroundPainter: _Rim(dark),
                    child: Container(
                      height: 68,
                      padding: const EdgeInsets.all(5),
                      color: (dark ? const Color(0xFF2A302B) : Colors.white).withValues(alpha: dark ? .52 : .50),
                      child: Stack(children: [
                        AnimatedAlign(
                          duration: still ? Duration.zero : const Duration(milliseconds: 320),
                          curve: Curves.easeOutBack,
                          alignment: Alignment(-1 + 2 * index / (items.length - 1), 0),
                          child: FractionallySizedBox(
                            widthFactor: 1 / items.length,
                            heightFactor: 1,
                            child: CustomPaint(
                              foregroundPainter: _Rim(dark),
                              child: DecoratedBox(
                                decoration: BoxDecoration(borderRadius: shape, color: t.accent.withValues(alpha: dark ? .20 : .12)),
                              ),
                            ),
                          ),
                        ),
                        Row(children: [
                          for (var i = 0; i < items.length; i++)
                            Expanded(
                              child: Semantics(
                                button: true,
                                selected: i == index,
                                child: InkWell(
                                  borderRadius: shape,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    onTap(i);
                                  },
                                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                    Icon(i == index ? items[i].$2 : items[i].$1, size: 23, color: i == index ? t.accent : t.inkSoft),
                                    Text(items[i].$3,
                                        maxLines: 1,
                                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                                        style: context.text.bodySmall!.copyWith(
                                            fontSize: 11.5, color: i == index ? t.accent : t.inkSoft, fontWeight: i == index ? FontWeight.w700 : FontWeight.w500)),
                                  ]),
                                ),
                              ),
                            ),
                        ]),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The specular edge: bright top-left, fading, with a faint return at the bottom.
class _Rim extends CustomPainter {
  const _Rim(this.dark);
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(.6);
    Color white(double a) => Colors.white.withValues(alpha: dark ? a * .35 : a);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [white(.95), white(.15), white(.05), white(.6)],
          stops: const [0, .35, .65, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_Rim old) => old.dark != dark;
}

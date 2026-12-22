import 'package:flutter/material.dart';

/// Orquestra o morph de "divisão de vidro" entre a lista de notas e o painel de prévia.
/// Mantém os GlassContainers sem ClipRect/Transform externos para preservar as quinas
/// em squircle e o alinhamento exato do shader de refração Liquid Glass.
class HomeGlassMorphLayout extends StatelessWidget {
  final Animation<double> progress;
  final Widget listChild;
  final Widget? previewChild;
  final double gap;
  final double collapsedMaxWidth;

  const HomeGlassMorphLayout({
    super.key,
    required this.progress,
    required this.listChild,
    required this.previewChild,
    this.gap = 18.0,
    this.collapsedMaxWidth = 1120.0,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        final isNarrow = totalWidth < 760;

        return AnimatedBuilder(
          animation: progress,
          builder: (context, _) {
            final t = Curves.easeOutCubic.transform(progress.value.clamp(0.0, 1.0));
            final fadeT = t;

            if (isNarrow) {
              return Stack(
                children: [
                  Opacity(
                    opacity: 1.0 - (0.35 * t),
                    child: listChild,
                  ),
                  if (previewChild != null && progress.value > 0.0)
                    Positioned.fill(
                      child: Opacity(
                        opacity: fadeT,
                        child: previewChild,
                      ),
                    ),
                ],
              );
            }

            final soloWidth = totalWidth.clamp(0.0, collapsedMaxWidth);
            final splitListWidth = ((totalWidth - gap) * 0.38).clamp(320.0, 520.0);
            final listWidth = soloWidth + (splitListWidth - soloWidth) * t;
            final targetPreviewWidth = (totalWidth - splitListWidth - gap).clamp(320.0, totalWidth);
            final currentPreviewWidth = targetPreviewWidth * t;
            final currentGap = gap * t;

            return Align(
              alignment: Alignment.topCenter,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: listWidth,
                    child: listChild,
                  ),
                  if (previewChild != null && progress.value > 0.0) ...[
                    SizedBox(width: currentGap),
                    SizedBox(
                      width: currentPreviewWidth,
                      child: Opacity(
                        opacity: fadeT,
                        child: previewChild,
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

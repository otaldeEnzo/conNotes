import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_theme_controller.dart';

/// Container reutilizável que aplica a física de morph do `GlassMorphController`
/// (trajetória `teardrop` / `bloom`, escala elástica e materialização rápida)
/// para sub-barras que surgem das barras e barras contextuais que surgem dos cards.
class MoscaroMorphContainer extends StatefulWidget {
  final bool isVisible;
  final Offset originOffset;
  final Alignment scaleAlignment;
  final MorphStyle style;
  final Widget Function(BuildContext context, double visibility) builder;

  const MoscaroMorphContainer({
    super.key,
    required this.isVisible,
    required this.builder,
    this.originOffset = const Offset(0, 14),
    this.scaleAlignment = Alignment.bottomCenter,
    this.style = MorphStyle.teardrop,
  });

  @override
  State<MoscaroMorphContainer> createState() => _MoscaroMorphContainerState();
}

class _MoscaroMorphContainerState extends State<MoscaroMorphContainer>
    with SingleTickerProviderStateMixin {
  late final GlassMorphController _morphController;

  @override
  void initState() {
    super.initState();
    final economy = MoscaroThemeController.instance.currentTheme.liquidGlassEconomy;
    _morphController = GlassMorphController(
      vsync: this,
      speed: economy ? MorphSpeed.instant : MorphSpeed.normal,
      style: widget.style,
    );
    if (widget.isVisible) {
      _morphController.open();
    }
  }

  @override
  void didUpdateWidget(covariant MoscaroMorphContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final economy = MoscaroThemeController.instance.currentTheme.liquidGlassEconomy;
    _morphController.setSpeed(economy ? MorphSpeed.instant : MorphSpeed.normal);
    if (widget.isVisible && !oldWidget.isVisible) {
      _morphController.open();
    } else if (!widget.isVisible && oldWidget.isVisible) {
      _morphController.close();
    }
  }

  @override
  void dispose() {
    _morphController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = ListenableBuilder(
      listenable: _morphController,
      builder: (context, _) {
        final double v = _morphController.value.clamp(0.0, 1.0);
        if (v <= 0.005 && !widget.isVisible) {
          return const SizedBox.shrink();
        }
        if (v >= 0.999) {
          return widget.builder(context, 1.0);
        }
        final double inv = 1.0 - v;
        final Offset offset = (widget.originOffset * 2.0) * inv;
        final double scale = 0.55 + 0.45 * v;

        return Transform.translate(
          offset: offset,
          child: Transform.scale(
            scale: scale,
            alignment: widget.scaleAlignment,
            child: widget.builder(context, v),
          ),
        );
      },
    );

    if (!widget.isVisible) {
      return IgnorePointer(ignoring: true, child: content);
    }
    return content;
  }
}

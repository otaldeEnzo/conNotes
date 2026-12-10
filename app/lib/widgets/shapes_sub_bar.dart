import 'package:flutter/material.dart';
import '../theme/moscaro_theme_controller.dart';
import 'moscaro_liquid_pill_selector.dart';
import 'smart_shapes.dart';
import 'sub_bar_glass_shell.dart';
import 'toolbar_recessed_group.dart';

/// Sub-Barra Flutuante de Formas Geométricas (Design Moscaro v2).
/// Contém seletor de categorias principais e suas respectivas sub-formas.
class ShapesSubBar extends StatefulWidget {
  final bool isVisible;
  final ShapeType activeShape;
  final ValueChanged<ShapeType> onSelectShape;
  final Axis direction;

  const ShapesSubBar({
    super.key,
    required this.isVisible,
    required this.activeShape,
    required this.onSelectShape,
    this.direction = Axis.horizontal,
  });

  @override
  State<ShapesSubBar> createState() => _ShapesSubBarState();
}

class _ShapesSubBarState extends State<ShapesSubBar> {
  ShapeCategory _activeCategory = ShapeCategory.lines;

  @override
  void initState() {
    super.initState();
    _activeCategory = _categoryForShape(widget.activeShape);
  }

  @override
  void didUpdateWidget(ShapesSubBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeShape != widget.activeShape) {
      _activeCategory = _categoryForShape(widget.activeShape);
    }
  }

  ShapeCategory _categoryForShape(ShapeType type) {
    switch (type) {
      case ShapeType.line:
      case ShapeType.arrow:
      case ShapeType.doubleArrow:
        return ShapeCategory.lines;
      case ShapeType.circle:
      case ShapeType.ellipse:
        return ShapeCategory.circles;
      case ShapeType.triangle:
      case ShapeType.triangleRight:
        return ShapeCategory.triangles;
      case ShapeType.rectangle:
      case ShapeType.diamond:
      case ShapeType.hexagon:
        return ShapeCategory.polygons;
    }
  }

  ShapeType _defaultShapeForCategory(ShapeCategory category) {
    switch (category) {
      case ShapeCategory.lines:
        return ShapeType.line;
      case ShapeCategory.circles:
        return ShapeType.circle;
      case ShapeCategory.triangles:
        return ShapeType.triangle;
      case ShapeCategory.polygons:
        return ShapeType.rectangle;
    }
  }

  List<MoscaroLiquidPillItem<ShapeType>> _subShapeItems(ShapeCategory category) {
    switch (category) {
      case ShapeCategory.lines:
        return const [
          MoscaroLiquidPillItem(value: ShapeType.line, label: 'Reta', iconName: 'shape_line', tooltip: 'Reta'),
          MoscaroLiquidPillItem(value: ShapeType.arrow, label: 'Vetor', iconName: 'shape_arrow', tooltip: 'Vetor'),
          MoscaroLiquidPillItem(value: ShapeType.doubleArrow, label: 'Duplo', iconName: 'shape_double_arrow', tooltip: 'Vetor Duplo'),
        ];
      case ShapeCategory.circles:
        return const [
          MoscaroLiquidPillItem(value: ShapeType.circle, label: 'Círculo', iconName: 'shape_circle', tooltip: 'Círculo'),
          MoscaroLiquidPillItem(value: ShapeType.ellipse, label: 'Elipse', iconName: 'shape_ellipse', tooltip: 'Elipse'),
        ];
      case ShapeCategory.triangles:
        return const [
          MoscaroLiquidPillItem(value: ShapeType.triangle, label: 'Equilátero', iconName: 'shape_triangle', tooltip: 'Triângulo Equilátero'),
          MoscaroLiquidPillItem(value: ShapeType.triangleRight, label: '90°', iconName: 'shape_triangle_right', tooltip: 'Triângulo Retângulo (90°)'),
        ];
      case ShapeCategory.polygons:
        return const [
          MoscaroLiquidPillItem(value: ShapeType.rectangle, label: 'Retângulo', iconName: 'shape_rect', tooltip: 'Retângulo'),
          MoscaroLiquidPillItem(value: ShapeType.diamond, label: 'Losango', iconName: 'shape_diamond', tooltip: 'Losango'),
          MoscaroLiquidPillItem(value: ShapeType.hexagon, label: 'Hexágono', iconName: 'shape_hexagon', tooltip: 'Hexágono'),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final isHorizontal = widget.direction == Axis.horizontal;
    final theme = MoscaroThemeController.instance.currentTheme;

    final categoriesWidget = MoscaroLiquidPillSelector<ShapeCategory>(
      direction: widget.direction,
      selectedValue: _activeCategory,
      onSelected: (category) {
        setState(() {
          _activeCategory = category;
        });
        widget.onSelectShape(_defaultShapeForCategory(category));
      },
      accentColor: theme.accentPrimary,
      itemExtent: isHorizontal ? 76.0 : 32.0,
      crossAxisExtent: 28.0,
      iconSize: 13.5,
      fontSize: 11.0,
      items: const [
        MoscaroLiquidPillItem(value: ShapeCategory.lines, label: 'Linhas', iconName: 'shape_line', tooltip: 'Linhas'),
        MoscaroLiquidPillItem(value: ShapeCategory.circles, label: 'Círculos', iconName: 'shape_circle', tooltip: 'Círculos'),
        MoscaroLiquidPillItem(value: ShapeCategory.triangles, label: 'Triâng.', iconName: 'shape_triangle', tooltip: 'Triângulos'),
        MoscaroLiquidPillItem(value: ShapeCategory.polygons, label: 'Políg.', iconName: 'shape_rect', tooltip: 'Polígonos'),
      ],
    );

    final subShapesWidget = AnimatedSize(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 120),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: child,
        ),
        child: MoscaroLiquidPillSelector<ShapeType>(
          key: ValueKey(_activeCategory),
          direction: widget.direction,
          selectedValue: widget.activeShape,
          onSelected: widget.onSelectShape,
          accentColor: theme.accentSecondary,
          itemExtent: isHorizontal ? 78.0 : 32.0,
          crossAxisExtent: 28.0,
          iconSize: 13.0,
          fontSize: 10.5,
          items: _subShapeItems(_activeCategory),
        ),
      ),
    );

    return AnimatedSize(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
      child: SubBarGlassShell(
        isHorizontal: isHorizontal,
        child: Flex(
          direction: widget.direction,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ToolbarRecessedGroup(
              isHorizontal: isHorizontal,
              child: categoriesWidget,
            ),
            SizedBox(
              width: isHorizontal ? 5 : 0,
              height: isHorizontal ? 0 : 5,
            ),
            ToolbarRecessedGroup(
              isHorizontal: isHorizontal,
              child: subShapesWidget,
            ),
          ],
        ),
      ),
    );
  }
}

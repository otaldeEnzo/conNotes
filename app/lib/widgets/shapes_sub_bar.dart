import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import 'smart_shapes.dart';
import 'svg_icon.dart';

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

  @override
  Widget build(BuildContext context) {
    final isHorizontal = widget.direction == Axis.horizontal;

    final categoriesList = [
      _buildCategoryButton(ShapeCategory.lines, 'Linhas', 'shape_line'),
      SizedBox(width: isHorizontal ? 3 : 0, height: isHorizontal ? 0 : 3),
      _buildCategoryButton(ShapeCategory.circles, 'Círculos', 'shape_circle'),
      SizedBox(width: isHorizontal ? 3 : 0, height: isHorizontal ? 0 : 3),
      _buildCategoryButton(ShapeCategory.triangles, 'Triângulos', 'shape_triangle'),
      SizedBox(width: isHorizontal ? 3 : 0, height: isHorizontal ? 0 : 3),
      _buildCategoryButton(ShapeCategory.polygons, 'Polígonos', 'shape_rect'),
    ];

    final categoriesWidget = isHorizontal
        ? Row(mainAxisSize: MainAxisSize.min, children: categoriesList)
        : Column(mainAxisSize: MainAxisSize.min, children: categoriesList);

    final subShapesWidget = AnimatedSize(
      duration: const Duration(milliseconds: 80),
      curve: Curves.easeOutCubic,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 80),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: child,
        ),
        child: isHorizontal
            ? Row(
                key: ValueKey(_activeCategory),
                mainAxisSize: MainAxisSize.min,
                children: _buildSubShapesForCategory(_activeCategory),
              )
            : Column(
                key: ValueKey(_activeCategory),
                mainAxisSize: MainAxisSize.min,
                children: _buildSubShapesForCategory(_activeCategory),
              ),
      ),
    );

    final divider = Container(
      width: isHorizontal ? 1 : 18,
      height: isHorizontal ? 18 : 1,
      color: Colors.white24,
      margin: isHorizontal
          ? const EdgeInsets.symmetric(horizontal: 6)
          : const EdgeInsets.symmetric(vertical: 6),
    );

    return AnimatedSize(
      duration: const Duration(milliseconds: 80),
      curve: Curves.easeOutCubic,
      child: Container(
        height: isHorizontal ? 32 : null,
        width: isHorizontal ? null : 32,
        padding: isHorizontal
            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
            : const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        child: Flex(
          direction: widget.direction,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            categoriesWidget,
            divider,
            subShapesWidget,
          ],
        ),
      ).moscaroV2(
        borderRadius: MoscaroTokens.radiusPill,
        padding: EdgeInsets.zero,
        useOwnLayer: false,
      ),
    );
  }

  Widget _buildCategoryButton(ShapeCategory category, String label, String assetName) {
    final isSelected = _activeCategory == category;
    final isHorizontal = widget.direction == Axis.horizontal;
    return _ShapeCategoryButton(
      category: category,
      label: label,
      assetName: assetName,
      isSelected: isSelected,
      isHorizontal: isHorizontal,
      onTap: () {
        setState(() {
          _activeCategory = category;
        });
        final defaultShape = _defaultShapeForCategory(category);
        widget.onSelectShape(defaultShape);
      },
    );
  }

  List<Widget> _buildSubShapesForCategory(ShapeCategory category) {
    final List<Widget> items = [];

    switch (category) {
      case ShapeCategory.lines:
        items.add(_buildShapeItem(ShapeType.line, 'Reta', 'shape_line'));
        items.add(_buildShapeItem(ShapeType.arrow, 'Vetor', 'shape_arrow'));
        items.add(_buildShapeItem(ShapeType.doubleArrow, 'Duplo', 'shape_double_arrow'));
        break;
      case ShapeCategory.circles:
        items.add(_buildShapeItem(ShapeType.circle, 'Círculo', 'shape_circle'));
        items.add(_buildShapeItem(ShapeType.ellipse, 'Elipse', 'shape_ellipse'));
        break;
      case ShapeCategory.triangles:
        items.add(_buildShapeItem(ShapeType.triangle, 'Equilátero', 'shape_triangle'));
        items.add(_buildShapeItem(ShapeType.triangleRight, 'Retângulo (90°)', 'shape_triangle_right'));
        break;
      case ShapeCategory.polygons:
        items.add(_buildShapeItem(ShapeType.rectangle, 'Retângulo', 'shape_rect'));
        items.add(_buildShapeItem(ShapeType.diamond, 'Losango', 'shape_diamond'));
        items.add(_buildShapeItem(ShapeType.hexagon, 'Hexágono', 'shape_hexagon'));
        break;
    }

    return items;
  }

  Widget _buildShapeItem(ShapeType type, String label, String assetName) {
    final isSelected = widget.activeShape == type;
    final isHorizontal = widget.direction == Axis.horizontal;
    return _ShapeItemButton(
      type: type,
      label: label,
      assetName: assetName,
      isSelected: isSelected,
      isHorizontal: isHorizontal,
      onTap: () => widget.onSelectShape(type),
    );
  }
}

class _ShapeCategoryButton extends StatefulWidget {
  final ShapeCategory category;
  final String label;
  final String assetName;
  final bool isSelected;
  final bool isHorizontal;
  final VoidCallback onTap;

  const _ShapeCategoryButton({
    required this.category,
    required this.label,
    required this.assetName,
    required this.isSelected,
    this.isHorizontal = true,
    required this.onTap,
  });

  @override
  State<_ShapeCategoryButton> createState() => _ShapeCategoryButtonState();
}

class _ShapeCategoryButtonState extends State<_ShapeCategoryButton> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final double scale = _isPressed ? 0.92 : (_isHovered ? 1.04 : 1.0);

    return Tooltip(
      message: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapUp: (_) => setState(() => _isPressed = false),
          onTapCancel: () {
            if (_isPressed) setState(() => _isPressed = false);
          },
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: widget.isHorizontal
                  ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
                  : const EdgeInsets.all(5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: widget.isSelected
                    ? MoscaroTokens.auroraBlue.withValues(alpha: 0.18)
                    : (_isHovered ? Colors.white.withValues(alpha: 0.06) : Colors.transparent),
                border: Border.all(
                  color: widget.isSelected ? MoscaroTokens.auroraBlue : Colors.transparent,
                  width: 1.0,
                ),
                boxShadow: widget.isSelected
                    ? [
                        BoxShadow(
                          color: MoscaroTokens.auroraBlue.withValues(alpha: 0.3),
                          blurRadius: 6,
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgIcon(
                    assetName: widget.assetName,
                    size: 14,
                    color: widget.isSelected ? MoscaroTokens.auroraBlue : Colors.white70,
                  ),
                  if (widget.isHorizontal) ...[
                    const SizedBox(width: 4),
                    Text(
                      widget.label,
                      style: TextStyle(
                        color: widget.isSelected ? Colors.white : Colors.white60,
                        fontSize: 11,
                        fontWeight: widget.isSelected ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShapeItemButton extends StatefulWidget {
  final ShapeType type;
  final String label;
  final String assetName;
  final bool isSelected;
  final bool isHorizontal;
  final VoidCallback onTap;

  const _ShapeItemButton({
    required this.type,
    required this.label,
    required this.assetName,
    required this.isSelected,
    this.isHorizontal = true,
    required this.onTap,
  });

  @override
  State<_ShapeItemButton> createState() => _ShapeItemButtonState();
}

class _ShapeItemButtonState extends State<_ShapeItemButton> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final double scale = _isPressed ? 0.90 : (_isHovered ? 1.06 : 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapUp: (_) => setState(() => _isPressed = false),
          onTapCancel: () {
            if (_isPressed) setState(() => _isPressed = false);
          },
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: widget.isSelected
                    ? MoscaroTokens.auroraPurple.withValues(alpha: 0.25)
                    : (_isHovered ? Colors.white.withValues(alpha: 0.06) : Colors.transparent),
                border: Border.all(
                  color: widget.isSelected ? MoscaroTokens.auroraPurple : Colors.white12,
                  width: widget.isSelected ? 1.4 : 0.8,
                ),
                boxShadow: widget.isSelected
                    ? [
                        BoxShadow(
                          color: MoscaroTokens.auroraPurple.withValues(alpha: 0.3),
                          blurRadius: 8,
                        ),
                      ]
                    : null,
              ),
              child: widget.isHorizontal
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SvgIcon(
                          assetName: widget.assetName,
                          size: 13,
                          color: widget.isSelected ? MoscaroTokens.auroraPurple : Colors.white70,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          widget.label,
                          style: TextStyle(
                            color: widget.isSelected ? Colors.white : Colors.white70,
                            fontSize: 10.5,
                            fontWeight: widget.isSelected ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ],
                    )
                  : Tooltip(
                      message: widget.label,
                      child: SvgIcon(
                        assetName: widget.assetName,
                        size: 14,
                        color: widget.isSelected ? MoscaroTokens.auroraPurple : Colors.white70,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../svg_icon.dart';

/// Botão híbrido Moscaro v2 para inserir conteúdo da IA no Canvas:
/// - Clique simples: insere automaticamente na posição livre do canvas.
/// - Segurar e arrastar: ativa o drag-and-drop para posicionamento livre.
class AiCanvasInsertButton<T extends Object> extends StatelessWidget {
  final T data;
  final String label;
  final String dragFeedbackLabel;
  final String iconName;
  final Color accentColor;
  final Color glassColor;
  final Color textPrimaryColor;
  final VoidCallback onTap;
  final Widget child;

  const AiCanvasInsertButton({
    super.key,
    required this.data,
    required this.label,
    required this.dragFeedbackLabel,
    required this.iconName,
    required this.accentColor,
    required this.glassColor,
    required this.textPrimaryColor,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Draggable<T>(
      data: data,
      feedbackOffset: const Offset(-20, -20),
      onDragStarted: () => HapticFeedback.mediumImpact(),
      feedback: Material(
        type: MaterialType.transparency,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: glassColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accentColor, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: accentColor.withValues(alpha: 0.35),
                blurRadius: 18,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgIcon(assetName: iconName, color: accentColor, size: 16),
              const SizedBox(width: 8),
              Text(
                dragFeedbackLabel,
                style: TextStyle(
                  color: textPrimaryColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
      child: child,
    );
  }
}

import 'package:flutter/material.dart';
import '../../../theme/moscaro_theme_controller.dart';
import '../../../theme/moscaro_v2_extension.dart';
import '../../../theme/moscaro_v2_tokens.dart';
import '../../moscaro_liquid_button.dart';
import '../../svg_icon.dart';

/// Modal Liquid Glass (Impeller-safe, sem `OpacityLayer`) para editar e reenviar
/// uma mensagem do usuário no Chat IA Global.
Future<String?> showHomeAiEditMessageDialog({
  required BuildContext context,
  required String initialText,
}) async {
  final editCtrl = TextEditingController(text: initialText);
  final result = await showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'HomeAiEditMessageDialog',
    barrierColor: Colors.black.withValues(alpha: 0.38),
    transitionDuration: const Duration(milliseconds: 140),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return ScaleTransition(
        scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, -0.02),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
    pageBuilder: (ctx, _, __) {
      final theme = MoscaroThemeController.instance.currentTheme;
      final accent = theme.accentPrimary;
      final isLight = MoscaroTokens.isLight;

      return Center(
        child: Material(
          type: MaterialType.transparency,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SvgIcon(name: 'pen', size: 15, color: accent),
                      const SizedBox(width: 8),
                      Text(
                        'Editar Mensagem',
                        style: TextStyle(
                          color: MoscaroTokens.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isLight
                          ? Colors.black.withValues(alpha: 0.04)
                          : Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.35),
                        width: 1.0,
                      ),
                    ),
                    child: TextField(
                      controller: editCtrl,
                      maxLines: 5,
                      minLines: 2,
                      autofocus: true,
                      style: TextStyle(
                        color: MoscaroTokens.textPrimary,
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      MoscaroLiquidButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        label: 'Cancelar',
                        height: 34,
                        fontSize: 12,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                      const SizedBox(width: 8),
                      MoscaroLiquidButton(
                        onPressed: () =>
                            Navigator.of(ctx).pop(editCtrl.text.trim()),
                        label: 'Reenviar',
                        isPrimary: true,
                        height: 34,
                        fontSize: 12,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                      ),
                    ],
                  ),
                ],
              ),
            ).moscaroV2(
              borderRadius: 22,
              blurSigma: theme.blurSigma,
              enableBlur: theme.enableModalsBlur,
            ),
          ),
        ),
      );
    },
  );
  editCtrl.dispose();
  return result;
}

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_glass_preset.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'note_models.dart';
import 'svg_icon.dart';

/// Exibe um menu expansível `moscaro-v2` ancorado ao botão `+` para escolher o tipo de nota.
Future<NoteType?> showNoteTypePickerDialog(BuildContext anchorContext) {
  final renderBox = anchorContext.findRenderObject() as RenderBox?;
  final overlayBox =
      Overlay.of(anchorContext).context.findRenderObject() as RenderBox?;

  Offset anchorPos = const Offset(100, 60);
  Size anchorSize = const Size(32, 32);

  if (renderBox != null && overlayBox != null) {
    anchorPos = renderBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    anchorSize = renderBox.size;
  }

  return showGeneralDialog<NoteType>(
    context: anchorContext,
    barrierDismissible: true,
    barrierLabel: 'Fechar menu',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (ctx, anim, secondaryAnim) {
      return _AnchoredNoteTypeMenu(
        anchorPos: anchorPos,
        anchorSize: anchorSize,
        animation: anim,
      );
    },
  );
}

class _AnchoredNoteTypeMenu extends StatelessWidget {
  final Offset anchorPos;
  final Size anchorSize;
  final Animation<double> animation;

  const _AnchoredNoteTypeMenu({
    required this.anchorPos,
    required this.anchorSize,
    required this.animation,
  });

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    const menuWidth = 228.0;
    const margin = 12.0;

    final left = (anchorPos.dx).clamp(
      margin,
      (screenSize.width - menuWidth - margin).clamp(margin, double.infinity),
    );
    final top = (anchorPos.dy + anchorSize.height + 6).clamp(
      margin,
      (screenSize.height - 130.0 - margin).clamp(margin, double.infinity),
    );

    final isLight = MoscaroTokens.isLight;
    final accent = MoscaroTokens.accentBlue;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          child: FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
              alignment: Alignment.topLeft,
              child: Material(
                color: Colors.transparent,
                child: GlassContainer(
                  settings: MoscaroGlassPreset.surface(),
                  shape: const LiquidRoundedSuperellipse(
                    borderRadius: MoscaroTokens.radiusPanel,
                  ),
                  child: Container(
                    width: menuWidth,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: MoscaroTokens.glassTint.withValues(
                        alpha: isLight ? 0.35 : 0.22,
                      ),
                      borderRadius:
                          BorderRadius.circular(MoscaroTokens.radiusPanel),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _NoteTypeMenuItem(
                          iconName: 'pen_tool',
                          title: 'Canvas Infinito',
                          subtitle: '.cncanvas',
                          accent: accent,
                          onTap: () =>
                              Navigator.of(context).pop(NoteType.canvas),
                        ),
                        const SizedBox(height: 4),
                        _NoteTypeMenuItem(
                          iconName: 'sidebar',
                          title: 'Tela Dividida',
                          subtitle: '.cnsplit',
                          accent: accent,
                          onTap: () =>
                              Navigator.of(context).pop(NoteType.splitMedia),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NoteTypeMenuItem extends StatelessWidget {
  final String iconName;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  const _NoteTypeMenuItem({
    required this.iconName,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        hoverColor: MoscaroTokens.textPrimary.withValues(alpha: 0.08),
        splashColor: accent.withValues(alpha: 0.14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              SvgIcon(
                name: iconName,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: MoscaroTokens.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(
                  color: MoscaroTokens.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

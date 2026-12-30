import 'package:flutter/material.dart';
import '../../services/sync/family_sync_controller.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../svg_icon.dart';

/// Banner flutuante no estilo moscaro-v2 para retomar notas de onde parou em outro dispositivo
class SessionHandoffBanner extends StatefulWidget {
  final void Function(String noteId, double panX, double panY, double zoom)? onOpenNote;

  const SessionHandoffBanner({
    super.key,
    this.onOpenNote,
  });

  @override
  State<SessionHandoffBanner> createState() => _SessionHandoffBannerState();
}

class _SessionHandoffBannerState extends State<SessionHandoffBanner> {
  bool _dismissed = false;
  String? _lastDismissedNoteId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FamilySyncController.instance,
      builder: (context, _) {
        final handoff = FamilySyncController.instance.lastHandoffState;
        if (handoff == null) return const SizedBox.shrink();

        if (_dismissed && _lastDismissedNoteId == handoff.noteId) {
          return const SizedBox.shrink();
        }

        final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SvgIcon(
                  name: 'handoff',
                  size: 18,
                  color: accent,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Continuar no ${handoff.deviceName}:',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: MoscaroTokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      handoff.noteTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: MoscaroTokens.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              MoscaroLiquidButton(
                isPrimary: true,
                label: 'Abrir agora',
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                onPressed: () {
                  widget.onOpenNote?.call(
                    handoff.noteId,
                    handoff.panX,
                    handoff.panY,
                    handoff.zoom,
                  );
                },
              ),
              const SizedBox(width: 6),
              MoscaroLiquidButton(
                iconName: 'close',
                iconSize: 14,
                tooltip: 'Dispensar',
                padding: const EdgeInsets.all(7),
                borderRadius: 10,
                onPressed: () {
                  setState(() {
                    _dismissed = true;
                    _lastDismissedNoteId = handoff.noteId;
                  });
                },
              ),
            ],
          ),
        ).moscaroV2(
          borderRadius: 14,
          borderColor: accent.withValues(alpha: 0.35),
        );
      },
    );
  }
}

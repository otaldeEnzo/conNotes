import 'package:flutter/material.dart';
import '../../services/sync/family_sync_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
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

        // Se o usuário dispensou essa nota específica, não exibe novamente
        if (_dismissed && _lastDismissedNoteId == handoff.noteId) {
          return const SizedBox.shrink();
        }

        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: MoscaroTokens.accentBlue.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const SvgIcon(
                  name: 'handoff',
                  size: 18,
                  color: MoscaroTokens.accentBlue,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Continuar no ${handoff.deviceName}:',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: Colors.white.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      handoff.noteTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: () {
                  widget.onOpenNote?.call(
                    handoff.noteId,
                    handoff.panX,
                    handoff.panY,
                    handoff.zoom,
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: MoscaroTokens.accentBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                child: const Text('Abrir agora'),
              ),
              const SizedBox(width: 6),
              IconButton(
                icon: const Icon(Icons.close, size: 16, color: Colors.white54),
                onPressed: () {
                  setState(() {
                    _dismissed = true;
                    _lastDismissedNoteId = handoff.noteId;
                  });
                },
                tooltip: 'Dispensar',
              ),
            ],
          ),
        ).moscaroV2(
          borderRadius: 14,
          backgroundColor: const Color(0xFF131722).withValues(alpha: 0.9),
          borderColor: MoscaroTokens.accentBlue.withValues(alpha: 0.3),
        );
      },
    );
  }
}

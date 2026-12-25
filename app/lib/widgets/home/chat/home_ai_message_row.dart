import 'package:flutter/material.dart';
import '../../../models/ai_message_model.dart';
import '../../../services/ai/home_ai_chat_controller.dart';
import '../../../services/workspace_storage_service.dart';
import '../../../theme/moscaro_theme_controller.dart';
import '../../../theme/moscaro_v2_tokens.dart';
import '../../ai_message_bubble_view.dart';
import '../../moscaro_liquid_button.dart';
import '../../note_models.dart';
import '../../svg_icon.dart';

/// Linha de mensagem do Chat IA Global (usuário com hover edit ou IA com chips de referência).
class HomeAiMessageRow extends StatelessWidget {
  final HomeAiMessageItem message;
  final String activeModelName;
  final ValueChanged<String> onFollowUpPrompt;
  final VoidCallback onEditMessage;
  final ValueChanged<NoteDocument>? onOpenNoteRequested;
  final HomeAiChatController controller;

  const HomeAiMessageRow({
    super.key,
    required this.message,
    required this.activeModelName,
    required this.onFollowUpPrompt,
    required this.onEditMessage,
    required this.controller,
    this.onOpenNoteRequested,
  });

  @override
  Widget build(BuildContext context) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

    if (message.isUser) {
      return _UserMessageBubble(
        message: message,
        accent: accent,
        onEdit: onEditMessage,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AiMessageBubbleView(
          message: AiMessage(
            id: message.id,
            role: AiMessageRole.assistant,
            content: message.text,
            timestamp: message.timestamp,
            modelName: activeModelName,
          ),
          onFollowUpPrompt: onFollowUpPrompt,
          onNavigateToNoteTarget: (noteId, cardId) {
            final targetNote = WorkspaceStorageService.instance.allNotes
                .cast<NoteDocument?>()
                .firstWhere(
                  (n) => n?.id == noteId,
                  orElse: () => null,
                );
            if (targetNote != null) {
              if (cardId != null && cardId.startsWith('rect:')) {
                final parts = cardId.substring(5).split(',');
                if (parts.length == 4) {
                  final l = double.tryParse(parts[0]);
                  final t = double.tryParse(parts[1]);
                  final w = double.tryParse(parts[2]);
                  final h = double.tryParse(parts[3]);
                  if (l != null && t != null && w != null && h != null) {
                    controller.pendingHighlightRect =
                        Rect.fromLTWH(l, t, w, h);
                  }
                }
              } else {
                controller.pendingHighlightCardId = cardId;
              }
              onOpenNoteRequested?.call(targetNote);
            }
          },
        ),
        if (message.referencedNoteTitles.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: message.referencedNoteTitles.map((title) {
              return ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: MoscaroLiquidButton(
                  onPressed: () {
                    final target = WorkspaceStorageService.instance.allNotes
                        .where((n) => n.title == title)
                        .firstOrNull;
                    if (target != null) {
                      onOpenNoteRequested?.call(target);
                    }
                  },
                  iconName: 'file',
                  iconSize: 12,
                  label: title,
                  fontSize: 11.2,
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  tooltip: 'Abrir "$title"',
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

class _UserMessageBubble extends StatefulWidget {
  final HomeAiMessageItem message;
  final Color accent;
  final VoidCallback onEdit;

  const _UserMessageBubble({
    required this.message,
    required this.accent,
    required this.onEdit,
  });

  @override
  State<_UserMessageBubble> createState() => _UserMessageBubbleState();
}

class _UserMessageBubbleState extends State<_UserMessageBubble> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Align(
        alignment: Alignment.centerRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AnimatedScale(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              scale: _isHovered ? 1.0 : 0.0,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: MoscaroLiquidButton(
                  onPressed: widget.onEdit,
                  iconName: 'pen',
                  iconSize: 12,
                  width: 28,
                  height: 28,
                  isCircle: true,
                  tooltip: 'Editar mensagem',
                ),
              ),
            ),
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 620),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                decoration: BoxDecoration(
                  color: widget.accent.withValues(alpha: isLight ? 0.12 : 0.15),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(18),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(6),
                  ),
                  border: Border.all(
                    color: widget.accent.withValues(alpha: isLight ? 0.35 : 0.42),
                    width: 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.message.attachments.isNotEmpty) ...[
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        alignment: WrapAlignment.end,
                        children: widget.message.attachments.map((att) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: widget.accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: widget.accent.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SvgIcon(
                                  name: att.isPdf ? 'file' : 'image',
                                  size: 11,
                                  color: widget.accent,
                                ),
                                const SizedBox(width: 5),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 140),
                                  child: Text(
                                    att.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: MoscaroTokens.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                      if (widget.message.text.isNotEmpty)
                        const SizedBox(height: 6),
                    ],
                    if (widget.message.text.isNotEmpty)
                      Text(
                        widget.message.text,
                        style: TextStyle(
                          fontSize: 13.8,
                          height: 1.45,
                          color: MoscaroTokens.textPrimary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

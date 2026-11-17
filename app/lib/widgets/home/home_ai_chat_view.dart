import 'dart:convert';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../models/ai_message_model.dart';
import '../../models/home_ai_attachment.dart';
import '../../services/ai/home_ai_chat_controller.dart';
import '../../services/ai_service_bridge.dart';
import '../../services/settings_service.dart';
import '../../services/workspace_storage_service.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../ai_message_bubble_view.dart';
import '../ai_model_selector_pill.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../note_models.dart';
import '../svg_icon.dart';

/// Interface completa do Chat Global de IA com execução contínua em background via HomeAiChatController.
class HomeAiChatView extends StatefulWidget {
  final ValueChanged<NoteDocument>? onOpenNoteRequested;

  const HomeAiChatView({
    super.key,
    this.onOpenNoteRequested,
  });

  @override
  State<HomeAiChatView> createState() => _HomeAiChatViewState();
}

class _HomeAiChatViewState extends State<HomeAiChatView> {
  final TextEditingController _promptController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final HomeAiChatController _ctrl = HomeAiChatController.instance;
  bool _isModelMenuOpen = false;
  List<String> _cachedQuickSuggestions = const [];

  void _refreshQuickSuggestions() {
    final recent = List<NoteDocument>.from(
      WorkspaceStorageService.instance.allNotes,
    )..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final suggestions = <String>[];
    if (recent.isNotEmpty) {
      suggestions.add('Resuma os pontos principais de "${recent.first.title}"');
    }
    if (recent.length > 1) {
      suggestions.add('Crie um quiz de revisão sobre "${recent[1].title}"');
    }
    suggestions.addAll([
      'Gere uma nota com explicação sobre Teorema de Stokes',
      'Organize minhas notas em cadernos e com tags',
    ]);
    _cachedQuickSuggestions = suggestions.take(4).toList();
  }

  @override
  void initState() {
    super.initState();
    _ctrl.ensureInitialized();
    _ctrl.addListener(_onControllerChanged);
    _refreshQuickSuggestions();
    WorkspaceStorageService.instance.addListener(_refreshQuickSuggestions);
  }

  int _lastMessageCount = 0;
  String _lastMessageText = '';
  bool _shouldAutoRoll = false;
  final GlobalKey _latestResponseKey = GlobalKey();

  bool _isAtBottom() {
    if (!_scrollController.hasClients) return true;
    return _scrollController.offset >=
        _scrollController.position.maxScrollExtent - 60;
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final wasAtBottom = _isAtBottom();
    final newCount = _ctrl.messages.length;
    final hasNewMessage = newCount > _lastMessageCount;
    final currentLastText = newCount > 0 ? _ctrl.messages.last.text : '';
    final contentChanged = currentLastText != _lastMessageText;
    _lastMessageCount = newCount;
    _lastMessageText = currentLastText;
    setState(() {});
    if (hasNewMessage) {
      final isUserMsg = newCount > 0 && _ctrl.messages.last.isUser;
      if (wasAtBottom || isUserMsg) {
        _shouldAutoRoll = true;
        _scrollToNewResponse();
      }
    } else if (_shouldAutoRoll && _ctrl.isProcessing && contentChanged) {
      _scrollToNewResponse(animate: false);
    } else if (_shouldAutoRoll && !_ctrl.isProcessing) {
      _scrollToNewResponse();
      _shouldAutoRoll = false;
    }
  }

  Future<void> _sendMessage(String text) async {
    if (text.trim().isEmpty || _ctrl.isProcessing) return;
    _promptController.clear();
    await _ctrl.sendMessage(
      text,
      onOpenNoteRequested: widget.onOpenNoteRequested,
    );
  }

  Future<void> _openEditMessageDialog(HomeAiMessageItem msg) async {
    final editCtrl = TextEditingController(text: msg.text);
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final edited = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          width: 440,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: MoscaroTokens.glassTint,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: accent.withValues(alpha: 0.45)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Editar Mensagem',
                style: TextStyle(
                  color: MoscaroTokens.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: editCtrl,
                maxLines: 4,
                autofocus: true,
                style: TextStyle(color: MoscaroTokens.textPrimary, fontSize: 13.5),
                decoration: InputDecoration(
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: accent.withValues(alpha: 0.3)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: accent),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: Text('Cancelar', style: TextStyle(color: MoscaroTokens.textSecondary)),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(editCtrl.text.trim()),
                    style: TextButton.styleFrom(
                      backgroundColor: accent.withValues(alpha: 0.18),
                      foregroundColor: accent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: accent.withValues(alpha: 0.5)),
                      ),
                    ),
                    child: const Text('Reenviar'),
                  ),
                ],
              ),
            ],
          ),
        ).moscaroV2(borderRadius: 20, enableBlur: true),
      ),
    );
    editCtrl.dispose();
    if (edited != null && edited.isNotEmpty) {
      await _ctrl.editAndResend(
        msg.id,
        edited,
        onOpenNoteRequested: widget.onOpenNoteRequested,
      );
    }
  }

  Future<void> _openContextPicker() async {
    final allNotes = WorkspaceStorageService.instance.allNotes;
    final folders = const <NotebookFolder>[];
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    String filter = '';
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final filtered = filter.trim().isEmpty
              ? allNotes
              : allNotes
                  .where((n) =>
                      n.title.toLowerCase().contains(filter.toLowerCase()) ||
                      n.tags.any((t) =>
                          t.toLowerCase().contains(filter.toLowerCase())))
                  .toList();
          return Dialog(
            backgroundColor: Colors.transparent,
            child: Container(
              width: 460,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: MoscaroTokens.glassTint,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: accent.withValues(alpha: 0.45)),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        SvgIcon(name: 'ai', size: 18, color: accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Contexto da IA Global',
                            style: TextStyle(
                              color: MoscaroTokens.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            setDialogState(() {
                              _ctrl.includeAllNotes = false;
                              _ctrl.pinnedNotes
                                ..clear()
                                ..addAll(allNotes);
                            });
                            setState(() {});
                          },
                          child: Text('Selecionar Todas',
                              style: TextStyle(color: accent, fontSize: 12)),
                        ),
                        if (_ctrl.pinnedNotes.isNotEmpty)
                          TextButton(
                            onPressed: () {
                              setDialogState(() => _ctrl.pinnedNotes.clear());
                              setState(() {});
                            },
                            child: Text('Limpar',
                                style: TextStyle(color: accent, fontSize: 12)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<bool>(
                      style: ButtonStyle(
                        backgroundColor:
                            WidgetStateProperty.resolveWith((states) {
                          return states.contains(WidgetState.selected)
                              ? accent.withValues(alpha: 0.22)
                              : Colors.transparent;
                        }),
                        foregroundColor:
                            WidgetStateProperty.resolveWith((states) {
                          return states.contains(WidgetState.selected)
                              ? accent
                              : MoscaroTokens.textSecondary;
                        }),
                      ),
                      segments: const [
                        ButtonSegment(value: true, label: Text('Todas as Notas')),
                        ButtonSegment(
                            value: false, label: Text('Notas / Cadernos')),
                      ],
                      selected: {_ctrl.includeAllNotes},
                      onSelectionChanged: (sel) {
                        setDialogState(() => _ctrl.includeAllNotes = sel.first);
                        setState(() {});
                      },
                    ),
                    if (!_ctrl.includeAllNotes) ...[
                      const SizedBox(height: 10),
                      if (folders.isNotEmpty) ...[
                        SizedBox(
                          height: 30,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: folders.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 6),
                            itemBuilder: (_, i) {
                              final f = folders[i];
                              final allInFolder = f.notes.isNotEmpty &&
                                  f.notes.every((n) => _ctrl.pinnedNotes
                                      .any((p) => p.id == n.id));
                              return ActionChip(
                                label: Text(f.name,
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        color: allInFolder
                                            ? accent
                                            : MoscaroTokens.textPrimary)),
                                backgroundColor: allInFolder
                                    ? accent.withValues(alpha: 0.2)
                                    : Colors.transparent,
                                side: BorderSide(
                                    color: accent.withValues(alpha: 0.35)),
                                onPressed: () {
                                  setDialogState(() {
                                    if (allInFolder) {
                                      _ctrl.pinnedNotes.removeWhere((p) =>
                                          f.notes.any((n) => n.id == p.id));
                                    } else {
                                      for (final n in f.notes) {
                                        if (!_ctrl.pinnedNotes
                                            .any((p) => p.id == n.id)) {
                                          _ctrl.pinnedNotes.add(n);
                                        }
                                      }
                                    }
                                  });
                                  setState(() {});
                                },
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      TextField(
                        onChanged: (v) => setDialogState(() => filter = v),
                        style: TextStyle(
                            color: MoscaroTokens.textPrimary, fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'Filtrar notas por título ou tag...',
                          hintStyle: TextStyle(
                              color: MoscaroTokens.textSecondary,
                              fontSize: 12.5),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                                color: accent.withValues(alpha: 0.3)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: accent),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 230,
                        child: ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final note = filtered[i];
                            final isPinned = _ctrl.pinnedNotes
                                .any((p) => p.id == note.id);
                            return CheckboxListTile(
                              dense: true,
                              activeColor: accent,
                              checkColor: Colors.black,
                              value: isPinned,
                              title: Text(
                                note.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: MoscaroTokens.textPrimary,
                                  fontSize: 13,
                                ),
                              ),
                              onChanged: (checked) {
                                setDialogState(() {
                                  if (checked == true) {
                                    if (!isPinned) _ctrl.pinnedNotes.add(note);
                                  } else {
                                    _ctrl.pinnedNotes
                                        .removeWhere((p) => p.id == note.id);
                                  }
                                });
                                setState(() {});
                              },
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: TextButton.styleFrom(
                          backgroundColor: accent.withValues(alpha: 0.18),
                          foregroundColor: accent,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                                color: accent.withValues(alpha: 0.5)),
                          ),
                        ),
                        child: const Text('Concluir',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ),
              ),
            ).moscaroV2(borderRadius: 20, enableBlur: true),
          );
        },
      ),
    );
  }

  void _scrollToNewResponse({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      final targetContext = _latestResponseKey.currentContext;
      double targetOffset = maxExtent;

      if (targetContext != null) {
        final renderObj = targetContext.findRenderObject();
        if (renderObj != null && renderObj.attached) {
          final viewport = RenderAbstractViewport.of(renderObj);
          final anchorTop = viewport.getOffsetToReveal(renderObj, 0.0).offset - 8.0;
          targetOffset = math.min(anchorTop.clamp(0.0, maxExtent), maxExtent);
        }
      } else {
        _scrollController.jumpTo(maxExtent);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;
          final ctx = _latestResponseKey.currentContext;
          final renderObj = ctx?.findRenderObject();
          if (renderObj != null && renderObj.attached) {
            final newMax = _scrollController.position.maxScrollExtent;
            final viewport = RenderAbstractViewport.of(renderObj);
            final anchorTop = viewport.getOffsetToReveal(renderObj, 0.0).offset - 8.0;
            final nextOffset = math.min(anchorTop.clamp(0.0, newMax), newMax);
            if ((_scrollController.offset - nextOffset).abs() >= 2.0) {
              _scrollController.animateTo(
                nextOffset,
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
              );
            }
          }
        });
        return;
      }

      if ((_scrollController.offset - targetOffset).abs() < 2.0) return;
      if (animate) {
        _scrollController.animateTo(
          targetOffset,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(targetOffset);
      }
    });
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onControllerChanged);
    WorkspaceStorageService.instance.removeListener(_refreshQuickSuggestions);
    _promptController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: isLight ? 0.15 : 0.2),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.6),
                      width: 1.0,
                    ),
                  ),
                  child: Center(
                    child: SvgIcon(name: 'ai', size: 18, color: accent),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Assistente Global conNotes',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: isLight ? const Color(0xFF0F172A) : Colors.white,
                        ),
                      ),
                      AnimatedBuilder(
                        animation: WorkspaceStorageService.instance,
                        builder: (context, _) {
                          final count =
                              WorkspaceStorageService.instance.allNotes.length;
                          return Text(
                            '$count notas indexadas em memória local',
                            style: TextStyle(
                              fontSize: 12,
                              color: MoscaroTokens.textSecondary,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                AiModelSelectorPill(
                  selectedModel: _ctrl.activeModel,
                  isOpen: _isModelMenuOpen,
                  onToggle: () =>
                      setState(() => _isModelMenuOpen = !_isModelMenuOpen),
                ),
                const SizedBox(width: 6),
                TextButton.icon(
                  onPressed: _openContextPicker,
                  icon: SvgIcon(name: 'add', size: 14, color: accent),
                  label: Text(
                    _ctrl.includeAllNotes
                        ? 'Todas as Notas'
                        : 'Contexto (${_ctrl.pinnedNotes.length})',
                    style: TextStyle(fontSize: 12, color: accent),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton.icon(
                  onPressed: _ctrl.startNewThread,
                  icon: SvgIcon(name: 'ai', size: 14, color: accent),
                  label: Text(
                    'Nova Conversa',
                    style: TextStyle(fontSize: 12, color: accent),
                  ),
                ),
              ],
            ),

            // Dropdown animado de modelos
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: _isModelMenuOpen
                  ? Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Container(
                        constraints: const BoxConstraints(maxHeight: 240),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: MoscaroTokens.glassTint,
                          borderRadius: BorderRadius.circular(14),
                          border:
                              Border.all(color: accent.withValues(alpha: 0.45)),
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: AiServiceBridge.instance
                                  .getAvailableModels(
                                      SettingsService.instance.currentSettings)
                                  .map((m) {
                                final selected = m.id == _ctrl.activeModel.id;
                                return AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? accent.withValues(alpha: 0.16)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: ListTile(
                                    dense: true,
                                    title: Text(
                                      m.displayName,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: MoscaroTokens.textPrimary,
                                      ),
                                    ),
                                    trailing: m.badge.isNotEmpty
                                        ? Text(m.badge,
                                            style: TextStyle(
                                                fontSize: 10.5, color: accent))
                                        : null,
                                    onTap: () {
                                      _ctrl.setModel(m);
                                      Future.delayed(
                                        const Duration(milliseconds: 120),
                                        () {
                                          if (mounted) {
                                            setState(
                                                () => _isModelMenuOpen = false);
                                          }
                                        },
                                      );
                                    },
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),

            if (_ctrl.globalThreads.length > 1) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 28,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _ctrl.globalThreads.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final t = _ctrl.globalThreads[index];
                    final selected = t.id == _ctrl.activeThreadId;
                    return GestureDetector(
                      onTap: () => _ctrl.switchToThread(t),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: selected
                              ? accent.withValues(alpha: 0.22)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected
                                ? accent
                                : MoscaroTokens.borderSubtle,
                          ),
                        ),
                        child: Text(
                          t.title,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: MoscaroTokens.textPrimary,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],

            const SizedBox(height: 14),

            // Lista de Mensagens com seleção de texto habilitada
            Expanded(
              child: SelectionArea(
                child: MoscaroSleekScrollbar(
                  controller: _scrollController,
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(scrollbars: false),
                    child: NotificationListener<UserScrollNotification>(
                      onNotification: (notification) {
                        if (notification.direction != ScrollDirection.idle) {
                          _shouldAutoRoll = false;
                        }
                        return false;
                      },
                      child: ListView.separated(
                    controller: _scrollController,
                    physics: const BouncingScrollPhysics(),
                    padding:
                        const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    itemCount: _ctrl.messages.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 14),
                    itemBuilder: (context, index) {
                      final msg = _ctrl.messages[index];
                      final lastUserIndex = _ctrl.messages.lastIndexWhere((m) => m.isUser);
                      final anchorIndex = lastUserIndex >= 0
                          ? lastUserIndex
                          : _ctrl.messages.length - 1;
                      final isAnchor = index == anchorIndex;
                      final Widget itemWidget;
                      if (!msg.isUser) {
                        itemWidget = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AiMessageBubbleView(
                              message: AiMessage(
                                id: msg.id,
                                role: AiMessageRole.assistant,
                                content: msg.text,
                                timestamp: msg.timestamp,
                                modelName: _ctrl.activeModel.displayName,
                              ),
                              onFollowUpPrompt: _sendMessage,
                              onNavigateToNoteTarget: (noteId, cardId) {
                                final targetNote = WorkspaceStorageService
                                    .instance.allNotes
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
                                        _ctrl.pendingHighlightRect = Rect.fromLTWH(l, t, w, h);
                                      }
                                    }
                                  } else {
                                    _ctrl.pendingHighlightCardId = cardId;
                                  }
                                  widget.onOpenNoteRequested?.call(targetNote);
                                }
                              },
                            ),
                            if (msg.referencedNoteTitles.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children:
                                    msg.referencedNoteTitles.map((title) {
                                  return GestureDetector(
                                    onTap: () {
                                      final target = WorkspaceStorageService
                                          .instance.allNotes
                                          .where((n) => n.title == title)
                                          .firstOrNull;
                                      if (target != null) {
                                        widget.onOpenNoteRequested
                                            ?.call(target);
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                            color:
                                                accent.withValues(alpha: 0.4)),
                                      ),
                                      child: Text(
                                        title,
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            color: accent,
                                            fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ],
                        );
                      } else {
                        itemWidget = _buildUserBubble(msg, accent);
                      }
                      return KeyedSubtree(
                        key: isAnchor ? _latestResponseKey : ValueKey(msg.id),
                        child: itemWidget,
                      );
                    },
                  ),
                ),
                ),
              ),
            ),
          ),

            if (_ctrl.isProcessing)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Analisando notas e gerando resposta...',
                      style: TextStyle(
                        fontSize: 12,
                        color: MoscaroTokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),

            if (_ctrl.messages.length <= 2)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _cachedQuickSuggestions.map((s) {
                    return ActionChip(
                      label: Text(
                        s,
                        style: TextStyle(
                          fontSize: 12,
                          color: MoscaroTokens.textPrimary,
                        ),
                      ),
                      backgroundColor: Colors.transparent,
                      side: BorderSide(color: accent.withValues(alpha: 0.35)),
                      onPressed: () => _sendMessage(s),
                    );
                  }).toList(),
                ),
              ),

            if (_ctrl.pendingAttachments.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: _ctrl.pendingAttachments.map((att) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SvgIcon(
                            name: att.isPdf ? 'file' : 'image',
                            size: 13,
                            color: accent,
                          ),
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 160),
                            child: Text(
                              att.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: MoscaroTokens.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: () => _ctrl.removeAttachment(att.id),
                            child: SvgIcon(
                              name: 'close',
                              size: 12,
                              color: MoscaroTokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),

            // Barra de escrita no padrão Moscaro v2 + Tema Ativo
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: MoscaroTokens.glassTint,
                borderRadius: BorderRadius.circular(MoscaroTokens.radiusButton),
                border: Border.all(
                  color: accent.withValues(alpha: isLight ? 0.35 : 0.45),
                  width: 1.0,
                ),
              ),
              child: Row(
                children: [
                  Tooltip(
                    message: 'Anexar mídia ou PDF',
                    child: InkWell(
                      onTap: () async {
                        final res = await FilePicker.pickFiles(
                          type: FileType.custom,
                          allowedExtensions: const [
                            'png',
                            'jpg',
                            'jpeg',
                            'webp',
                            'gif',
                            'pdf',
                          ],
                        );
                        if (res.isEmpty) return;
                        final picked = <HomeAiAttachment>[];
                        for (final f in res) {
                          final ext = f.name.split('.').last.toLowerCase();
                          final isPdf = ext == 'pdf';
                          String? b64;
                          if (!isPdf) {
                            final bytes = await f.readAsBytes();
                            b64 = base64Encode(bytes);
                          }
                          picked.add(HomeAiAttachment(
                            id: 'att_${DateTime.now().microsecondsSinceEpoch}_${f.name}',
                            name: f.name,
                            filePath: f.path,
                            base64Data: b64,
                            isPdf: isPdf,
                          ));
                        }
                        _ctrl.addAttachments(picked);
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: SvgIcon(
                          name: 'add',
                          size: 16,
                          color: MoscaroTokens.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _promptController,
                      onSubmitted: _sendMessage,
                      style: TextStyle(
                        fontSize: 14,
                        color: MoscaroTokens.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText:
                            'Pergunte sobre qualquer nota, fórmula ou resumo...',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: MoscaroTokens.textSecondary,
                        ),
                        isDense: true,
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => _sendMessage(_promptController.text),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.35),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: const Center(
                        child: SvgIcon(
                          name: 'send',
                          size: 15,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ).moscaroV2(
              borderRadius: MoscaroTokens.radiusButton,
              blurSigma: 16.0,
              enableBlur: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUserBubble(HomeAiMessageItem msg, Color accent) {
    return Align(
      alignment: Alignment.centerRight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Editar mensagem',
            icon: SvgIcon(
              name: 'pen',
              size: 13,
              color: MoscaroTokens.textSecondary,
            ),
            onPressed: () => _openEditMessageDialog(msg),
          ),
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 640),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: accent.withValues(alpha: 0.35),
                  width: 1.0,
                ),
              ),
              child: Text(
                msg.text,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: MoscaroTokens.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../services/ai/home_ai_chat_controller.dart';
import '../../services/workspace_storage_service.dart';
import '../../theme/moscaro_glass_preset.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../moscaro_smooth_scroll.dart';
import '../note_models.dart';
import 'chat/home_ai_chat_header.dart';
import 'chat/home_ai_composer.dart';
import 'chat/home_ai_context_dialog.dart';
import 'chat/home_ai_edit_message_dialog.dart';
import 'chat/home_ai_empty_hero.dart';
import 'chat/home_ai_message_row.dart';
import 'chat/home_ai_threads_panel.dart';

/// Interface completa do Chat IA Global na tela inicial, no padrão moscaro-v2 Liquid Glass.
/// Execução contínua em background via [HomeAiChatController].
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
  final GlobalKey _latestResponseKey = GlobalKey();

  bool _isThreadsRailOpen = false;
  List<String> _cachedQuickSuggestions = const [];
  int _lastMessageCount = 0;
  String _lastMessageText = '';
  bool _shouldAutoRoll = false;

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
    if ((text.trim().isEmpty && _ctrl.pendingAttachments.isEmpty) ||
        _ctrl.isProcessing) {
      return;
    }
    _promptController.clear();
    await _ctrl.sendMessage(
      text,
      onOpenNoteRequested: widget.onOpenNoteRequested,
    );
  }

  Future<void> _editMessage(HomeAiMessageItem msg) async {
    final edited = await showHomeAiEditMessageDialog(
      context: context,
      initialText: msg.text,
    );
    if (edited != null && edited.isNotEmpty) {
      await _ctrl.editAndResend(
        msg.id,
        edited,
        onOpenNoteRequested: widget.onOpenNoteRequested,
      );
    }
  }

  Future<void> _openContextPicker() async {
    await showHomeAiContextDialog(
      context: context,
      controller: _ctrl,
    );
    if (mounted) setState(() {});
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
          final anchorTop =
              viewport.getOffsetToReveal(renderObj, 0.0).offset - 8.0;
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
            final anchorTop =
                viewport.getOffsetToReveal(renderObj, 0.0).offset - 8.0;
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
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final hasOnlyGreeting =
        _ctrl.messages.length <= 1 && !_ctrl.isProcessing;
    final lastUserIndex = _ctrl.messages.lastIndexWhere((m) => m.isUser);
    final anchorIndex =
        lastUserIndex >= 0 ? lastUserIndex : _ctrl.messages.length - 1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 12, 28, 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 960;
          final showRail =
              isWide && _isThreadsRailOpen && _ctrl.globalThreads.isNotEmpty;

          final chatColumn = Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  HomeAiChatHeader(
                    activeModel: _ctrl.activeModel,
                    onModelSelected: _ctrl.setModel,
                    includeAllNotes: _ctrl.includeAllNotes,
                    pinnedNotesCount: _ctrl.pinnedNotes.length,
                    onOpenContextPicker: _openContextPicker,
                    onNewThread: _ctrl.startNewThread,
                    isWideLayout: isWide,
                    isThreadsRailOpen: _isThreadsRailOpen,
                    threadCount: _ctrl.globalThreads.length,
                    onToggleThreadsRail: () => setState(
                      () => _isThreadsRailOpen = !_isThreadsRailOpen,
                    ),
                  ),
                  if (!isWide && _ctrl.globalThreads.length > 1) ...[
                    const SizedBox(height: 2),
                    HomeAiThreadsPillsBar(
                      threads: _ctrl.globalThreads,
                      activeThreadId: _ctrl.activeThreadId,
                      onSelectThread: _ctrl.switchToThread,
                    ),
                    const SizedBox(height: 10),
                  ],
                  Expanded(
                    child: hasOnlyGreeting
                        ? HomeAiEmptyHero(
                            suggestions: _cachedQuickSuggestions,
                            onSuggestionTap: _sendMessage,
                          )
                        : SelectionArea(
                            child: MoscaroSleekScrollbar(
                              controller: _scrollController,
                              child: MoscaroSmoothScroll(
                                controller: _scrollController,
                                child: ScrollConfiguration(
                                  behavior: ScrollConfiguration.of(context)
                                      .copyWith(scrollbars: false),
                                  child: NotificationListener<
                                      UserScrollNotification>(
                                    onNotification: (notification) {
                                      if (notification.direction !=
                                          ScrollDirection.idle) {
                                        _shouldAutoRoll = false;
                                      }
                                      return false;
                                    },
                                    child: ListView.separated(
                                      controller: _scrollController,
                                      physics: const BouncingScrollPhysics(),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                        horizontal: 6,
                                      ),
                                      itemCount: _ctrl.messages.length,
                                      separatorBuilder: (_, __) =>
                                          const SizedBox(height: 14),
                                      itemBuilder: (context, index) {
                                        final msg = _ctrl.messages[index];
                                        final isAnchor = index == anchorIndex;
                                        return KeyedSubtree(
                                          key: isAnchor
                                              ? _latestResponseKey
                                              : ValueKey(msg.id),
                                          child: HomeAiMessageRow(
                                            message: msg,
                                            activeModelName:
                                                _ctrl.activeModel.displayName,
                                            onFollowUpPrompt: _sendMessage,
                                            onEditMessage: () =>
                                                _editMessage(msg),
                                            controller: _ctrl,
                                            onOpenNoteRequested:
                                                widget.onOpenNoteRequested,
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                  if (_ctrl.isProcessing)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10, left: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(accent),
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
                  HomeAiComposer(
                    controller: _promptController,
                    pendingAttachments: _ctrl.pendingAttachments,
                    isProcessing: _ctrl.isProcessing,
                    onSend: _sendMessage,
                    onStop: _ctrl.cancelGeneration,
                    onAddAttachments: _ctrl.addAttachments,
                    onRemoveAttachment: _ctrl.removeAttachment,
                  ),
                ],
              ),
            ),
          );

          return GlassContainer(
            useOwnLayer: false,
            settings: MoscaroGlassPreset.surface(),
            shape: const LiquidRoundedSuperellipse(borderRadius: 24),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    width: showRail ? 236 : 0,
                    margin: EdgeInsets.only(right: showRail ? 14 : 0),
                    clipBehavior: Clip.hardEdge,
                    decoration: const BoxDecoration(),
                    child: showRail
                        ? OverflowBox(
                            alignment: Alignment.topLeft,
                            minWidth: 236,
                            maxWidth: 236,
                            child: HomeAiThreadsRail(
                              threads: _ctrl.globalThreads,
                              activeThreadId: _ctrl.activeThreadId,
                              onSelectThread: _ctrl.switchToThread,
                              onNewThread: _ctrl.startNewThread,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  Expanded(child: chatColumn),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

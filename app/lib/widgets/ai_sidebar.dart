import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import '../models/ai_message_model.dart';
import '../models/ai_provider_models.dart';
import '../services/ai_service_bridge.dart';
import '../services/settings_service.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_theme_controller.dart';
import 'ai_message_bubble_view.dart';
import 'ai_model_selector_pill.dart';
import 'ai_scope_selector_pill.dart';
import 'moscaro_sleek_scrollbar.dart';
import 'moscaro_window_title_bar.dart';
import 'prompt_input_box.dart';
import 'settings_models.dart';
import 'svg_icon.dart';

/// Painel Lateral Direito da IA em Vidro Líquido Moscaro v2 com Chat Reativo, Seletores e Drag and Drop
class AiSidebar extends StatefulWidget {
  final bool isOpen;
  final VoidCallback onClose;
  final List<AiMessage> messages;
  final bool isStreaming;
  final AiModelDefinition activeModel;
  final AiScopeType activeScope;
  final ValueChanged<AiModelDefinition> onSelectModel;
  final ValueChanged<AiScopeType> onSelectScope;
  final void Function(String prompt, List<String> attachedImagesBase64) onSubmitPrompt;
  final List<String> availableNoteTitles;
  final VoidCallback onClearChat;
  final ValueChanged<AiMessage> onInsertIntoCanvas;
  final ValueChanged<AiMediaDragData>? onInsertMediaIntoCanvas;
  final VoidCallback onOpenSettings;
  final VoidCallback? onSelectCanvasArea;
  final ValueChanged<double>? onWidthChanged;
  final ValueChanged<bool>? onResizingChanged;

  const AiSidebar({
    super.key,
    required this.isOpen,
    required this.onClose,
    required this.messages,
    required this.isStreaming,
    required this.activeModel,
    required this.activeScope,
    required this.onSelectModel,
    required this.onSelectScope,
    required this.onSubmitPrompt,
    this.availableNoteTitles = const [],
    required this.onClearChat,
    required this.onInsertIntoCanvas,
    this.onInsertMediaIntoCanvas,
    required this.onOpenSettings,
    this.onSelectCanvasArea,
    this.onWidthChanged,
    this.onResizingChanged,
  });

  /// Calcula a largura responsiva da sidebar conforme dimensões e orientação da tela.
  static double calculateSidebarWidth(BuildContext context, double userWidth) {
    final media = MediaQuery.sizeOf(context);
    final screenWidth = media.width;
    final screenHeight = media.height;
    final isPortrait = screenHeight >= screenWidth;

    if (screenWidth < 600 || (isPortrait && screenWidth < 700)) {
      // Mobile Portrait: 82% of screen width
      return screenWidth * 0.82;
    } else if (!isPortrait && screenHeight < 600) {
      // Mobile Landscape: min(320.0, screenWidth * 0.42)
      return math.min(320.0, screenWidth * 0.42);
    } else if (screenWidth < 900) {
      // Intermediate
      return math.min(userWidth, screenWidth * 0.45);
    } else {
      // Desktop / Tablet
      return userWidth.clamp(320.0, screenWidth * 0.60);
    }
  }

  @override
  State<AiSidebar> createState() => AiSidebarState();
}

class AiSidebarState extends State<AiSidebar> {
  final ScrollController _scrollController = _CoalescedWheelScrollController();
  int _lastMessageCount = 0;
  String _lastMessageContent = '';
  bool _shouldAutoRoll = false;
  final GlobalKey<PromptInputBoxState> promptInputKey = GlobalKey<PromptInputBoxState>();
  final GlobalKey _latestResponseKey = GlobalKey();
  bool _isModelMenuOpen = false;
  bool _showDiscoveredModels = false;
  final ScrollController _modelListScrollController = ScrollController();
  bool _isScopeMenuOpen = false;
  final ValueNotifier<bool> _showScrollToBottomNotifier = ValueNotifier<bool>(false);
  late final ValueNotifier<double> _widthNotifier;
  double? _customFontSize;
  bool _isResizing = false;
  double _dragStartGlobalX = 0.0;
  double _dragStartWidth = 480.0;
  int _lastResizeTime = 0;
  bool _keepMounted = false;

  /// Permite anexar imagem externamente (captura do canvas ou card de mídia)
  void attachImage({
    required Uint8List bytes,
    required String base64,
    String? defaultPrompt,
    bool clearPrompt = false,
  }) {
    promptInputKey.currentState?.attachImage(
      bytes: bytes,
      base64: base64,
      defaultPrompt: defaultPrompt,
      clearPrompt: clearPrompt,
    );
  }

  /// Permite anexar texto de referência externamente (seleção em documento PDF)
  void attachTextReference(String text, {String? defaultPrompt}) {
    promptInputKey.currentState?.attachTextReference(
      text,
      defaultPrompt: defaultPrompt,
    );
  }

  @override
  void initState() {
    super.initState();
    _lastMessageCount = widget.messages.length;
    _scrollController.addListener(_checkScrollPosition);
    final settings = SettingsService.instance.settings;
    _widthNotifier = ValueNotifier<double>(settings.aiSidebarWidth);
    widget.onWidthChanged?.call(settings.aiSidebarWidth);
    _customFontSize = settings.aiSidebarFontSize;
    _keepMounted = widget.isOpen;
    if (widget.isOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        promptInputKey.currentState?.focus();
        _scrollToNewResponse(animate: false);
      });
      Future.delayed(const Duration(milliseconds: 150), () {
        if (mounted && widget.isOpen) {
          promptInputKey.currentState?.focus();
          _scrollToNewResponse(animate: false);
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_checkScrollPosition);
    _scrollController.dispose();
    _showScrollToBottomNotifier.dispose();
    _widthNotifier.dispose();
    super.dispose();
  }

  void _checkScrollPosition() {
    if (!_scrollController.hasClients || widget.messages.isEmpty) {
      if (_showScrollToBottomNotifier.value) {
        _showScrollToBottomNotifier.value = false;
      }
      return;
    }
    final position = _scrollController.position;
    if (position.maxScrollExtent <= 20) {
      if (_showScrollToBottomNotifier.value) {
        _showScrollToBottomNotifier.value = false;
      }
      return;
    }
    final isNotAtBottom = _scrollController.offset > 60;
    if (isNotAtBottom) {
      _shouldAutoRoll = false;
    } else if (widget.isStreaming) {
      _shouldAutoRoll = true;
    }
    if (isNotAtBottom != _showScrollToBottomNotifier.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && isNotAtBottom != _showScrollToBottomNotifier.value) {
          _showScrollToBottomNotifier.value = isNotAtBottom;
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant AiSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final settings = SettingsService.instance.settings;
    if (!_isResizing) {
      if (_widthNotifier.value != settings.aiSidebarWidth) {
        _widthNotifier.value = settings.aiSidebarWidth;
      }
    }
    _customFontSize = settings.aiSidebarFontSize;
    if (!widget.isOpen && oldWidget.isOpen) {
      if (_isModelMenuOpen || _isScopeMenuOpen) {
        setState(() {
          _isModelMenuOpen = false;
          _isScopeMenuOpen = false;
        });
      }
      promptInputKey.currentState?.unfocus();
    }
    if (widget.isOpen && !oldWidget.isOpen) {
      _keepMounted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.isOpen) return;
        promptInputKey.currentState?.focus();
        _scrollToNewResponse(animate: false);
      });
    }
    final currentLastContent = widget.messages.isNotEmpty ? widget.messages.last.content : '';
    if (widget.messages.length != _lastMessageCount) {
      final hasNew = widget.messages.length > _lastMessageCount;
      _lastMessageCount = widget.messages.length;
      _lastMessageContent = currentLastContent;
      final isUserMessage = widget.messages.isNotEmpty &&
          widget.messages.last.role == AiMessageRole.user;
      final wasAtBottom = !_scrollController.hasClients ||
          _scrollController.offset <= 60;
      if (hasNew && (wasAtBottom || isUserMessage)) {
        _shouldAutoRoll = true;
        _scrollToNewResponse();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _checkScrollPosition();
      });
    } else if (_shouldAutoRoll &&
        widget.isStreaming &&
        currentLastContent != _lastMessageContent) {
      _lastMessageContent = currentLastContent;
      _scrollToNewResponse(animate: false);
    } else if (_shouldAutoRoll && !widget.isStreaming && oldWidget.isStreaming) {
      _scrollToNewResponse();
      _shouldAutoRoll = false;
    }
  }

  /// Rola o chat suavemente para o final para acompanhar novas mensagens e o streaming da IA.
  void _scrollToNewResponse({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (_scrollController.offset <= 2.0) return;

      if (animate) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(0.0);
      }
    });
  }

  double _calculateSidebarWidth(BuildContext context, double userWidth) =>
      AiSidebar.calculateSidebarWidth(context, userWidth);

  Future<void> _confirmClearChat(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        final textPrimary = MoscaroTokens.textPrimary;
        final textSecondary = MoscaroTokens.textSecondary;
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SvgIcon(
                        name: 'trash',
                        color: Colors.redAccent.shade200,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Limpar conversa?',
                          style: TextStyle(
                            color: textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Todas as mensagens deste chat serão removidas.',
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(dialogCtx).pop(false),
                        child: Text(
                          'Cancelar',
                          style: TextStyle(color: textSecondary, fontSize: 13),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () => Navigator.of(dialogCtx).pop(true),
                        style: TextButton.styleFrom(
                          backgroundColor: Colors.redAccent.withValues(alpha: 0.16),
                          foregroundColor: Colors.redAccent.shade200,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text(
                          'Limpar',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ).moscaroV2(
              borderRadius: 18.0,
              enableBlur: true,
              padding: EdgeInsets.zero,
            ),
          ),
        );
      },
    );
    if (confirmed == true) {
      widget.onClearChat();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: _widthNotifier,
      builder: (context, userWidth, _) {
        final media = MediaQuery.sizeOf(context);
        final isMobile = media.width < 600 || media.height < 600;
        final effectiveWidth = _calculateSidebarWidth(context, userWidth);
        final padding = MediaQuery.paddingOf(context);
        final viewInsets = MediaQuery.viewInsetsOf(context);
        final rightMargin = (isMobile ? 12.0 : 24.0) + padding.right;
        final topMargin = MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
            ? math.max(12.0, padding.top + 6.0)
            : (isMobile ? 14.0 : 48.0);
        final bottomMargin = (isMobile ? 14.0 : 24.0) +
            viewInsets.bottom +
            (isMobile && viewInsets.bottom == 0 ? padding.bottom : 0.0);

        return AnimatedPositioned(
          duration: _isResizing ? Duration.zero : const Duration(milliseconds: 260),
          curve: Curves.easeInOutCubic,
          right: widget.isOpen ? rightMargin : -(effectiveWidth + 60.0),
          top: topMargin,
          bottom: bottomMargin,
          onEnd: () {
            if (!widget.isOpen && mounted && _keepMounted) {
              setState(() => _keepMounted = false);
            }
          },
          child: (!widget.isOpen && !_keepMounted)
              ? const SizedBox.shrink()
              : IgnorePointer(
                  ignoring: !widget.isOpen,
                  child: RepaintBoundary(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([
                        MoscaroThemeController.instance,
                        SettingsService.instance,
                      ]),
                      builder: (context, _) {
                        return _buildSidebarContainer(effectiveWidth, isMobile: isMobile);
                      },
                    ),
                  ),
                ),
        );
      },
    );
  }

  Widget _buildSidebarContainer(double currentWidth, {bool isMobile = false}) {
    final settings = SettingsService.instance.settings;
    final currentFontSize = _customFontSize ?? settings.aiSidebarFontSize;
    final availableModels = AiServiceBridge.instance.getAvailableModels(settings);
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final textPrimary = MoscaroTokens.textPrimary;
    final textSecondary = MoscaroTokens.textSecondary;
    final isExpanded = currentWidth >= 620.0;

    final lastUserIndex = widget.messages.lastIndexWhere((m) => m.role == AiMessageRole.user);
    final anchorIndex = lastUserIndex >= 0 ? lastUserIndex : widget.messages.length - 1;

    return SizedBox(
      width: currentWidth,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          // Camada 0 (Isolada em RepaintBoundary próprio): Fundo Moscaro Glass/Blur
          // Fica ATRÁS como irmão (não pai) do ListView — rolar o chat NÃO recalcula o BackdropFilter/LiquidGlass!
          Positioned.fill(
            child: RepaintBoundary(
              child: const SizedBox.expand().moscaroV2(
                borderRadius: MoscaroTokens.radiusPanel,
                enableBlur: true,
                padding: EdgeInsets.zero,
              ),
            ),
          ),
          // Camada 1: Conteúdo interativo da Sidebar sobre o vidro
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Stack(
                fit: StackFit.expand,
                children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Header com Titulo e Acoes Rapidas (Anti-overflow Responsivo)
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SvgIcon(assetName: 'ai', color: accent, size: 19),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  currentWidth < 410 ? 'Assistente IA' : 'Assistente STEM IA',
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: textPrimary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14.5,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Seletor de Tamanho de Fonte Moscaro v2
                            _buildFontSizePill(
                              settings: settings,
                              currentFontSize: currentFontSize,
                              accent: accent,
                              textSecondary: textSecondary,
                            ),
                            const SizedBox(width: 4),

                            // Botao Alternar Modo Expandido / Padrao
                            if (!isMobile) ...[
                              IconButton(
                                tooltip: isExpanded ? 'Modo Padrao (480px)' : 'Modo Estudo Amplo (700px)',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                icon: SvgIcon(
                                  name: isExpanded ? 'layout' : 'maximize',
                                  color: isExpanded ? accent : textSecondary,
                                  size: 15,
                                ),
                                onPressed: () {
                                  final targetWidth = isExpanded ? 480.0 : 700.0;
                                  _widthNotifier.value = targetWidth;
                                  widget.onWidthChanged?.call(targetWidth);
                                  SettingsService.instance.updateSettings(settings.copyWith(aiSidebarWidth: targetWidth));
                                },
                              ),
                              const SizedBox(width: 4),
                            ],

                            if (widget.messages.isNotEmpty)
                              IconButton(
                                tooltip: 'Limpar Conversa',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                icon: SvgIcon(name: 'trash', color: textSecondary, size: 17),
                                onPressed: () => _confirmClearChat(context),
                              ),
                            IconButton(
                              tooltip: 'Fechar',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                              icon: SvgIcon(name: 'close', color: textSecondary, size: 17),
                              onPressed: widget.onClose,
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

              // 2. Barra de Seletores (Modelo Ativo + Grau de Consciência)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    AiModelSelectorPill(
                      selectedModel: widget.activeModel,
                      isOpen: _isModelMenuOpen,
                      onToggle: () {
                        setState(() {
                          _isModelMenuOpen = !_isModelMenuOpen;
                          if (_isModelMenuOpen) _isScopeMenuOpen = false;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    AiScopeSelectorPill(
                      selectedScope: widget.activeScope,
                      isOpen: _isScopeMenuOpen,
                      onToggle: () {
                        setState(() {
                          _isScopeMenuOpen = !_isScopeMenuOpen;
                          if (_isScopeMenuOpen) _isModelMenuOpen = false;
                        });
                      },
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 10),
              const Divider(height: 1, color: Colors.white10),
              const SizedBox(height: 8),

              // 3. Lista de Mensagens do Chat com RepaintBoundary, Seleção Nativa de Texto e HUD Scroll-to-Bottom
              Expanded(
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    Positioned.fill(
                      child: widget.messages.isEmpty
                          ? _buildEmptyState(accent)
                          : RepaintBoundary(
                              child: MoscaroSleekScrollbar(
                                controller: _scrollController,
                                child: NotificationListener<UserScrollNotification>(
                                  onNotification: (notification) {
                                    if (notification.direction != ScrollDirection.idle) {
                                      _shouldAutoRoll = false;
                                    }
                                    return false;
                                  },
                                  child: ListView.builder(
                                    controller: _scrollController,
                                    reverse: true,
                                    addAutomaticKeepAlives: false,
                                    cacheExtent: 600.0,
                                    addRepaintBoundaries: true,
                                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                                    itemCount: widget.messages.length,
                                    itemBuilder: (context, index) {
                                      final msgIndex = widget.messages.length - 1 - index;
                                      final msg = widget.messages[msgIndex];
                                      final isAnchor = msgIndex == anchorIndex;
                                      return KeyedSubtree(
                                        key: isAnchor ? _latestResponseKey : ValueKey(msg.id),
                                        child: AiMessageBubbleView(
                                          message: msg,
                                          fontSize: currentFontSize,
                                          onInsertIntoCanvas: widget.onInsertIntoCanvas,
                                          onInsertMediaIntoCanvas: widget.onInsertMediaIntoCanvas,
                                          onFollowUpPrompt: (prompt) => widget.onSubmitPrompt(prompt, const []),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                    ),

                    // Botao Flutuante Moscaro v2 Scroll-to-Bottom
                    Positioned(
                      bottom: 8,
                      left: 0,
                      right: 0,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _showScrollToBottomNotifier,
                        builder: (context, showScroll, _) {
                          if (!showScroll) return const SizedBox.shrink();
                          return Center(
                            child: _MoscaroScrollToBottomButton(
                              accent: accent,
                              onTap: () {
                                if (widget.isStreaming) {
                                  _shouldAutoRoll = true;
                                }
                                if (mounted && _scrollController.hasClients) {
                                  // ListView usa reverse: true -> 0.0 é o final (mensagens mais recentes)
                                  _scrollController.animateTo(
                                    0.0,
                                    duration: const Duration(milliseconds: 280),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 8),

              // 4. Caixa de Entrada de Prompt com Anexos e Menções @notas
              PromptInputBox(
                key: promptInputKey,
                isActive: widget.isOpen,
                onSelectCanvasArea: widget.onSelectCanvasArea,
                availableNoteTitles: widget.availableNoteTitles,
                onSubmit: (prompt, attachedImages) {
                  setState(() {
                    _isModelMenuOpen = false;
                    _isScopeMenuOpen = false;
                  });
                  widget.onSubmitPrompt(prompt, attachedImages);
                },
                width: currentWidth - 36,
              ),
            ],
          ),

          // Barreira transparente para fechar os menus suspensos ao clicar fora
          if (_isModelMenuOpen || _isScopeMenuOpen)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  setState(() {
                    _isModelMenuOpen = false;
                    _isScopeMenuOpen = false;
                  });
                },
              ),
            ),

          // Gavetas sobrepostas ao chat (Moscaro Glassmorphism com Animação Fluida)
          Positioned(
            top: 92,
            left: 0,
            right: 0,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              reverseDuration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, -0.06),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                );
              },
              child: _isModelMenuOpen
                  ? KeyedSubtree(
                      key: const ValueKey('model_menu'),
                      child: _buildModelDropdownInline(availableModels, theme, accent),
                    )
                  : (_isScopeMenuOpen
                      ? KeyedSubtree(
                          key: const ValueKey('scope_menu'),
                          child: _buildScopeDropdownInline(theme, accent),
                        )
                      : const SizedBox.shrink(key: ValueKey('empty_menu'))),
            ),
          ),
                ],
              ),
            ),
          ),

    // 2. Alca Arrastavel na Borda Externa Esquerda da Sidebar
    if (!isMobile)
      Positioned(
        left: -7,
      top: 0,
      bottom: 0,
      width: 14,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) {
            _dragStartGlobalX = details.globalPosition.dx;
            _dragStartWidth = currentWidth;
            setState(() => _isResizing = true);
            widget.onResizingChanged?.call(true);
          },
          onHorizontalDragUpdate: (details) {
            final now = DateTime.now().millisecondsSinceEpoch;
            if (now - _lastResizeTime < 16) return;
            final double deltaX = _dragStartGlobalX - details.globalPosition.dx;
            final double newW = (_dragStartWidth + deltaX).clamp(380.0, 840.0);
            if ((newW - _widthNotifier.value).abs() >= 1.5) {
              _lastResizeTime = now;
              _widthNotifier.value = newW;
              widget.onWidthChanged?.call(newW);
            }
          },
          onHorizontalDragEnd: (_) {
            setState(() => _isResizing = false);
            widget.onResizingChanged?.call(false);
            SettingsService.instance.updateSettings(
              SettingsService.instance.settings.copyWith(aiSidebarWidth: _widthNotifier.value),
            );
          },
          onHorizontalDragCancel: () {
            setState(() => _isResizing = false);
            widget.onResizingChanged?.call(false);
          },
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: _isResizing ? 4.0 : 2.5,
              height: _isResizing ? 64 : 48,
              decoration: BoxDecoration(
                color: _isResizing ? accent : accent.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(4),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: _isResizing ? 0.55 : 0.2),
                    blurRadius: _isResizing ? 10 : 4,
                    spreadRadius: _isResizing ? 1 : 0,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  ],
),
);
}

  /// Seletor segmentado Moscaro v2 para ajuste dinamico do tamanho da fonte da IA
  Widget _buildFontSizePill({
    required AppSettingsState settings,
    required double currentFontSize,
    required Color accent,
    required Color textSecondary,
  }) {
    final bool canDecrement = currentFontSize > 12.0;
    final bool canIncrement = currentFontSize < 20.0;

    return Container(
      height: 30,
      decoration: BoxDecoration(
        color: MoscaroTokens.glassTint,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: MoscaroTokens.borderSubtle, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Micro-botao Diminuir (-)
            Tooltip(
              message: 'Diminuir fonte (${currentFontSize.round() - 1}pt)',
              child: InkWell(
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(20)),
                onTap: canDecrement
                    ? () {
                        final newSize = (currentFontSize - 1.0).clamp(12.0, 20.0);
                        setState(() => _customFontSize = newSize);
                        SettingsService.instance.updateSettings(
                          settings.copyWith(aiSidebarFontSize: newSize),
                        );
                      }
                    : null,
                child: SizedBox(
                  width: 26,
                  height: 30,
                  child: Center(
                    child: Text(
                      '-',
                      style: TextStyle(
                        color: canDecrement ? textSecondary : textSecondary.withValues(alpha: 0.3),
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Badge central com indicador de tamanho e ponto de acento do tema ativo
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${currentFontSize.round()}pt',
                    style: TextStyle(
                      color: accent,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            ),

            // Micro-botao Aumentar (+)
            Tooltip(
              message: 'Aumentar fonte (${currentFontSize.round() + 1}pt)',
              child: InkWell(
                borderRadius: const BorderRadius.horizontal(right: Radius.circular(20)),
                onTap: canIncrement
                    ? () {
                        final newSize = (currentFontSize + 1.0).clamp(12.0, 20.0);
                        setState(() => _customFontSize = newSize);
                        SettingsService.instance.updateSettings(
                          settings.copyWith(aiSidebarFontSize: newSize),
                        );
                      }
                    : null,
                child: SizedBox(
                  width: 26,
                  height: 30,
                  child: Center(
                    child: Text(
                      '+',
                      style: TextStyle(
                        color: canIncrement ? textSecondary : textSecondary.withValues(alpha: 0.3),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModelDropdownInline(
    List<AiModelDefinition> availableModels,
    dynamic theme,
    Color accent,
  ) {
    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 380),
        child: MoscaroSleekScrollbar(
          controller: _modelListScrollController,
          child: SingleChildScrollView(
            controller: _modelListScrollController,
            physics: const BouncingScrollPhysics(),
            child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (availableModels.isEmpty) ...[
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Nenhuma chave de IA configurada',
                style: TextStyle(color: MoscaroTokens.textSecondary, fontSize: 12),
              ),
            ),
          ] else ...[
            ...availableModels.map((m) {
              final isSelected = m.id == widget.activeModel.id;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  widget.onSelectModel(m);
                  // Feedback visual imediato antes de fechar suavemente
                  await Future.delayed(const Duration(milliseconds: 140));
                  if (mounted) {
                    setState(() {
                      _isModelMenuOpen = false;
                    });
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  margin: const EdgeInsets.symmetric(vertical: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: isSelected ? accent.withValues(alpha: 0.22) : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected ? accent.withValues(alpha: 0.6) : Colors.transparent,
                      width: 1.2,
                    ),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.2),
                              blurRadius: 10,
                              spreadRadius: -2,
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isSelected ? accent : Colors.transparent,
                          border: Border.all(
                            color: isSelected ? accent : Colors.white30,
                            width: 1.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              m.displayName,
                              style: TextStyle(
                                color: isSelected ? Colors.white : MoscaroTokens.textPrimary,
                                fontSize: 12.5,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                              ),
                            ),
                            Text(
                              m.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: MoscaroTokens.textSecondary.withValues(alpha: 0.8), fontSize: 10.5),
                            ),
                          ],
                        ),
                      ),
                      if (m.badge.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: accent.withValues(alpha: 0.4), width: 0.8),
                          ),
                          child: Text(
                            m.badge,
                            style: TextStyle(
                              color: accent,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                      if (isSelected) ...[
                        const SizedBox(width: 6),
                        SvgIcon(name: 'check', color: accent, size: 16),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ],
          const Divider(height: 12, color: Colors.white10),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() {
                _isModelMenuOpen = false;
              });
              widget.onOpenSettings();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  SvgIcon(assetName: 'settings', color: accent, size: 14),
                  const SizedBox(width: 8),
                  const Text(
                    'Configurar Chaves de API...',
                    style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
          ),
        ),
      ),
    ).moscaroV2(
      borderRadius: 16,
      padding: const EdgeInsets.all(8),
      borderColor: accent.withValues(alpha: 0.5),
      borderWidth: 1.2,
    );
  }

  Widget _buildScopeDropdownInline(
    dynamic theme,
    Color accent,
  ) {
    final scopes = [
      (
        AiScopeType.activeNote,
        'Nota Ativa',
        'Envia apenas os cards e blocos do canvas aberto',
        'grid',
      ),
      (
        AiScopeType.currentNotebook,
        'Caderno Atual',
        'Lê todas as notas e páginas do caderno selecionado',
        'brush',
      ),
      (
        AiScopeType.allNotes,
        'Todas as Notas',
        'Visão global do workspace completo de estudos',
        'palette',
      ),
    ];

    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 380),
        child: MoscaroSleekScrollbar(
          controller: _modelListScrollController,
          child: SingleChildScrollView(
            controller: _modelListScrollController,
            physics: const BouncingScrollPhysics(),
            child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: scopes.map((item) {
          final isSelected = item.$1 == widget.activeScope;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              widget.onSelectScope(item.$1);
              // Feedback visual imediato antes de fechar suavemente
              await Future.delayed(const Duration(milliseconds: 140));
              if (mounted) {
                setState(() {
                  _isScopeMenuOpen = false;
                });
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.symmetric(vertical: 2),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected ? accent.withValues(alpha: 0.22) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected ? accent.withValues(alpha: 0.6) : Colors.transparent,
                  width: 1.2,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.2),
                          blurRadius: 10,
                          spreadRadius: -2,
                        ),
                      ]
                    : null,
              ),
              child: Row(
                children: [
                  SvgIcon(
                    assetName: item.$4,
                    color: isSelected ? accent : Colors.white38,
                    size: 14,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.$2,
                          style: TextStyle(
                            color: isSelected ? Colors.white : MoscaroTokens.textPrimary,
                            fontSize: 12.5,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                          ),
                        ),
                        Text(
                          item.$3,
                          style: TextStyle(color: MoscaroTokens.textSecondary.withValues(alpha: 0.8), fontSize: 10.5),
                        ),
                      ],
                    ),
                  ),
                  if (isSelected) ...[
                    const SizedBox(width: 6),
                    SvgIcon(name: 'check', color: accent, size: 16),
                  ],
                ],
              ),
            ),
          );
        }).toList(),
      ),
          ),
        ),
      ),
    ).moscaroV2(
      borderRadius: 16,
      padding: const EdgeInsets.all(8),
      borderColor: accent.withValues(alpha: 0.5),
      borderWidth: 1.2,
    );
  }

  Widget _buildEmptyState(Color accent) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: 0.1),
                border: Border.all(color: accent.withValues(alpha: 0.25)),
              ),
              child: Center(
                child: SvgIcon(assetName: 'ai', color: accent, size: 26),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Como posso ajudar no seu estudo?',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Faça perguntas de matemática, deduções físicas ou arraste respostas direto para o canvas.',
              textAlign: TextAlign.center,
              style: TextStyle(color: MoscaroTokens.textSecondary, fontSize: 11, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }
}

/// Botão flutuante animado com estética Moscaro v2 para rolagem ao fim do chat
class _MoscaroScrollToBottomButton extends StatefulWidget {
  final Color accent;
  final VoidCallback onTap;

  const _MoscaroScrollToBottomButton({
    required this.accent,
    required this.onTap,
  });

  @override
  State<_MoscaroScrollToBottomButton> createState() => _MoscaroScrollToBottomButtonState();
}

class _MoscaroScrollToBottomButtonState extends State<_MoscaroScrollToBottomButton> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    final isLight = MoscaroTokens.isLight;

    final bgColor = isLight
        ? (_isHovered ? Colors.white.withValues(alpha: 0.96) : Colors.white.withValues(alpha: 0.85))
        : (_isHovered
            ? Color.alphaBlend(accent.withValues(alpha: 0.22), MoscaroTokens.backgroundSurface.withValues(alpha: 0.92))
            : Color.alphaBlend(accent.withValues(alpha: 0.12), MoscaroTokens.backgroundSurface.withValues(alpha: 0.85)));

    final borderColor = _isHovered
        ? accent.withValues(alpha: 0.75)
        : accent.withValues(alpha: 0.40);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() {
        _isHovered = false;
        _isPressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) {
          setState(() => _isPressed = false);
          widget.onTap();
        },
        onTapCancel: () => setState(() => _isPressed = false),
        child: AnimatedScale(
          scale: _isPressed ? 0.92 : (_isHovered ? 1.08 : 1.0),
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: Tooltip(
            message: 'Rolar para o fim',
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: bgColor,
                border: Border.all(color: borderColor, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: _isHovered ? 0.35 : 0.18),
                    blurRadius: _isHovered ? 12 : 8,
                    spreadRadius: _isHovered ? 1.5 : 0.5,
                  ),
                  const BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Center(
                child: SvgIcon(
                  assetName: 'chevron_down',
                  color: accent,
                  size: 16,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ScrollController com coalescência por VSync para mouses com roda de rolagem infinita (Free-Spin).
/// Agrupa dezenas de `WM_MOUSEWHEEL` recebidos dentro do mesmo frame de 16ms em 1 único `pointerScroll`.
class _CoalescedWheelScrollController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _CoalescedWheelScrollPosition(
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
    );
  }
}

class _CoalescedWheelScrollPosition extends ScrollPositionWithSingleContext {
  _CoalescedWheelScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  double _pendingWheelDelta = 0.0;
  bool _flushScheduled = false;

  @override
  void pointerScroll(double delta) {
    if (delta == 0.0) return;
    _pendingWheelDelta += delta;
    if (_flushScheduled) return;
    _flushScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _flushScheduled = false;
      final totalDelta = _pendingWheelDelta;
      _pendingWheelDelta = 0.0;
      if (totalDelta == 0.0 || !hasPixels) return;
      super.pointerScroll(totalDelta);
    });
  }
}

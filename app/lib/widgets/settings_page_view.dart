import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'settings_models.dart';
import 'settings_slider_tile.dart';
import 'settings_toggle_tile.dart';
import 'settings_shortcuts_view.dart';
import 'settings_sandbox_card.dart';
import 'settings_theme_view.dart';
import 'ai_provider_help_button.dart';
import '../models/ai_rag_settings.dart';
import '../services/ai/ai_rag_index_service.dart';
import '../services/settings_service.dart';
import '../theme/moscaro_theme_controller.dart';
import '../services/workspace_storage_service.dart';
import '../services/windows_file_dialog_service.dart';
import '../services/custom_font_manager.dart';
import '../services/screen_wakelock_service.dart';
import 'svg_icon.dart';
import 'sync/settings_sync_view.dart';

/// Visualizador Principal da Página de Configurações no Canvas (Moscaro v2 Pro Max).
/// Transforma o canvas inteiro em uma superfície limpa de Vidro Líquido Moscaro (sem pautas ou grade).
class SettingsPageView extends StatefulWidget {
  final SettingsCategory activeCategory;
  final AppSettingsState settings;
  final ValueChanged<AppSettingsState> onUpdateSettings;
  final VoidCallback onResetCategory;

  const SettingsPageView({
    super.key,
    required this.activeCategory,
    required this.settings,
    required this.onUpdateSettings,
    required this.onResetCategory,
  });

  @override
  State<SettingsPageView> createState() => _SettingsPageViewState();
}

class _SettingsPageViewState extends State<SettingsPageView> {
  final ScrollController _scrollController = ScrollController();
  bool _isResetHovered = false;
  bool _isApiKeyObscured = true;
  bool _isOpenAiKeyObscured = true;
  bool _isClaudeKeyObscured = true;

  late final TextEditingController _geminiController;
  late final TextEditingController _openAiController;
  late final TextEditingController _claudeController;
  late final TextEditingController _ollamaController;

  @override
  void initState() {
    super.initState();
    _geminiController = TextEditingController(text: widget.settings.geminiApiKey);
    _openAiController = TextEditingController(text: widget.settings.openAiApiKey);
    _claudeController = TextEditingController(text: widget.settings.claudeApiKey);
    _ollamaController = TextEditingController(text: widget.settings.ollamaEndpointUrl);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _geminiController.dispose();
    _openAiController.dispose();
    _claudeController.dispose();
    _ollamaController.dispose();
    super.dispose();
  }

  String _getCategorySubtitle() {
    switch (widget.activeCategory) {
      case SettingsCategory.themes:
        return 'Escolha um tema oficial STEM ou personalize as cores e texturas do Canvas.';
      case SettingsCategory.visual:
        return 'Personalize os efeitos de vidro líquido, desfoque e indicadores do conNotes.';
      case SettingsCategory.canvas:
        return 'Configure o comportamento da matriz STEM, espaçamento e glow reativo.';
      case SettingsCategory.pen:
        return 'Ajuste a estabilização de traço, pressão da Stylus e tempo de reconhecimento.';
      case SettingsCategory.measurement:
        return 'Defina a atração magnética e as travas angulares da Régua e Transferidor.';
      case SettingsCategory.shortcuts:
        return 'Consulte os atalhos de teclado e modificadores rápidos de produtividade.';
      case SettingsCategory.ai:
        return 'Conecte sua chave de API para resolução de equações LaTeX e gráficos no canvas.';
      case SettingsCategory.sync:
        return 'Sincronização descentralizada ponto a ponto e gerenciamento de dispositivos da família.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final isLight = MoscaroTokens.isLight;

        return ColoredBox(
          color: isLight
              ? const Color(0xF5F8FAFC)
              : theme.backgroundDeep.withValues(alpha: 0.94),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 30.0, sigmaY: 30.0),
            child: SizedBox(
              width: double.infinity,
              height: double.infinity,
              child: Scrollbar(
                controller: _scrollController,
                child: SingleChildScrollView(
                  controller: _scrollController,
                  padding: const EdgeInsets.only(top: 86, bottom: 32),
              child: Align(
                alignment: Alignment.topCenter,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 860),
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                    // Barra Superior Discreta de Subtítulo e Reset
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            _getCategorySubtitle(),
                            style: TextStyle(
                              color: MoscaroTokens.textSecondary,
                              fontSize: 13,
                              letterSpacing: 0.1,
                            ),
                          ),
                        ),
                        if (widget.activeCategory != SettingsCategory.sync &&
                            widget.activeCategory != SettingsCategory.shortcuts) ...[
                          const SizedBox(width: 16),
                          MouseRegion(
                            onEnter: (_) => setState(() => _isResetHovered = true),
                            onExit: (_) => setState(() => _isResetHovered = false),
                            child: GestureDetector(
                              onTap: widget.onResetCategory,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: _isResetHovered
                                      ? (MoscaroTokens.isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.12))
                                      : (MoscaroTokens.isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05)),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: _isResetHovered
                                        ? MoscaroTokens.auroraBlue.withValues(alpha: 0.5)
                                        : (MoscaroTokens.isLight ? Colors.black12 : Colors.white12),
                                    width: 1.0,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.refresh_rounded,
                                      size: 13,
                                      color: _isResetHovered ? MoscaroTokens.auroraBlue : MoscaroTokens.textSecondary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Restaurar Padrões',
                                      style: TextStyle(
                                        color: _isResetHovered ? MoscaroTokens.auroraBlue : MoscaroTokens.textSecondary,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Conteúdo Dinâmico da Categoria Ativa (Transição suave sem fantasmas)
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 160),
                      switchInCurve: Curves.easeOutQuad,
                      switchOutCurve: Curves.easeInQuad,
                      layoutBuilder: (currentChild, previousChildren) {
                        return currentChild ?? const SizedBox.shrink();
                      },
                      transitionBuilder: (child, animation) {
                        // Não usar FadeTransition (OpacityLayer) sobre cards LiquidGlass:
                        // no Impeller, OpacityLayer quebra o backdrop durante a troca de aba.
                        return ScaleTransition(
                          scale: Tween<double>(begin: 0.985, end: 1.0).animate(animation),
                          child: child,
                        );
                      },
                      child: KeyedSubtree(
                        key: ValueKey(widget.activeCategory),
                        child: _buildCategoryContent(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
},
);
  }

  Widget _buildCategoryContent() {
    switch (widget.activeCategory) {
      case SettingsCategory.themes:
        return SettingsThemeView(
          onThemeChanged: () {
            final c = MoscaroThemeController.instance;
            widget.onUpdateSettings(widget.settings.copyWith(
              activeThemeId: c.activeThemeId,
              customBgMode: c.backgroundMode.id,
              customBgColorHex: '#${c.customSolidColor.toARGB32().toRadixString(16).padLeft(8, '0')}',
              customGradStartHex: '#${c.customGradientStart.toARGB32().toRadixString(16).padLeft(8, '0')}',
              customGradEndHex: '#${c.customGradientEnd.toARGB32().toRadixString(16).padLeft(8, '0')}',
              customTextureType: c.textureType.id,
              customImagePath: c.customImagePath,
              customImageOpacity: c.customImageOpacity,
              customThemes: c.customThemes,
            ));
          },
        );
      case SettingsCategory.visual:
        return _buildVisualSettings();
      case SettingsCategory.canvas:
        return _buildCanvasSettings();
      case SettingsCategory.pen:
        return _buildPenSettings();
      case SettingsCategory.measurement:
        return _buildMeasurementSettings();
      case SettingsCategory.shortcuts:
        return const SettingsShortcutsView();
      case SettingsCategory.ai:
        return _buildAiSettings();
      case SettingsCategory.sync:
        return const SettingsSyncView();
    }
  }

  Widget _buildVisualSettings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      key: const ValueKey('visual_settings'),
      children: [
        _buildStartupBehaviorTile(context),
        _buildWorkspaceDirectoryTile(context),
        _buildCustomFontsTile(context),
        SettingsSliderTile(
          title: 'Intensidade do Blur (Vidro Líquido)',
          description: 'Define o desfoque de fundo dos menus, painéis e ferramentas de todo o app.',
          value: widget.settings.blurSigma,
          min: 10.0,
          max: 50.0,
          divisions: 8,
          formatValue: (val) => '${val.round()} px',
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(blurSigma: val)),
        ),
        ListenableBuilder(
          listenable: MoscaroThemeController.instance,
          builder: (context, _) {
            final activeTheme = MoscaroThemeController.instance.currentTheme;
            return SettingsToggleTile(
              title: 'Estilo Liquid Glass (Refração GPU)',
              description: 'Alterna entre Frosted Glass (blur clássico) e Liquid Glass com refração de lente via shader no tema ativo.',
              value: activeTheme.enableLiquidGlass,
              onChanged: (val) {
                MoscaroThemeController.instance.setActiveThemeLiquidGlass(val);
              },
            );
          },
        ),
        SettingsToggleTile(
          title: 'Bordas Aurora Dinâmicas',
          description: 'Habilita o efeito de brilho gradiente animado nas bordas de foco.',
          value: widget.settings.enableAuroraBorders,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableAuroraBorders: val)),
        ),
        SettingsToggleTile(
          title: 'Exibir Telemetria & FPS no HUD',
          description: 'Mostra indicador de taxa de quadros e taxa de amostragem no topo da tela.',
          value: widget.settings.showTelemetryHud,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(showTelemetryHud: val)),
        ),
        SettingsToggleTile(
          title: 'Renderizador Nativo (Wgpu GPU)',
          description: 'Habilita o backend de alta performance Rust/Wgpu para renderização na GPU (se desativado, usa o Flutter Impeller padrão).',
          value: widget.settings.enableNativeRendering,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableNativeRendering: val)),
        ),
        _buildDefaultBackgroundTile(context),
      ],
    );
  }

  Widget _buildDefaultBackgroundTile(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final textPrimary = MoscaroTokens.textPrimary;
    final textSecondary = MoscaroTokens.textSecondary;
    final theme = MoscaroThemeController.instance.currentTheme;
    final themeAccent = theme.accentPrimary;
    final currentBg = widget.settings.defaultBackgroundType;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: MoscaroTokens.blurSigma,
            sigmaY: MoscaroTokens.blurSigma,
          ),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isLight ? Colors.white.withValues(alpha: 0.6) : theme.backgroundSurface.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.08),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SvgIcon(name: 'grid', size: 20, color: themeAccent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pauta Padrão ao Criar Nota',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Define o tipo de fundo inicial de toda nova nota criada.',
                            style: TextStyle(color: textSecondary, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _buildStartupOption(
                        title: 'Dot Grid',
                        subtitle: 'Pontilhado',
                        isSelected: currentBg == 'dotGrid',
                        icon: 'grid',
                        onTap: () => widget.onUpdateSettings(
                          widget.settings.copyWith(defaultBackgroundType: 'dotGrid'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildStartupOption(
                        title: 'Pautado',
                        subtitle: 'Linhas',
                        isSelected: currentBg == 'ruled',
                        icon: 'menu',
                        onTap: () => widget.onUpdateSettings(
                          widget.settings.copyWith(defaultBackgroundType: 'ruled'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildStartupOption(
                        title: 'Em Branco',
                        subtitle: 'Limpo',
                        isSelected: currentBg == 'blank',
                        icon: 'square',
                        onTap: () => widget.onUpdateSettings(
                          widget.settings.copyWith(defaultBackgroundType: 'blank'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStartupBehaviorTile(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final textPrimary = MoscaroTokens.textPrimary;
    final textSecondary = MoscaroTokens.textSecondary;
    final theme = MoscaroThemeController.instance.currentTheme;
    final themeAccent = theme.accentPrimary;
    final currentBehavior = widget.settings.startupBehavior;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: MoscaroTokens.blurSigma,
            sigmaY: MoscaroTokens.blurSigma,
          ),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isLight ? Colors.white.withValues(alpha: 0.6) : theme.backgroundSurface.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.08),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SvgIcon(
                      name: 'restore',
                      size: 20,
                      color: themeAccent,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Comportamento ao Inicializar',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Escolha o que exibir ao abrir o conNotes.',
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _buildStartupOption(
                        title: 'Reabrir última nota editada',
                        subtitle: 'Restaura a nota ativa, abas e viewport',
                        isSelected: currentBehavior == AppStartupBehavior.lastOpenedNote,
                        icon: 'restore',
                        onTap: () {
                          widget.onUpdateSettings(
                            widget.settings.copyWith(startupBehavior: AppStartupBehavior.lastOpenedNote),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildStartupOption(
                        title: 'Página Inicial (Home)',
                        subtitle: 'Inicia na galeria de cadernos e notas',
                        isSelected: currentBehavior == AppStartupBehavior.homePage,
                        icon: 'book',
                        onTap: () {
                          widget.onUpdateSettings(
                            widget.settings.copyWith(startupBehavior: AppStartupBehavior.homePage),
                          );
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: themeAccent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: SvgIcon(
                        name: 'cas_math',
                        color: themeAccent,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Separador Decimal (CAS & Planilhas)',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Define se números decimais usam vírgula (0,x) ou ponto (0.x).',
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _buildStartupOption(
                        title: '0,x (Vírgula — Padrão BR)',
                        subtitle: 'Ponto entre dígitos é tratado como multiplicação',
                        isSelected: widget.settings.decimalSeparator == DecimalSeparatorMode.comma,
                        icon: 'check',
                        onTap: () {
                          widget.onUpdateSettings(
                            widget.settings.copyWith(decimalSeparator: DecimalSeparatorMode.comma),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildStartupOption(
                        title: '0.x (Ponto — Internacional)',
                        subtitle: 'Ponto simples é decimal; cadeias viram multiplicação',
                        isSelected: widget.settings.decimalSeparator == DecimalSeparatorMode.dot,
                        icon: 'check',
                        onTap: () {
                          widget.onUpdateSettings(
                            widget.settings.copyWith(decimalSeparator: DecimalSeparatorMode.dot),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildStartupOption({
    required String title,
    required String subtitle,
    required bool isSelected,
    required String icon,
    required VoidCallback onTap,
  }) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final textPrimary = MoscaroTokens.textPrimary;
    final textSecondary = MoscaroTokens.textSecondary;
    final isLight = MoscaroTokens.isLight;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? accent.withValues(alpha: isLight ? 0.15 : 0.2)
                : (isLight ? Colors.black.withValues(alpha: 0.03) : Colors.white.withValues(alpha: 0.03)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected
                  ? accent.withValues(alpha: 0.8)
                  : (isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.08)),
              width: isSelected ? 1.5 : 1.0,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.15),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    )
                  ]
                : null,
          ),
          child: Row(
            children: [
              SvgIcon(
                name: icon,
                size: 16,
                color: isSelected ? accent : textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: isSelected ? textPrimary : textSecondary,
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: textSecondary.withValues(alpha: 0.7),
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (isSelected)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWorkspaceDirectoryTile(BuildContext context) {
    final currentPath = widget.settings.workspaceDirectoryPath ?? WorkspaceStorageService.instance.workspacePath;
    final isLight = MoscaroTokens.isLight;
    final textPrimary = MoscaroTokens.textPrimary;
    final textSecondary = MoscaroTokens.textSecondary;
    final theme = MoscaroThemeController.instance.currentTheme;
    final themeAccent = theme.accentPrimary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: MoscaroTokens.blurSigma,
            sigmaY: MoscaroTokens.blurSigma,
          ),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isLight ? Colors.white.withValues(alpha: 0.6) : theme.backgroundSurface.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.08),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SvgIcon(
                      name: 'folder',
                      size: 20,
                      color: themeAccent,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Diretório dos Cadernos & Workspace',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Pasta padrão onde seus cadernos, disciplinas e notas .cncanvas são salvos automaticamente.',
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      onPressed: () => _handlePickWorkspaceFolder(context),
                      icon: const SvgIcon(name: 'folder', size: 14, color: Colors.white),
                      label: const Text('Alterar Pasta', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: themeAccent.withValues(alpha: 0.25),
                        foregroundColor: Colors.white,
                        side: BorderSide(color: themeAccent.withValues(alpha: 0.6), width: 1.2),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        elevation: 0,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isLight ? Colors.black.withValues(alpha: 0.04) : Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: themeAccent.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    currentPath.isNotEmpty ? currentPath : 'Padrão: Documentos/conNotes',
                    style: TextStyle(
                      color: themeAccent,
                      fontSize: 12,
                      fontFamily: 'monospace',
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCustomFontsTile(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final textPrimary = MoscaroTokens.textPrimary;
    final textSecondary = MoscaroTokens.textSecondary;
    final theme = MoscaroThemeController.instance.currentTheme;
    final themeAccent = theme.accentPrimary;
    final fontManager = CustomFontManager.instance;
    final textCtrl = TextEditingController();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: MoscaroTokens.blurSigma,
            sigmaY: MoscaroTokens.blurSigma,
          ),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isLight ? Colors.white.withValues(alpha: 0.6) : theme.backgroundSurface.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.08),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
          Row(
            children: [
              SvgIcon(name: 'typography', size: 20, color: themeAccent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tipografias & Fontes do Sistema',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Cadastre manualmente qualquer família tipográfica instalada em seu computador para usar nos cards.',
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Campo de Adição Rápida
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: textCtrl,
                  style: TextStyle(color: textPrimary, fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: 'Digite o nome exato da fonte (ex: Helvetica, Comic Sans, Cascadia Code)...',
                    hintStyle: TextStyle(color: textSecondary.withValues(alpha: 0.5), fontSize: 11.5),
                    filled: true,
                    fillColor: isLight ? Colors.black.withValues(alpha: 0.03) : Colors.white.withValues(alpha: 0.04),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: isLight ? Colors.black12 : Colors.white12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: themeAccent, width: 1.2),
                    ),
                  ),
                  onSubmitted: (val) {
                    if (val.trim().isNotEmpty) {
                      fontManager.addFont(val.trim());
                      textCtrl.clear();
                      setState(() {});
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: () {
                  if (textCtrl.text.trim().isNotEmpty) {
                    fontManager.addFont(textCtrl.text.trim());
                    textCtrl.clear();
                    setState(() {});
                  }
                },
                icon: const SvgIcon(name: 'add', size: 14, color: Colors.white),
                label: const Text('Adicionar Fonte', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: themeAccent.withValues(alpha: 0.25),
                  foregroundColor: Colors.white,
                  side: BorderSide(color: themeAccent.withValues(alpha: 0.6), width: 1.2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  elevation: 0,
                ),
              ),
            ],
          ),

          if (fontManager.userFonts.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: fontManager.userFonts.map((f) {
                return Chip(
                  backgroundColor: isLight ? Colors.black.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.08),
                  label: Text(f, style: TextStyle(color: textPrimary, fontSize: 11.5, fontFamily: f)),
                  deleteIcon: SvgIcon(name: 'close', size: 12, color: textSecondary),
                  onDeleted: () {
                    fontManager.removeFont(f);
                    setState(() {});
                  },
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: isLight ? Colors.black12 : Colors.white12),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    ),
  ),
),
);
  }

  Future<void> _handlePickWorkspaceFolder(BuildContext context) async {
    final selected = await WindowsFileDialogService.pickDirectory(
      dialogTitle: 'Selecionar Nova Pasta de Cadernos do conNotes',
    );
    if (selected == null || !context.mounted) return;

    final current = WorkspaceStorageService.instance.workspacePath;
    if (selected == current) return;

    final bool hasExistingNotes = WorkspaceStorageService.instance.notebooks.isNotEmpty ||
        WorkspaceStorageService.instance.rootNotes.isNotEmpty;

    if (hasExistingNotes) {
      final migrate = await showDialog<bool>(
        context: context,
        builder: (ctx) => _buildMigrationDialog(ctx, selected),
      );
      if (migrate == null) return;

      await WorkspaceStorageService.instance.changeWorkspaceDirectory(
        selected,
        migrateExistingFiles: migrate,
      );
    } else {
      await WorkspaceStorageService.instance.changeWorkspaceDirectory(
        selected,
        migrateExistingFiles: false,
      );
    }

    widget.onUpdateSettings(widget.settings.copyWith(
      workspaceDirectoryPath: selected,
    ));
  }

  Widget _buildMigrationDialog(BuildContext context, String newPath) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF0E121A).withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: MoscaroTokens.auroraBlue.withValues(alpha: 0.4), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.6),
              blurRadius: 30,
            ),
            BoxShadow(
              color: MoscaroTokens.auroraBlue.withValues(alpha: 0.15),
              blurRadius: 20,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SvgIcon(name: 'folder', size: 24, color: Color(0xFF00E1FF)),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Migração de Cadernos & Notas',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Você alterou o diretório padrão de salvamento dos seus cadernos. Como deseja proceder com suas notas e cadernos atuais?',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            // Opção 1: Mover Tudo
            InkWell(
              onTap: () => Navigator.of(context).pop(true),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: MoscaroTokens.auroraBlue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: MoscaroTokens.auroraBlue.withValues(alpha: 0.5)),
                ),
                child: const Row(
                  children: [
                    SvgIcon(name: 'layers', size: 20, color: Color(0xFF00E1FF)),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Mover Cadernos para a Nova Pasta (Recomendado)',
                            style: TextStyle(color: Color(0xFF00E1FF), fontWeight: FontWeight.bold, fontSize: 12.5),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Copia todos os cadernos, disciplinas e notas existentes para o novo local.',
                            style: TextStyle(color: Colors.white60, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Opção 2: Manter Antigos
            InkWell(
              onTap: () => Navigator.of(context).pop(false),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                ),
                child: const Row(
                  children: [
                    SvgIcon(name: 'save', size: 20, color: Colors.white70),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Manter Antigos & Iniciar Nova Pasta',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Deixa as notas antigas onde estão e salva apenas as novas notas no novo diretório.',
                            style: TextStyle(color: Colors.white60, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(null),
                child: const Text('Cancelar', style: TextStyle(color: Colors.white54)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCanvasSettings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      key: const ValueKey('canvas_settings'),
      children: [
        SettingsSliderTile(
          title: 'Espaçamento do Dot Grid',
          description: 'Distância em pixels entre cada ponto da matriz do canvas.',
          value: widget.settings.gridSpacing,
          min: 16.0,
          max: 48.0,
          divisions: 8,
          formatValue: (val) => '${val.round()} px',
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(gridSpacing: val)),
        ),
        SettingsToggleTile(
          title: 'Glow Reativo do Mouse no Grid',
          description: 'Ilumina os pontos do grid sob a posição do cursor em tempo real.',
          value: widget.settings.enableMouseGlow,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableMouseGlow: val)),
        ),
        if (widget.settings.enableMouseGlow)
          SettingsSliderTile(
            title: 'Raio do Halo de Glow',
            description: 'Alcance da iluminação dos pontos sob o ponteiro.',
            value: widget.settings.mouseGlowRadius,
            min: 60.0,
            max: 240.0,
            divisions: 9,
            formatValue: (val) => '${val.round()} px',
            onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(mouseGlowRadius: val)),
          ),
        SettingsToggleTile(
          title: 'Manter Tela Acesa Durante Anotações',
          description: 'Evita o desligamento da tela enquanto o canvas estiver em uso ativo.',
          value: widget.settings.keepScreenAwake,
          onChanged: (val) {
            widget.onUpdateSettings(widget.settings.copyWith(keepScreenAwake: val));
            ScreenWakelockService.instance.syncWithSetting(val);
          },
        ),
      ],
    );
  }

  Widget _buildPenSettings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      key: const ValueKey('pen_settings'),
      children: [
        _buildStylusTabletCard(),
        SettingsSliderTile(
          title: 'Suavização de Traço (Ramer-Douglas-Peucker)',
          description: 'Nível de estabilização e redução de ruído dos traços à mão livre.',
          value: widget.settings.rdpSmoothingTolerance,
          min: 0.1,
          max: 0.8,
          divisions: 7,
          formatValue: (val) => val.toStringAsFixed(2),
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(rdpSmoothingTolerance: val)),
        ),
        SettingsSliderTile(
          title: 'Sensibilidade à Pressão da Stylus',
          description: 'Multiplicador de espessura de acordo com a pressão da caneta/Apple Pencil/S-Pen.',
          value: widget.settings.pressureSensitivity,
          min: 0.5,
          max: 2.0,
          divisions: 6,
          formatValue: (val) => '${val.toStringAsFixed(1)}x',
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(pressureSensitivity: val)),
        ),
        SettingsSliderTile(
          title: 'Tempo de Espera para Formas Inteligentes (Draw & Hold)',
          description: 'Duração necessária mantendo a caneta parada no final para converter o traço em forma perfeita.',
          value: widget.settings.drawAndHoldDurationMs.toDouble(),
          min: 100.0,
          max: 1000.0,
          divisions: null,
          formatValue: (val) => '${((val / 5).round() * 5)} ms',
          onChanged: (val) {
            final snapped = ((val / 5).round() * 5);
            widget.onUpdateSettings(widget.settings.copyWith(drawAndHoldDurationMs: snapped));
          },
        ),
        SettingsSandboxCard(
          smoothingTolerance: widget.settings.rdpSmoothingTolerance,
          pressureSensitivity: widget.settings.pressureSensitivity,
        ),
      ],
    );
  }

  Widget _buildStylusTabletCard() {
    final isLight = MoscaroTokens.isLight;
    final textPrimary = MoscaroTokens.textPrimary;
    final textSecondary = MoscaroTokens.textSecondary;
    final theme = MoscaroThemeController.instance.currentTheme;
    final themeAccent = theme.accentPrimary;
    final themeSecondary = theme.accentSecondary;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isLight ? Colors.white.withValues(alpha: 0.65) : theme.backgroundSurface.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.08),
          width: 1.1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cabeçalho do Card
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: themeAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SvgIcon(name: 'tablet', size: 20, color: themeAccent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Caneta & Mesa Digitalizadora (Stylus Hardware)',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.1,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Mapeamento dos botões laterais (Barrel Buttons), modos de acionamento e rejeição de palma.',
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          
          // Hardware Capability Badge — sempre visível (canal nativo Win32 sempre ativo)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: MoscaroTokens.isLight ? const Color(0xFFE3F2FD) : const Color(0xFF0D1B2A),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: MoscaroTokens.isLight ? const Color(0xFF90CAF9) : const Color(0xFF1976D2).withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgIcon(name: 'cpu', size: 14, color: MoscaroTokens.isLight ? const Color(0xFF1565C0) : const Color(0xFF64B5F6)),
                const SizedBox(width: 8),
                Text(
                  'Integração Nativa Win32 WM_POINTER ativa (2 botões laterais + pressão)',
                  style: TextStyle(
                    color: MoscaroTokens.isLight ? const Color(0xFF1565C0) : const Color(0xFF64B5F6),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          // 1. Botão Lateral Primário (Barrel 1)
          _buildBarrelButtonSection(
            title: 'Botão Lateral Primário (Barrel 1 / Padrão)',
            subtitle: 'Ação executada ao pressionar o botão inferior da caneta.',
            selectedAction: widget.settings.stylusPrimaryBarrelAction,
            selectedTrigger: widget.settings.stylusPrimaryTriggerMode,
            onActionChanged: (action) => widget.onUpdateSettings(
              widget.settings.copyWith(stylusPrimaryBarrelAction: action),
            ),
            onTriggerChanged: (trigger) => widget.onUpdateSettings(
              widget.settings.copyWith(stylusPrimaryTriggerMode: trigger),
            ),
            accentColor: themeAccent,
          ),
          const SizedBox(height: 16),

          // 2. Botão Lateral Secundário (Barrel 2)
          _buildBarrelButtonSection(
            title: 'Botão Lateral Secundário / Traseiro (Barrel 2)',
            subtitle: 'Ação executada ao pressionar o botão superior ou a ponta da borracha.',
            selectedAction: widget.settings.stylusSecondaryBarrelAction,
            selectedTrigger: widget.settings.stylusSecondaryTriggerMode,
            onActionChanged: (action) => widget.onUpdateSettings(
              widget.settings.copyWith(stylusSecondaryBarrelAction: action),
            ),
            onTriggerChanged: (trigger) => widget.onUpdateSettings(
              widget.settings.copyWith(stylusSecondaryTriggerMode: trigger),
            ),
            accentColor: themeSecondary,
          ),
          const SizedBox(height: 16),

          // Divisor sutil
          Divider(
            color: isLight ? Colors.black.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.06),
            height: 1,
          ),
          const SizedBox(height: 14),

          // 3. Modos & Otimizações de Hardware
          Row(
            children: [
              Expanded(
                child: _buildInlineStylusToggle(
                  title: 'Rejeição de Palma',
                  description: 'Ignora toques da mão sobre a tela enquanto a caneta estiver próxima.',
                  value: widget.settings.enablePalmRejection,
                  onChanged: (val) => widget.onUpdateSettings(
                    widget.settings.copyWith(enablePalmRejection: val),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildInlineStylusToggle(
                  title: 'Cursor / Hover do Stylus',
                  description: 'Exibe ponteiro flutuante com diâmetro exato do pincel antes do toque.',
                  value: widget.settings.enableStylusHoverPreview,
                  onChanged: (val) => widget.onUpdateSettings(
                    widget.settings.copyWith(enableStylusHoverPreview: val),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildInlineStylusToggle(
            title: 'Modo Apenas Stylus (Rejeição de Dedo)',
            description: 'Dedos atuam exclusivamente na navegação e pan do canvas. Apenas a caneta/stylus desenha traços de tinta.',
            value: widget.settings.enableStylusOnlyDrawing,
            onChanged: (val) => widget.onUpdateSettings(
              widget.settings.copyWith(enableStylusOnlyDrawing: val),
            ),
          ),
          const SizedBox(height: 12),
          _buildInlineStylusToggle(
            title: 'Alternar automaticamente entre Mouse e Caneta',
            description: 'Lembra a última ferramenta usada em cada dispositivo (mouse ou stylus) e protege contra traços acidentais de dedo no modo caneta.',
            value: widget.settings.autoSwitchInputMode,
            onChanged: (val) => widget.onUpdateSettings(
              widget.settings.copyWith(autoSwitchInputMode: val),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBarrelButtonSection({
    required String title,
    required String subtitle,
    required StylusBarrelAction selectedAction,
    required StylusTriggerMode selectedTrigger,
    required ValueChanged<StylusBarrelAction> onActionChanged,
    required ValueChanged<StylusTriggerMode> onTriggerChanged,
    required Color accentColor,
  }) {
    final isLight = MoscaroTokens.isLight;
    final textPrimary = MoscaroTokens.textPrimary;
    final textSecondary = MoscaroTokens.textSecondary;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isLight ? Colors.black.withValues(alpha: 0.025) : Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isLight ? Colors.black.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.05),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Action choices (Stroke Eraser, Pixel Eraser, Selection, Color Picker, Pan, Disabled)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: StylusBarrelAction.values.map((action) {
              final isSelected = selectedAction == action;
              return GestureDetector(
                onTap: () => onActionChanged(action),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? accentColor.withValues(alpha: isLight ? 0.15 : 0.22)
                        : (isLight ? Colors.black.withValues(alpha: 0.03) : Colors.white.withValues(alpha: 0.04)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected
                          ? accentColor.withValues(alpha: 0.7)
                          : (isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.08)),
                      width: isSelected ? 1.2 : 1.0,
                    ),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: accentColor.withValues(alpha: 0.2),
                              blurRadius: 8,
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SvgIcon(
                        name: action.iconName,
                        size: 14,
                        color: isSelected ? accentColor : textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        action.label,
                        style: TextStyle(
                          color: isSelected ? (isLight ? textPrimary : Colors.white) : textSecondary,
                          fontSize: 11.5,
                          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),

          // Trigger Mode (Hold vs Toggle)
          Row(
            children: [
              Text(
                'Modo de Disparo:',
                style: TextStyle(
                  color: textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 10),
              ...StylusTriggerMode.values.map((mode) {
                final isSelected = selectedTrigger == mode;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => onTriggerChanged(mode),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? accentColor.withValues(alpha: isLight ? 0.12 : 0.18)
                            : (isLight ? Colors.black.withValues(alpha: 0.02) : Colors.white.withValues(alpha: 0.03)),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isSelected
                              ? accentColor.withValues(alpha: 0.6)
                              : (isLight ? Colors.black.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.06)),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected ? accentColor : Colors.transparent,
                              border: Border.all(
                                color: isSelected ? accentColor : textSecondary.withValues(alpha: 0.4),
                                width: 1,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            mode.label,
                            style: TextStyle(
                              color: isSelected ? textPrimary : textSecondary,
                              fontSize: 11,
                              fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInlineStylusToggle({
    required String title,
    required String description,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final isLight = MoscaroTokens.isLight;
    final textPrimary = MoscaroTokens.textPrimary;
    final textSecondary = MoscaroTokens.textSecondary;
    final themeAccent = MoscaroThemeController.instance.currentTheme.accentPrimary;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isLight ? Colors.black.withValues(alpha: 0.025) : Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isLight ? Colors.black.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.05),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    color: textSecondary,
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Transform.scale(
            scale: 0.8,
            child: Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: themeAccent,
              activeTrackColor: themeAccent.withValues(alpha: 0.4),
              inactiveThumbColor: textSecondary,
              inactiveTrackColor: isLight ? Colors.black12 : Colors.white12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMeasurementSettings() {
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final isLight = MoscaroTokens.isLight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      key: const ValueKey('measurement_settings'),
      children: [
        SettingsSliderTile(
          title: 'Tolerância de Atração Magnética (Ink Snapping)',
          description: 'Distância máxima em pixels para a caneta conectar magneticamente à borda da Régua e ao arco do Transferidor.',
          value: widget.settings.inkSnapTolerance,
          min: 12.0,
          max: 40.0,
          divisions: 7,
          formatValue: (val) => '${val.round()} px',
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(inkSnapTolerance: val)),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(
                sigmaX: MoscaroTokens.blurSigma,
                sigmaY: MoscaroTokens.blurSigma,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                decoration: BoxDecoration(
                  color: isLight
                      ? Colors.white.withValues(alpha: 0.65)
                      : theme.backgroundSurface.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isLight ? Colors.black12 : Colors.white.withValues(alpha: 0.08),
                    width: 1.1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Trava Magnética de Ângulo (Angle Snap)',
                      style: TextStyle(
                        color: isLight ? MoscaroTokens.textPrimary : Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Define o intervalo de graus onde a rotação trava automaticamente.',
                      style: TextStyle(
                        color: isLight ? MoscaroTokens.textSecondary : Colors.white.withValues(alpha: 0.55),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      children: [0.0, 5.0, 15.0, 30.0, 45.0].map((step) {
                        final isSelected = widget.settings.angleSnapStepDegrees == step;
                        final label = step == 0.0 ? 'Livre' : '${step.round()}°';
                        return GestureDetector(
                          onTap: () => widget.onUpdateSettings(widget.settings.copyWith(angleSnapStepDegrees: step)),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              gradient: isSelected
                                  ? LinearGradient(
                                      colors: [
                                        accent.withValues(alpha: 0.3),
                                        accent.withValues(alpha: 0.15),
                                      ],
                                    )
                                  : null,
                              color: isSelected
                                  ? null
                                  : (isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.04)),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? accent.withValues(alpha: 0.8)
                                    : (isLight ? Colors.black12 : Colors.white.withValues(alpha: 0.12)),
                                width: isSelected ? 1.2 : 1.0,
                              ),
                              boxShadow: isSelected
                                  ? [
                                      BoxShadow(
                                        color: accent.withValues(alpha: 0.2),
                                        blurRadius: 8,
                                      ),
                                    ]
                                  : [],
                            ),
                            child: Text(
                              label,
                              style: TextStyle(
                                color: isSelected ? accent : (isLight ? MoscaroTokens.textPrimary : Colors.white70),
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAiSettings() {

    final bool hasGemini = widget.settings.geminiApiKey.isNotEmpty;
    final bool hasOpenAi = widget.settings.openAiApiKey.isNotEmpty;
    final bool hasClaude = widget.settings.claudeApiKey.isNotEmpty;
    final bool hasOllama = widget.settings.ollamaEndpointUrl.isNotEmpty;
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      key: const ValueKey('ai_settings'),
      children: [
        // Seletor de Modo RAG (Local Offline vs Híbrido Nuvem)
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              SvgIcon(name: 'search', color: accent, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Indexação & Busca Semântica (RAG)',
                      style: TextStyle(
                        color: MoscaroTokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${AiRagIndexService.instance.mode.label} • ${AiRagIndexService.instance.indexedNotesCount} notas / ${AiRagIndexService.instance.indexedChunksCount} blocos',
                      style: TextStyle(
                        color: MoscaroTokens.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              SegmentedButton<AiRagMode>(
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return accent.withValues(alpha: 0.22);
                    }
                    return Colors.transparent;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return accent;
                    }
                    return MoscaroTokens.textSecondary;
                  }),
                  side: WidgetStateProperty.all(
                    BorderSide(color: accent.withValues(alpha: 0.35)),
                  ),
                ),
                segments: const [
                  ButtonSegment(
                    value: AiRagMode.localBm25,
                    label: Text('Local'),
                  ),
                  ButtonSegment(
                    value: AiRagMode.cloudHybrid,
                    label: Text('Híbrido'),
                  ),
                ],
                selected: {AiRagIndexService.instance.mode},
                onSelectionChanged: (sel) {
                  setState(() {
                    AiRagIndexService.instance.setMode(sel.first);
                  });
                  SettingsService.instance.updateSettings(
                    widget.settings.copyWith(aiRagMode: sel.first.name),
                  );
                },
              ),
            ],
          ),
        ),
        // 1. Banner de Privacidade Local-First & Master Switch
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SvgIcon(name: 'ai', color: accent, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Recursos Inteligentes de IA (Master Switch)',
                          style: TextStyle(
                            color: MoscaroTokens.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Quando desativado, oculta todos os botões e subpílulas de IA do app, garantindo 100% de privacidade offline.',
                          style: TextStyle(
                            color: MoscaroTokens.textSecondary,
                            fontSize: 11.5,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Transform.scale(
                    scale: 0.9,
                    child: Switch(
                      value: widget.settings.enableCloudAiFeatures,
                      onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableCloudAiFeatures: val)),
                      activeThumbColor: accent,
                      activeTrackColor: accent.withValues(alpha: 0.4),
                      inactiveThumbColor: MoscaroTokens.textSecondary,
                      inactiveTrackColor: MoscaroTokens.isLight ? Colors.black12 : Colors.white12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Privacidade Garantida: Suas chaves de API ficam salvas exclusivamente no seu computador e nenhuma informação passa por servidores intermediários.',
                style: TextStyle(
                  color: MoscaroTokens.textSecondary.withValues(alpha: 0.8),
                  fontSize: 11,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),

        // 2. Provedores de IA & Chaves de API
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'PROVEDORES & CHAVES DE API',
            style: TextStyle(color: accent.withValues(alpha: 0.8), fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.0),
          ),
        ),

        // Google Gemini
        _buildApiKeyCard(
          title: 'Google Gemini API',
          description: 'Gemini 2.5 Flash & 1.5 Pro. Chave gratuita no Google AI Studio (aistudio.google.com).',
          hasKey: hasGemini,
          isEnabled: widget.settings.enableGemini,
          controller: _geminiController,
          obscureText: _isApiKeyObscured,
          hintText: 'AIzaSy...',
          accentColor: accent,
          surfaceColor: theme.backgroundSurface,
          helpInfo: const AiProviderInfo(
            providerName: 'Google Gemini API',
            pricingType: '100% Gratuito (com cota)',
            isFree: true,
            capabilities: 'Especialista em matemática, integrais/derivadas passo a passo, deduções físicas, OCR de manuscritos e diagramas KaTeX no canvas.',
            steps: [
              'Acesse o Google AI Studio (aistudio.google.com).',
              'Faça login com sua conta Google pessoal ou profissional.',
              'Clique no botão azul "Get API key" e depois "Create API key".',
              'Copie a chave gerada (inicia com AIzaSy...) e cole abaixo.',
            ],
            officialUrl: 'https://aistudio.google.com/app/apikey',
            buttonLabel: 'Abrir Google AI Studio (Gratuito)',
          ),
          onToggleObscure: () => setState(() => _isApiKeyObscured = !_isApiKeyObscured),
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(geminiApiKey: val.trim())),
          onToggleEnable: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableGemini: val)),
        ),

        // OpenAI
        _buildApiKeyCard(
          title: 'OpenAI API',
          description: 'GPT-4o e GPT-4o mini para raciocínio lógico e análise multimodal.',
          hasKey: hasOpenAi,
          isEnabled: widget.settings.enableOpenAi,
          controller: _openAiController,
          obscureText: _isOpenAiKeyObscured,
          hintText: 'sk-proj-...',
          accentColor: accent,
          surfaceColor: theme.backgroundSurface,
          helpInfo: const AiProviderInfo(
            providerName: 'OpenAI API',
            pricingType: 'Pago (Pré-pago a partir de \$5)',
            isFree: false,
            capabilities: 'GPT-4o e GPT-4o mini. Alto nível de precisão algorítmica, raciocínio lógico formal e estruturação de cartões de estudo.',
            steps: [
              'Acesse o portal de desenvolvedores da OpenAI (platform.openai.com).',
              'Faça login e adicione créditos na seção "Billing" (mínimo \$5).',
              'Acesse "API Keys", clique em "Create new secret key" e copie o token.',
              'Cole a chave gerada (inicia com sk-proj-...) no campo abaixo.',
            ],
            officialUrl: 'https://platform.openai.com/api-keys',
            buttonLabel: 'Abrir OpenAI Platform',
          ),
          onToggleObscure: () => setState(() => _isOpenAiKeyObscured = !_isOpenAiKeyObscured),
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(openAiApiKey: val.trim())),
          onToggleEnable: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableOpenAi: val)),
        ),

        // Anthropic Claude
        _buildApiKeyCard(
          title: 'Anthropic Claude API',
          description: 'Claude 3.5 Sonnet & Haiku para escrita científica e código estruturado.',
          hasKey: hasClaude,
          isEnabled: widget.settings.enableClaude,
          controller: _claudeController,
          obscureText: _isClaudeKeyObscured,
          hintText: 'sk-ant-...',
          accentColor: accent,
          surfaceColor: theme.backgroundSurface,
          helpInfo: const AiProviderInfo(
            providerName: 'Anthropic Claude API',
            pricingType: 'Pago (Pré-pago a partir de \$5)',
            isFree: false,
            capabilities: 'Claude 3.5 Sonnet. Didática refinada para escrita científica, resumos acadêmicos e formatação limpa de LaTeX e teoremas.',
            steps: [
              'Acesse o Console da Anthropic (console.anthropic.com).',
              'Configure sua forma de pagamento em "Plans & Billing".',
              'Vá para "API Keys", gere uma nova chave ("Create Key") e copie.',
              'Cole a chave gerada (inicia com sk-ant-...) no campo abaixo.',
            ],
            officialUrl: 'https://console.anthropic.com/settings/keys',
            buttonLabel: 'Abrir Anthropic Console',
          ),
          onToggleObscure: () => setState(() => _isClaudeKeyObscured = !_isClaudeKeyObscured),
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(claudeApiKey: val.trim())),
          onToggleEnable: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableClaude: val)),
        ),

        // Ollama Local
        _buildApiKeyCard(
          title: 'Ollama Local (100% Offline)',
          description: 'URL do servidor local do Ollama para executar DeepSeek-R1, Llama 3 ou Qwen sem internet.',
          hasKey: hasOllama,
          isEnabled: widget.settings.enableOllama,
          controller: _ollamaController,
          obscureText: false,
          hintText: 'http://localhost:11434',
          accentColor: accent,
          surfaceColor: theme.backgroundSurface,
          badgeLabel: hasOllama ? 'Ativo' : 'Desativado',
          helpInfo: const AiProviderInfo(
            providerName: 'Ollama Local (Offline)',
            pricingType: '100% Gratuito & Offline',
            isFree: true,
            capabilities: 'Privacidade total: executa LLMs como DeepSeek-R1, Llama 3.3 e Qwen 2.5 diretamente no hardware da sua máquina sem enviar dados para nuvem.',
            steps: [
              'Baixe e instale o aplicativo Ollama em ollama.com.',
              'Abra o PowerShell ou Terminal e digite: ollama run deepseek-r1:8b',
              'Mantenha o Ollama rodando em segundo plano.',
              'Confirme se a URL abaixo é http://localhost:11434.',
            ],
            officialUrl: 'https://ollama.com',
            buttonLabel: 'Baixar Ollama no Site Oficial',
          ),
          onToggleObscure: null,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(ollamaEndpointUrl: val.trim())),
          onToggleEnable: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableOllama: val)),
        ),

        const SizedBox(height: 12),

        // 3. Toggles Granulares de Privacidade e Funcionalidades
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'CONTROLE DE RECURSOS & PRIVACIDADE',
            style: TextStyle(color: accent.withValues(alpha: 0.8), fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.0),
          ),
        ),

        SettingsToggleTile(
          title: 'Chat Conversacional na Sidebar',
          description: 'Exibe o painel lateral de chat com suporte a LaTeX, KaTeX e histórico.',
          value: widget.settings.enableAiSidebar,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableAiSidebar: val)),
        ),

        SettingsToggleTile(
          title: 'Botão de IA na Seleção (Lasso & Cards)',
          description: 'Exibe o botão de ação rápida na pílula flutuante ao selecionar elementos no canvas.',
          value: widget.settings.enableAiSelectionActions,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableAiSelectionActions: val)),
        ),

        SettingsToggleTile(
          title: 'Comandos Inline (/ai) nos Cards',
          description: 'Permite invocar a IA diretamente dentro dos blocos de texto digitando /ai.',
          value: widget.settings.enableAiInlineCommands,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableAiInlineCommands: val)),
        ),

        SettingsToggleTile(
          title: 'Geração de Diagramas Mermaid',
          description: 'Permite à IA criar fluxogramas, árvores e diagramas técnicos no canvas.',
          value: widget.settings.enableAiMermaidDiagrams,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableAiMermaidDiagrams: val)),
        ),

        SettingsToggleTile(
          title: 'Reconhecimento de Tinta (OCR para LaTeX)',
          description: 'Habilita a conversão de equações manuscritas com a caneta em Cards STEM formatados.',
          value: widget.settings.enableAiHandwritingOcr,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableAiHandwritingOcr: val)),
        ),

        SettingsToggleTile(
          title: 'Modo Tutor Socrático',
          description: 'Quando ativado, a IA prioriza formular perguntas e dicas progressivas (> [!TIP]) em vez de apenas dar a resposta pronta.',
          value: widget.settings.enableAiSocraticMode,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableAiSocraticMode: val)),
        ),

        SettingsToggleTile(
          title: 'Consciência Profunda da Nota & PDFs',
          description: 'Permite à IA ler todas as páginas de PDFs e cards inteiros do caderno.',
          value: widget.settings.enableDeepNoteContext,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enableDeepNoteContext: val)),
        ),

        SettingsToggleTile(
          title: 'Ações de IA nos Cards de PDF',
          description: 'Habilita a subpílula e as ações inteligentes integradas aos documentos PDF no canvas.',
          value: widget.settings.enablePdfAiActions,
          onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enablePdfAiActions: val)),
        ),

        if (widget.settings.enablePdfAiActions) ...[
          Padding(
            padding: const EdgeInsets.only(left: 18),
            child: Column(
              children: [
                SettingsToggleTile(
                  title: 'Resumo Estruturado de Página',
                  description: 'Gera síntese da página com tópicos-chave, definições e fórmulas essenciais.',
                  value: widget.settings.enablePdfAiSummarize,
                  onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enablePdfAiSummarize: val)),
                ),
                SettingsToggleTile(
                  title: 'Extração de LaTeX (OCR Matemático)',
                  description: 'Reconhece equações e expressões matemáticas no PDF e converte em KaTeX renderizável.',
                  value: widget.settings.enablePdfAiExtractLatex,
                  onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enablePdfAiExtractLatex: val)),
                ),
                SettingsToggleTile(
                  title: 'Explicação de Diagramas & Esquemas',
                  description: 'Analisa gráficos, circuitos e ilustrações técnicas do PDF gerando explicações analíticas.',
                  value: widget.settings.enablePdfAiExplainDiagram,
                  onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enablePdfAiExplainDiagram: val)),
                ),
                SettingsToggleTile(
                  title: 'Geração de Flashcards da Página',
                  description: 'Cria cartões de memorização ativa (pergunta e resposta) a partir do conteúdo da página.',
                  value: widget.settings.enablePdfAiFlashcards,
                  onChanged: (val) => widget.onUpdateSettings(widget.settings.copyWith(enablePdfAiFlashcards: val)),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),

      ],
    );
  }

  Widget _buildApiKeyCard({
    required String title,
    required String description,
    required bool hasKey,
    required bool isEnabled,
    required TextEditingController controller,
    required bool obscureText,
    required String hintText,
    required Color accentColor,
    required Color surfaceColor,
    required AiProviderInfo helpInfo,
    String? badgeLabel,
    VoidCallback? onToggleObscure,
    required ValueChanged<String> onChanged,
    required ValueChanged<bool> onToggleEnable,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: MoscaroTokens.blurSigma,
            sigmaY: MoscaroTokens.blurSigma,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              color: surfaceColor.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08), width: 1.1),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: -0.1),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: isEnabled,
                    onChanged: onToggleEnable,
                    activeThumbColor: accentColor,
                    inactiveTrackColor: Colors.white.withValues(alpha: 0.1),
                  ),
                  const SizedBox(width: 8),
                  AiProviderHelpButton(info: helpInfo),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: hasKey
                          ? MoscaroTokens.auroraGreen.withValues(alpha: 0.15)
                          : Colors.amber.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: hasKey
                            ? MoscaroTokens.auroraGreen.withValues(alpha: 0.4)
                            : Colors.amber.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: hasKey ? MoscaroTokens.auroraGreen : Colors.amber,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          badgeLabel ?? (hasKey ? 'Configurada' : 'Não configurada'),
                          style: TextStyle(
                            color: hasKey ? MoscaroTokens.auroraGreen : Colors.amber,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            description,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 12),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            obscureText: obscureText,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontFamily: 'monospace'),
            decoration: InputDecoration(
              hintText: hintText,
              hintStyle: const TextStyle(color: Colors.white30, fontSize: 13),
              filled: true,
              fillColor: Colors.black.withValues(alpha: 0.35),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              prefixIcon: const Icon(Icons.key_rounded, size: 16, color: Colors.white38),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.content_paste_rounded,
                      size: 16,
                      color: Colors.white54,
                    ),
                    tooltip: 'Colar da área de transferência',
                    onPressed: () async {
                      final data = await Clipboard.getData(Clipboard.kTextPlain);
                      if (data != null && data.text != null && data.text!.isNotEmpty) {
                        final val = data.text!.trim();
                        controller.text = val;
                        controller.selection = TextSelection.collapsed(offset: val.length);
                        onChanged(val);
                      }
                    },
                  ),
                  if (onToggleObscure != null)
                    IconButton(
                      icon: Icon(
                        obscureText ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        size: 16,
                        color: Colors.white38,
                      ),
                      tooltip: obscureText ? 'Mostrar chave' : 'Ocultar chave',
                      onPressed: onToggleObscure,
                    ),
                ],
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: accentColor, width: 1.3),
              ),
            ),
            onSubmitted: onChanged,
            onChanged: onChanged,
          ),
        ],
      ),
    ),
  ),
),
);
  }
}

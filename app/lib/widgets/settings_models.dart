import 'package:flutter/material.dart';
import '../models/theme_models.dart';
import 'ink_models.dart';

/// Comportamento de Inicialização do Aplicativo
enum DecimalSeparatorMode {
  comma,
  dot,
}

enum AppStartupBehavior {
  lastOpenedNote,
  homePage;

  String get label {
    switch (this) {
      case AppStartupBehavior.lastOpenedNote:
        return 'Reabrir última nota editada';
      case AppStartupBehavior.homePage:
        return 'Abrir na Página Inicial (Home)';
    }
  }

  String get description {
    switch (this) {
      case AppStartupBehavior.lastOpenedNote:
        return 'Restaura imediatamente o canvas e as abas abertas da última sessão.';
      case AppStartupBehavior.homePage:
        return 'Inicia sempre na tela inicial com o painel de cadernos e notas recentes.';
    }
  }
}

/// Categorias de Configuração da SettingsTabBar
enum SettingsCategory {
  themes,
  visual,
  canvas,
  pen,
  measurement,
  shortcuts,
  ai,
  sync;

  String get label {
    switch (this) {
      case SettingsCategory.themes:
        return 'Temas & Estilo';
      case SettingsCategory.visual:
        return 'Geral & Visual';
      case SettingsCategory.canvas:
        return 'Canvas & Grid';
      case SettingsCategory.pen:
        return 'Caneta & Stylus';
      case SettingsCategory.measurement:
        return 'Medição';
      case SettingsCategory.shortcuts:
        return 'Atalhos';
      case SettingsCategory.ai:
        return 'Inteligência Artificial';
      case SettingsCategory.sync:
        return 'Família & Sincronização';
    }
  }

  String get iconName {
    switch (this) {
      case SettingsCategory.themes:
        return 'palette';
      case SettingsCategory.visual:
        return 'brush';
      case SettingsCategory.canvas:
        return 'grid';
      case SettingsCategory.pen:
        return 'pen';
      case SettingsCategory.measurement:
        return 'ruler';
      case SettingsCategory.shortcuts:
        return 'keyboard';
      case SettingsCategory.ai:
        return 'ai';
      case SettingsCategory.sync:
        return 'network';
    }
  }
}

/// Ações configuráveis para o botão lateral (Barrel Button) da Caneta / Stylus
enum StylusBarrelAction {
  strokeEraser,
  pixelEraser,
  selectionLasso,
  selectionRect,
  colorPicker,
  pan,
  disabled;

  String get label {
    switch (this) {
      case StylusBarrelAction.strokeEraser:
        return 'Borracha de Traço';
      case StylusBarrelAction.pixelEraser:
        return 'Borracha de Pixel';
      case StylusBarrelAction.selectionLasso:
        return 'Seleção (Laço)';
      case StylusBarrelAction.selectionRect:
        return 'Seleção (Área)';
      case StylusBarrelAction.colorPicker:
        return 'Conta-gotas';
      case StylusBarrelAction.pan:
        return 'Mover / Pan';
      case StylusBarrelAction.disabled:
        return 'Desativado';
    }
  }

  String get iconName {
    switch (this) {
      case StylusBarrelAction.strokeEraser:
        return 'eraser';
      case StylusBarrelAction.pixelEraser:
        return 'eraser';
      case StylusBarrelAction.selectionLasso:
        return 'select_lasso';
      case StylusBarrelAction.selectionRect:
        return 'select';
      case StylusBarrelAction.colorPicker:
        return 'eyedropper';
      case StylusBarrelAction.pan:
        return 'hand';
      case StylusBarrelAction.disabled:
        return 'lock';
    }
  }

  String get description {
    switch (this) {
      case StylusBarrelAction.strokeEraser:
        return 'Apaga o traço vetorial inteiro ao tocar.';
      case StylusBarrelAction.pixelEraser:
        return 'Apaga precisamente as partes tocadas do traço.';
      case StylusBarrelAction.selectionLasso:
        return 'Desenha um laço livre para selecionar elementos.';
      case StylusBarrelAction.selectionRect:
        return 'Arrasta um retângulo para selecionar elementos na área.';
      case StylusBarrelAction.colorPicker:
        return 'Captura a cor de qualquer elemento no canvas.';
      case StylusBarrelAction.pan:
        return 'Move a visualização do canvas sem desenhar.';
      case StylusBarrelAction.disabled:
        return 'Ignora o botão lateral da caneta.';
    }
  }
}

/// Mecanismo configuravel de geracao de resumo das notas (Privacidade & Performance)
enum NoteSummaryEngine {
  aiMultimodal,
  localOcr,
  structuralOnly,
  disabled;

  String get label {
    switch (this) {
      case NoteSummaryEngine.aiMultimodal:
        return 'IA Multimodal (Nuvem)';
      case NoteSummaryEngine.localOcr:
        return 'OCR Local & Vetorial (Privado / Offline)';
      case NoteSummaryEngine.structuralOnly:
        return 'Estrutural / Heurístico (Offline)';
      case NoteSummaryEngine.disabled:
        return 'Desativado';
    }
  }

  String get description {
    switch (this) {
      case NoteSummaryEngine.aiMultimodal:
        return 'Análise semântica profunda de texto e desenhos via IA multimodal.';
      case NoteSummaryEngine.localOcr:
        return 'Reconhecimento 100% offline e privado via Rust FFI. Zero envio de dados para a nuvem.';
      case NoteSummaryEngine.structuralOnly:
        return 'Síntese imediata baseada na contagem e tópicos dos cartões e traços.';
      case NoteSummaryEngine.disabled:
        return 'Não gera resumos das notas, exibindo apenas dados brutos do arquivo.';
    }
  }

  String get iconName {
    switch (this) {
      case NoteSummaryEngine.aiMultimodal:
        return 'ai';
      case NoteSummaryEngine.localOcr:
        return 'shield';
      case NoteSummaryEngine.structuralOnly:
        return 'card';
      case NoteSummaryEngine.disabled:
        return 'lock';
    }
  }
}

/// Modo de acionamento do botão do Stylus (Hold vs Toggle)
enum StylusTriggerMode {
  hold,
  toggle;

  String get label {
    switch (this) {
      case StylusTriggerMode.hold:
        return 'Segurar (Hold)';
      case StylusTriggerMode.toggle:
        return 'Alternar (Toggle)';
    }
  }

  String get description {
    switch (this) {
      case StylusTriggerMode.hold:
        return 'A ação fica ativa somente enquanto o botão lateral estiver pressionado.';
      case StylusTriggerMode.toggle:
        return 'Pressione uma vez para ativar e pressione novamente para desativar.';
    }
  }
}

/// Apelido para interoperabilidade de modelo
typedef AppSettingsData = AppSettingsState;

/// Estado global e imutável de preferências do conNotes
class AppSettingsState {
  // 0. Temas & Estilo STEM
  final String activeThemeId;
  final String customBgMode;
  final String customBgColorHex;
  final String customGradStartHex;
  final String customGradEndHex;
  final String customTextureType;
  final String? customImagePath;
  final double customImageOpacity;
  final List<ThemeDefinition> customThemes;

  // 1. Geral & Visual Moscaro v2
  final String? workspaceDirectoryPath;
  final double blurSigma;
  final bool enableLiquidGlass;
  final bool enableAuroraBorders;
  final bool showTelemetryHud;
  final bool enableNativeRendering;
  final AppStartupBehavior startupBehavior;
  final DecimalSeparatorMode decimalSeparator;

  // Presets de Caneta e Borracha do Usuário
  final List<PenSlotPreset> penSlots;
  final String? activePenSlotId;
  final double lastEraserRadius;
  final String lastEraserMode;
  final bool lastEraseHighlighterOnly;

  static List<PenSlotPreset> get defaultPenSlots => const [
    PenSlotPreset(id: '1', name: 'Branco Técnico', color: Colors.white, strokeWidth: 2.5, toolType: InkToolType.technical, enablePressure: true),
    PenSlotPreset(id: '2', name: 'Ciano Neon', color: Color(0xFF00E1FF), strokeWidth: 3.0, toolType: InkToolType.technical, enablePressure: true),
    PenSlotPreset(id: '3', name: 'Rosa Neon', color: Color(0xFFFF007A), strokeWidth: 3.5, toolType: InkToolType.fountain, enablePressure: true),
    PenSlotPreset(id: '4', name: 'Roxo Grafite', color: Color(0xFFA855F7), strokeWidth: 2.5, toolType: InkToolType.pencil, enablePressure: true),
    PenSlotPreset(id: '5', name: 'Marca-Texto', color: Color(0xFFF59E0B), strokeWidth: 6.0, toolType: InkToolType.highlighter, enablePressure: false),
  ];

  List<PenSlotPreset> get effectivePenSlots => penSlots.isNotEmpty ? penSlots : defaultPenSlots;

  // 2. Canvas & Grid STEM
  final double gridSpacing;
  final bool enableMouseGlow;
  final double mouseGlowRadius;
  final String defaultBackgroundType;

  // 3. Caneta & Stylus / Mesa Digitalizadora
  final double rdpSmoothingTolerance;
  final double pressureSensitivity;
  final int drawAndHoldDurationMs;
  final StylusBarrelAction stylusPrimaryBarrelAction;
  final StylusTriggerMode stylusPrimaryTriggerMode;
  final StylusBarrelAction stylusSecondaryBarrelAction;
  final StylusTriggerMode stylusSecondaryTriggerMode;
  final bool enableStylusHoverPreview;
  final bool enablePalmRejection;
  final bool enableStylusOnlyDrawing;
  final bool autoSwitchInputMode;
  final bool keepScreenAwake;

  // Getters auxiliares
  StylusBarrelAction get primaryBarrelAction => stylusPrimaryBarrelAction;
  StylusTriggerMode get primaryBarrelTriggerMode => stylusPrimaryTriggerMode;
  StylusTriggerMode get stylusTriggerMode => stylusPrimaryTriggerMode;
  StylusBarrelAction get secondaryBarrelAction => stylusSecondaryBarrelAction;
  StylusTriggerMode get secondaryBarrelTriggerMode => stylusSecondaryTriggerMode;

  // 4. Instrumentos de Medição (Régua & Transferidor)
  final double angleSnapStepDegrees;
  final double inkSnapTolerance;

  // 5. Inteligência Artificial STEM (Multi-Provedor & Privacidade)
  final String geminiApiKey;
  final String selectedAiModelId;
  final String aiRagMode;
  final String openAiApiKey;
  final String claudeApiKey;
  final String ollamaEndpointUrl;
  final String activeAiModelId;
  final bool enableGemini;
  final bool enableOpenAi;
  final bool enableClaude;
  final bool enableOllama;

  final bool enableAiSidebar;
  final bool enableAiSelectionActions;
  final bool enableAiInlineCommands;
  final bool enableAiSocraticMode;
  final bool enableAiMermaidDiagrams;
  final bool enableAiHandwritingOcr;
  final NoteSummaryEngine noteSummaryEngine;

  final bool enableCloudAiFeatures;
  final bool enableDeepNoteContext;
  final double aiSidebarWidth;
  final double aiSidebarFontSize;
  final bool enablePdfAiActions;
  final bool enablePdfAiSummarize;
  final bool enablePdfAiExtractLatex;
  final bool enablePdfAiExplainDiagram;
  final bool enablePdfAiFlashcards;

  const AppSettingsState({
    this.activeThemeId = 'moscaro_cyan',
    this.customBgMode = 'preset',
    this.customBgColorHex = '#070B14',
    this.customGradStartHex = '#0C1B2E',
    this.customGradEndHex = '#060B12',
    this.customTextureType = 'none',
    this.customImagePath,
    this.customImageOpacity = 0.5,
    this.customThemes = const [],
    this.workspaceDirectoryPath,
    this.blurSigma = 35.0,
    this.enableLiquidGlass = false,
    this.enableAuroraBorders = true,
    this.showTelemetryHud = true,
    this.enableNativeRendering = true,
    this.startupBehavior = AppStartupBehavior.lastOpenedNote,
    this.decimalSeparator = DecimalSeparatorMode.comma,
    this.penSlots = const [],
    this.activePenSlotId,
    this.lastEraserRadius = 24.0,
    this.lastEraserMode = 'stroke',
    this.lastEraseHighlighterOnly = false,
    this.gridSpacing = 28.0,
    this.enableMouseGlow = true,
    this.mouseGlowRadius = 120.0,
    this.defaultBackgroundType = 'dotGrid',
    this.rdpSmoothingTolerance = 0.35,
    this.pressureSensitivity = 1.0,
    this.drawAndHoldDurationMs = 400,
    this.stylusPrimaryBarrelAction = StylusBarrelAction.strokeEraser,
    this.stylusPrimaryTriggerMode = StylusTriggerMode.hold,
    this.stylusSecondaryBarrelAction = StylusBarrelAction.selectionLasso,
    this.stylusSecondaryTriggerMode = StylusTriggerMode.hold,
    this.enableStylusHoverPreview = true,
    this.enablePalmRejection = true,
    this.enableStylusOnlyDrawing = true,
    this.autoSwitchInputMode = true,
    this.keepScreenAwake = true,
    this.angleSnapStepDegrees = 15.0,
    this.inkSnapTolerance = 24.0,
    this.geminiApiKey = '',
    this.selectedAiModelId = '',
    this.aiRagMode = 'localBm25',
    this.openAiApiKey = '',
    this.claudeApiKey = '',
    this.ollamaEndpointUrl = '',
    this.activeAiModelId = 'gemini-2.5-flash',
    this.enableGemini = false,
    this.enableOpenAi = false,
    this.enableClaude = false,
    this.enableOllama = false,
    this.enableAiSidebar = true,
    this.enableAiSelectionActions = true,
    this.enableAiInlineCommands = true,
    this.enableAiSocraticMode = false,
    this.enableAiMermaidDiagrams = true,
    this.enableAiHandwritingOcr = true,
    this.enableCloudAiFeatures = true,
    this.enableDeepNoteContext = true,
    this.aiSidebarWidth = 480.0,
    this.aiSidebarFontSize = 15.0,
    this.enablePdfAiActions = true,
    this.enablePdfAiSummarize = true,
    this.enablePdfAiExtractLatex = true,
    this.enablePdfAiExplainDiagram = true,
    this.enablePdfAiFlashcards = true,
    this.noteSummaryEngine = NoteSummaryEngine.aiMultimodal,
  });

  factory AppSettingsState.defaults() => const AppSettingsState();

  AppSettingsState copyWith({
    String? activeThemeId,
    String? customBgMode,
    String? customBgColorHex,
    String? customGradStartHex,
    String? customGradEndHex,
    String? customTextureType,
    String? customImagePath,
    double? customImageOpacity,
    List<ThemeDefinition>? customThemes,
    String? workspaceDirectoryPath,
    double? blurSigma,
    bool? enableLiquidGlass,
    bool? enableAuroraBorders,
    bool? showTelemetryHud,
    bool? enableNativeRendering,
    AppStartupBehavior? startupBehavior,
    DecimalSeparatorMode? decimalSeparator,
    List<PenSlotPreset>? penSlots,
    String? activePenSlotId,
    double? lastEraserRadius,
    String? lastEraserMode,
    bool? lastEraseHighlighterOnly,
    double? gridSpacing,
    bool? enableMouseGlow,
    double? mouseGlowRadius,
    String? defaultBackgroundType,
    double? rdpSmoothingTolerance,
    double? pressureSensitivity,
    int? drawAndHoldDurationMs,
    StylusBarrelAction? stylusPrimaryBarrelAction,
    StylusTriggerMode? stylusPrimaryTriggerMode,
    StylusBarrelAction? stylusSecondaryBarrelAction,
    StylusTriggerMode? stylusSecondaryTriggerMode,
    bool? enableStylusHoverPreview,
    bool? enablePalmRejection,
    bool? enableStylusOnlyDrawing,
    bool? autoSwitchInputMode,
    bool? keepScreenAwake,
    double? angleSnapStepDegrees,
    double? inkSnapTolerance,
    String? geminiApiKey,
    String? selectedAiModelId,
    String? aiRagMode,
    String? openAiApiKey,
    String? claudeApiKey,
    String? ollamaEndpointUrl,
    String? activeAiModelId,
    bool? enableGemini,
    bool? enableOpenAi,
    bool? enableClaude,
    bool? enableOllama,
    bool? enableAiSidebar,
    bool? enableAiSelectionActions,
    bool? enableAiInlineCommands,
    bool? enableAiSocraticMode,
    bool? enableAiMermaidDiagrams,
    bool? enableAiHandwritingOcr,
    bool? enableCloudAiFeatures,
    bool? enableDeepNoteContext,
    double? aiSidebarWidth,
    double? aiSidebarFontSize,
    bool? enablePdfAiActions,
    bool? enablePdfAiSummarize,
    bool? enablePdfAiExtractLatex,
    bool? enablePdfAiExplainDiagram,
    bool? enablePdfAiFlashcards,
    NoteSummaryEngine? noteSummaryEngine,
  }) {
    return AppSettingsState(
      activeThemeId: activeThemeId ?? this.activeThemeId,
      customBgMode: customBgMode ?? this.customBgMode,
      customBgColorHex: customBgColorHex ?? this.customBgColorHex,
      customGradStartHex: customGradStartHex ?? this.customGradStartHex,
      customGradEndHex: customGradEndHex ?? this.customGradEndHex,
      customTextureType: customTextureType ?? this.customTextureType,
      customImagePath: customImagePath ?? this.customImagePath,
      customImageOpacity: customImageOpacity ?? this.customImageOpacity,
      customThemes: customThemes ?? this.customThemes,
      workspaceDirectoryPath: workspaceDirectoryPath ?? this.workspaceDirectoryPath,
      blurSigma: (blurSigma ?? this.blurSigma).clamp(10.0, 50.0),
      enableLiquidGlass: enableLiquidGlass ?? this.enableLiquidGlass,
      enableAuroraBorders: enableAuroraBorders ?? this.enableAuroraBorders,
      showTelemetryHud: showTelemetryHud ?? this.showTelemetryHud,
      enableNativeRendering: enableNativeRendering ?? this.enableNativeRendering,
      startupBehavior: startupBehavior ?? this.startupBehavior,
      decimalSeparator: decimalSeparator ?? this.decimalSeparator,
      penSlots: penSlots ?? this.penSlots,
      activePenSlotId: activePenSlotId ?? this.activePenSlotId,
      lastEraserRadius: (lastEraserRadius ?? this.lastEraserRadius).clamp(8.0, 64.0),
      lastEraserMode: lastEraserMode ?? this.lastEraserMode,
      lastEraseHighlighterOnly: lastEraseHighlighterOnly ?? this.lastEraseHighlighterOnly,
      gridSpacing: (gridSpacing ?? this.gridSpacing).clamp(16.0, 48.0),
      enableMouseGlow: enableMouseGlow ?? this.enableMouseGlow,
      mouseGlowRadius: (mouseGlowRadius ?? this.mouseGlowRadius).clamp(60.0, 240.0),
      rdpSmoothingTolerance: (rdpSmoothingTolerance ?? this.rdpSmoothingTolerance).clamp(0.1, 0.8),
      pressureSensitivity: (pressureSensitivity ?? this.pressureSensitivity).clamp(0.5, 2.0),
      drawAndHoldDurationMs: (drawAndHoldDurationMs ?? this.drawAndHoldDurationMs).clamp(100, 1000),
      stylusPrimaryBarrelAction: stylusPrimaryBarrelAction ?? this.stylusPrimaryBarrelAction,
      stylusPrimaryTriggerMode: stylusPrimaryTriggerMode ?? this.stylusPrimaryTriggerMode,
      stylusSecondaryBarrelAction: stylusSecondaryBarrelAction ?? this.stylusSecondaryBarrelAction,
      stylusSecondaryTriggerMode: stylusSecondaryTriggerMode ?? this.stylusSecondaryTriggerMode,
      enableStylusHoverPreview: enableStylusHoverPreview ?? this.enableStylusHoverPreview,
      enablePalmRejection: enablePalmRejection ?? this.enablePalmRejection,
      enableStylusOnlyDrawing: enableStylusOnlyDrawing ?? this.enableStylusOnlyDrawing,
      autoSwitchInputMode: autoSwitchInputMode ?? this.autoSwitchInputMode,
      keepScreenAwake: keepScreenAwake ?? this.keepScreenAwake,
      angleSnapStepDegrees: angleSnapStepDegrees ?? this.angleSnapStepDegrees,
      inkSnapTolerance: (inkSnapTolerance ?? this.inkSnapTolerance).clamp(12.0, 40.0),
      geminiApiKey: geminiApiKey ?? this.geminiApiKey,
      selectedAiModelId: selectedAiModelId ?? this.selectedAiModelId,
      aiRagMode: aiRagMode ?? this.aiRagMode,
      openAiApiKey: openAiApiKey ?? this.openAiApiKey,
      claudeApiKey: claudeApiKey ?? this.claudeApiKey,
      ollamaEndpointUrl: ollamaEndpointUrl ?? this.ollamaEndpointUrl,
      activeAiModelId: activeAiModelId ?? this.activeAiModelId,
      enableGemini: enableGemini ?? this.enableGemini,
      enableOpenAi: enableOpenAi ?? this.enableOpenAi,
      enableClaude: enableClaude ?? this.enableClaude,
      enableOllama: enableOllama ?? this.enableOllama,
      enableAiSidebar: enableAiSidebar ?? this.enableAiSidebar,
      enableAiSelectionActions: enableAiSelectionActions ?? this.enableAiSelectionActions,
      enableAiInlineCommands: enableAiInlineCommands ?? this.enableAiInlineCommands,
      enableAiSocraticMode: enableAiSocraticMode ?? this.enableAiSocraticMode,
      enableAiMermaidDiagrams: enableAiMermaidDiagrams ?? this.enableAiMermaidDiagrams,
      enableAiHandwritingOcr: enableAiHandwritingOcr ?? this.enableAiHandwritingOcr,
      enableCloudAiFeatures: enableCloudAiFeatures ?? this.enableCloudAiFeatures,
      enableDeepNoteContext: enableDeepNoteContext ?? this.enableDeepNoteContext,
      aiSidebarWidth: (aiSidebarWidth ?? this.aiSidebarWidth).clamp(360.0, 840.0),
      aiSidebarFontSize: (aiSidebarFontSize ?? this.aiSidebarFontSize).clamp(12.0, 20.0),
      enablePdfAiActions: enablePdfAiActions ?? this.enablePdfAiActions,
      enablePdfAiSummarize: enablePdfAiSummarize ?? this.enablePdfAiSummarize,
      enablePdfAiExtractLatex: enablePdfAiExtractLatex ?? this.enablePdfAiExtractLatex,
      enablePdfAiExplainDiagram: enablePdfAiExplainDiagram ?? this.enablePdfAiExplainDiagram,
      enablePdfAiFlashcards: enablePdfAiFlashcards ?? this.enablePdfAiFlashcards,
      noteSummaryEngine: noteSummaryEngine ?? this.noteSummaryEngine,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'activeThemeId': activeThemeId,
      'customBgMode': customBgMode,
      'customBgColorHex': customBgColorHex,
      'customGradStartHex': customGradStartHex,
      'customGradEndHex': customGradEndHex,
      'customTextureType': customTextureType,
      'customImagePath': customImagePath,
      'customImageOpacity': customImageOpacity,
      'customThemes': customThemes.map((t) => t.toJson()).toList(),
      'workspaceDirectoryPath': workspaceDirectoryPath,
      'blurSigma': blurSigma,
      'enableLiquidGlass': enableLiquidGlass,
      'enableAuroraBorders': enableAuroraBorders,
      'showTelemetryHud': showTelemetryHud,
      'enableNativeRendering': enableNativeRendering,
      'startupBehavior': startupBehavior.name,
      'decimalSeparator': decimalSeparator.name,
      'penSlots': effectivePenSlots.map((s) => s.toJson()).toList(),
      'activePenSlotId': activePenSlotId,
      'lastEraserRadius': lastEraserRadius,
      'lastEraserMode': lastEraserMode,
      'lastEraseHighlighterOnly': lastEraseHighlighterOnly,
      'gridSpacing': gridSpacing,
      'enableMouseGlow': enableMouseGlow,
      'mouseGlowRadius': mouseGlowRadius,
      'rdpSmoothingTolerance': rdpSmoothingTolerance,
      'pressureSensitivity': pressureSensitivity,
      'drawAndHoldDurationMs': drawAndHoldDurationMs,
      'stylusPrimaryBarrelAction': stylusPrimaryBarrelAction.name,
      'stylusPrimaryTriggerMode': stylusPrimaryTriggerMode.name,
      'stylusSecondaryBarrelAction': stylusSecondaryBarrelAction.name,
      'stylusSecondaryTriggerMode': stylusSecondaryTriggerMode.name,
      'enableStylusHoverPreview': enableStylusHoverPreview,
      'enablePalmRejection': enablePalmRejection,
      'enableStylusOnlyDrawing': enableStylusOnlyDrawing,
      'autoSwitchInputMode': autoSwitchInputMode,
      'keepScreenAwake': keepScreenAwake,
      'angleSnapStepDegrees': angleSnapStepDegrees,
      'inkSnapTolerance': inkSnapTolerance,
      'geminiApiKey': geminiApiKey,
      'selectedAiModelId': selectedAiModelId,
      'aiRagMode': aiRagMode,
      'openAiApiKey': openAiApiKey,
      'claudeApiKey': claudeApiKey,
      'ollamaEndpointUrl': ollamaEndpointUrl,
      'activeAiModelId': activeAiModelId,
      'enableGemini': enableGemini,
      'enableOpenAi': enableOpenAi,
      'enableClaude': enableClaude,
      'enableOllama': enableOllama,
      'enableAiSidebar': enableAiSidebar,
      'enableAiSelectionActions': enableAiSelectionActions,
      'enableAiInlineCommands': enableAiInlineCommands,
      'enableAiSocraticMode': enableAiSocraticMode,
      'enableAiMermaidDiagrams': enableAiMermaidDiagrams,
      'enableAiHandwritingOcr': enableAiHandwritingOcr,
      'enableCloudAiFeatures': enableCloudAiFeatures,
      'enableDeepNoteContext': enableDeepNoteContext,
      'aiSidebarWidth': aiSidebarWidth,
      'aiSidebarFontSize': aiSidebarFontSize,
      'enablePdfAiActions': enablePdfAiActions,
      'enablePdfAiSummarize': enablePdfAiSummarize,
      'enablePdfAiExtractLatex': enablePdfAiExtractLatex,
      'enablePdfAiExplainDiagram': enablePdfAiExplainDiagram,
      'enablePdfAiFlashcards': enablePdfAiFlashcards,
      'noteSummaryEngine': noteSummaryEngine.name,
      'defaultBackgroundType': defaultBackgroundType,
    };
  }

  factory AppSettingsState.fromJson(Map<String, dynamic> json) {
    final rawThemes = json['customThemes'] as List<dynamic>?;
    final List<ThemeDefinition> parsedThemes = <ThemeDefinition>[];
    if (rawThemes != null) {
      for (final item in rawThemes) {
        if (item is Map) {
          try {
            final map = Map<String, dynamic>.from(item);
            parsedThemes.add(ThemeDefinition.fromJson(map));
          } catch (_) {}
        }
      }
    }

    final summaryEngineStr = json['noteSummaryEngine'] as String?;
    final noteSummaryEngine = NoteSummaryEngine.values.firstWhere(
      (e) => e.name == summaryEngineStr,
      orElse: () => NoteSummaryEngine.aiMultimodal,
    );

    final primaryActionStr = json['stylusPrimaryBarrelAction'] as String? ?? json['primaryBarrelAction'] as String?;
    final primaryBarrelAction = primaryActionStr == 'selection'
        ? StylusBarrelAction.selectionLasso
        : StylusBarrelAction.values.firstWhere(
            (e) => e.name == primaryActionStr,
            orElse: () => StylusBarrelAction.strokeEraser,
          );

    final primaryTriggerStr = json['stylusPrimaryTriggerMode'] as String? ?? json['stylusTriggerMode'] as String?;
    final primaryTriggerMode = StylusTriggerMode.values.firstWhere(
      (e) => e.name == primaryTriggerStr,
      orElse: () => StylusTriggerMode.hold,
    );

    final secondaryActionStr = json['stylusSecondaryBarrelAction'] as String? ?? json['secondaryBarrelAction'] as String?;
    final secondaryBarrelAction = secondaryActionStr == 'selection'
        ? StylusBarrelAction.selectionLasso
        : StylusBarrelAction.values.firstWhere(
            (e) => e.name == secondaryActionStr,
            orElse: () => StylusBarrelAction.selectionLasso,
          );

    final secondaryTriggerStr = json['stylusSecondaryTriggerMode'] as String? ?? json['secondaryBarrelTriggerMode'] as String?;
    final secondaryTriggerMode = StylusTriggerMode.values.firstWhere(
      (e) => e.name == secondaryTriggerStr,
      orElse: () => StylusTriggerMode.hold,
    );

    final startupStr = json['startupBehavior'] as String?;
    final startupBehavior = AppStartupBehavior.values.firstWhere(
      (e) => e.name == startupStr,
      orElse: () => AppStartupBehavior.lastOpenedNote,
    );
    final decimalSepStr = json['decimalSeparator'] as String?;
    final decimalSeparator = DecimalSeparatorMode.values.firstWhere(
      (e) => e.name == decimalSepStr,
      orElse: () => DecimalSeparatorMode.comma,
    );

    final rawPenSlots = json['penSlots'] as List<dynamic>?;
    final List<PenSlotPreset> parsedPenSlots = <PenSlotPreset>[];
    if (rawPenSlots != null) {
      for (final item in rawPenSlots) {
        if (item is Map) {
          try {
            final map = Map<String, dynamic>.from(item);
            parsedPenSlots.add(PenSlotPreset.fromJson(map));
          } catch (_) {}
        }
      }
    }

    return AppSettingsState(
      activeThemeId: json['activeThemeId'] as String? ?? 'moscaro_cyan',
      customBgMode: json['customBgMode'] as String? ?? 'preset',
      customBgColorHex: json['customBgColorHex'] as String? ?? '#070B14',
      customGradStartHex: json['customGradStartHex'] as String? ?? '#0C1B2E',
      customGradEndHex: json['customGradEndHex'] as String? ?? '#060B12',
      customTextureType: json['customTextureType'] as String? ?? 'none',
      customImagePath: json['customImagePath'] as String?,
      customImageOpacity: (json['customImageOpacity'] as num?)?.toDouble() ?? 0.5,
      customThemes: parsedThemes,
      workspaceDirectoryPath: json['workspaceDirectoryPath'] as String?,
      blurSigma: (json['blurSigma'] as num?)?.toDouble() ?? 35.0,
      enableLiquidGlass: json['enableLiquidGlass'] as bool? ?? false,
      enableAuroraBorders: json['enableAuroraBorders'] as bool? ?? true,
      showTelemetryHud: json['showTelemetryHud'] as bool? ?? true,
      enableNativeRendering: json['enableNativeRendering'] as bool? ?? true,
      startupBehavior: startupBehavior,
      decimalSeparator: decimalSeparator,
      penSlots: parsedPenSlots,
      activePenSlotId: json['activePenSlotId'] as String?,
      lastEraserRadius: ((json['lastEraserRadius'] as num?)?.toDouble() ?? 24.0).clamp(8.0, 64.0),
      lastEraserMode: json['lastEraserMode'] as String? ?? 'stroke',
      lastEraseHighlighterOnly: json['lastEraseHighlighterOnly'] as bool? ?? false,
      gridSpacing: (json['gridSpacing'] as num?)?.toDouble() ?? 28.0,
      enableMouseGlow: json['enableMouseGlow'] as bool? ?? true,
      mouseGlowRadius: (json['mouseGlowRadius'] as num?)?.toDouble() ?? 120.0,
      defaultBackgroundType: json['defaultBackgroundType'] as String? ?? 'dotGrid',
      rdpSmoothingTolerance: (json['rdpSmoothingTolerance'] as num?)?.toDouble() ?? 0.35,
      pressureSensitivity: (json['pressureSensitivity'] as num?)?.toDouble() ?? 1.0,
      drawAndHoldDurationMs: json['drawAndHoldDurationMs'] as int? ?? 400,
      stylusPrimaryBarrelAction: primaryBarrelAction,
      stylusPrimaryTriggerMode: primaryTriggerMode,
      stylusSecondaryBarrelAction: secondaryBarrelAction,
      stylusSecondaryTriggerMode: secondaryTriggerMode,
      enableStylusHoverPreview: json['enableStylusHoverPreview'] as bool? ?? true,
      enablePalmRejection: json['enablePalmRejection'] as bool? ?? true,
      enableStylusOnlyDrawing: json['enableStylusOnlyDrawing'] as bool? ?? true,
      autoSwitchInputMode: json['autoSwitchInputMode'] as bool? ?? true,
      keepScreenAwake: json['keepScreenAwake'] as bool? ?? true,
      angleSnapStepDegrees: (json['angleSnapStepDegrees'] as num?)?.toDouble() ?? 15.0,
      inkSnapTolerance: (json['inkSnapTolerance'] as num?)?.toDouble() ?? 24.0,
      geminiApiKey: json['geminiApiKey'] as String? ?? '',
      selectedAiModelId: json['selectedAiModelId'] as String? ?? '',
      aiRagMode: json['aiRagMode'] as String? ?? 'localBm25',
      openAiApiKey: json['openAiApiKey'] as String? ?? '',
      claudeApiKey: json['claudeApiKey'] as String? ?? '',
      ollamaEndpointUrl: json['ollamaEndpointUrl'] as String? ?? '',
      activeAiModelId: json['activeAiModelId'] as String? ?? (json['defaultAiModel'] as String? ?? 'gemini-2.5-flash'),
      enableGemini: json['enableGemini'] as bool? ?? false,
      enableOpenAi: json['enableOpenAi'] as bool? ?? false,
      enableClaude: json['enableClaude'] as bool? ?? false,
      enableOllama: json['enableOllama'] as bool? ?? false,
      enableAiSidebar: json['enableAiSidebar'] as bool? ?? true,
      enableAiSelectionActions: json['enableAiSelectionActions'] as bool? ?? true,
      enableAiInlineCommands: json['enableAiInlineCommands'] as bool? ?? true,
      enableAiSocraticMode: json['enableAiSocraticMode'] as bool? ?? false,
      enableAiMermaidDiagrams: json['enableAiMermaidDiagrams'] as bool? ?? true,
      enableAiHandwritingOcr: json['enableAiHandwritingOcr'] as bool? ?? true,
      enableCloudAiFeatures: json['enableCloudAiFeatures'] as bool? ?? true,
      enableDeepNoteContext: json['enableDeepNoteContext'] as bool? ?? true,
      aiSidebarWidth: ((json['aiSidebarWidth'] as num?)?.toDouble() ?? 480.0).clamp(360.0, 840.0),
      aiSidebarFontSize: ((json['aiSidebarFontSize'] as num?)?.toDouble() ?? 15.0).clamp(12.0, 20.0),
      enablePdfAiActions: json['enablePdfAiActions'] as bool? ?? true,
      enablePdfAiSummarize: json['enablePdfAiSummarize'] as bool? ?? true,
      enablePdfAiExtractLatex: json['enablePdfAiExtractLatex'] as bool? ?? true,
      enablePdfAiExplainDiagram: json['enablePdfAiExplainDiagram'] as bool? ?? true,
      enablePdfAiFlashcards: json['enablePdfAiFlashcards'] as bool? ?? true,
      noteSummaryEngine: noteSummaryEngine,
    );
  }
}

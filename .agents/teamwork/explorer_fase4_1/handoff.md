# Relatorio de Handoff — Explorer Fase 4: Midia, Wakelock, Performance & Regras

Data: 2026-11-09
Autor: Explorer Fase 4 (Subagente aea33041b72642c1c0ba816e85049d63)
Destinatario: Worker Fase 4 / Orchestrator (d1aef1d4f70eb87aa1678bed825c6654)
Status: Completo (Hard Handoff)

---

## 1. Observation (Observacoes Diretas do Codigo e Ambiente)

### 1.1. C-10: Ingestao de Imagem sem Compressao no PromptInputBox & Bateria / Wakelock
- **Arquivo**: `app/lib/widgets/prompt_input_box.dart:205-236`
  ```dart
  Future<void> _pickImage() async {
    try {
      final path = await MediaSourcePickerSheet.show(context, title: 'Anexar Imagem para a IA');
      if (path != null && path.isNotEmpty) {
        final f = File(path);
        if (await f.exists()) {
          final bytes = await f.readAsBytes();
          if (bytes.isNotEmpty) {
            setState(() {
              _attachedImages.add((
                bytes: bytes,
                base64: base64Encode(bytes),
              ));
            });
  ```
  E em `_handlePaste()` (`prompt_input_box.dart:225-237`):
  ```dart
  Future<void> _handlePaste() async {
    try {
      final bytes = await Pasteboard.image;
      if (bytes != null && bytes.isNotEmpty) {
        setState(() {
          _attachedImages.add((
            bytes: bytes,
            base64: base64Encode(bytes),
          ));
        });
  ```
  Ambos os metodos executam `base64Encode(bytes)` diretamente na thread de UI principal sem invocar `MediaCompressionService.compressImageBytes`. Imagens de 5MB a 25MB (camera Galaxy S24 Ultra) causam congelamento de 1-2 segundos e risco de crash por esgotamento de memoria (OOM).
- **Arquivo**: `app/lib/services/media_compression_service.dart:40-57`
  Possui `MediaCompressionService.compressImageBytes(Uint8List rawBytes)` que executa `compute(_isolateProcessImage, ...)` em Isolate assincrono com downscale bilinear e codificacao otimizada. Retorna `CompressedMediaResult` com `dataUri` e estatisticas de dimensao.
- **Arquivo**: `app/lib/widgets/canvas_media_loading_pulse.dart:9-21`
  Implementa `CanvasMediaLoadingPulse` com animacao ciclica no padrao Moscaro v2 e zero emojis.
- **Arquivo**: `app/lib/services/screen_wakelock_service.dart:6-46`
  Implementa `ScreenWakelockService.instance` com `enable()`, `disable()` e `syncWithSetting(bool keepScreenAwake)`. Contudo, nao possui timeout de inatividade (5 minutos) nem tratamento de suspensao (`releaseOnPause`), mantendo a tela permanentemente ligada mesmo se o dispositivo for abandonado pelo usuario.

### 1.2. M-05: Colisao da Barra de Titulo no Windows Desktop
- **Arquivo**: `app/lib/widgets/home/home_scaffold.dart:162-168, 285-298`
  ```dart
  SafeArea(
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 16, 28, 8),
          child: HomeNavigationBar(...)
  ```
  Em `home_scaffold.dart:285-298`, `MoscaroWindowTitleBar` e posicionado com `Positioned(top: 0, left: 0, right: 0)`. No desktop Windows/Linux, `SafeArea.top` e 0. A barra customizada de 38px sobrepoe diretamente os 22px superiores da `HomeNavigationBar`.

### 1.3. M-09: Limite Excessivo de Texturas de GPU em Dispositivos Moveis & Viewport Culling
- **Arquivo**: `app/lib/widgets/canvas_layers.dart:366-370`
  ```dart
  class StrokePictureCache {
    static const double tileSize = 1024.0;
    static const int _maxBakesPerFrame = 3;
    static const int _maxGpuTextures = 128;
    static const double _maxTextureZoom = 1.35;
  ```
  `_maxGpuTextures = 128` constante estatica consome ate 512MB de VRAM de textura (128 tiles x 1024x1024 RGBA a 4MB por tile), elevando o risco de encerramento pelo OOM Killer do Android.
- **Arquivo**: `app/lib/widgets/canvas_cards_layer.dart:70-170`
  Ja implementa descarte espacial e viewport culling para cards (`_computeVisibleCardIds`, `_cullNotifier`, limiares de pan/zoom).
- **Arquivo**: `app/lib/widgets/canvas_layers.dart:404-410`
  `StrokePictureCache.drawViewportToCanvas` ja realiza viewport culling O(1) de tiles de tracos.
- **Arquivo**: `app/lib/widgets/home/home_devices_card.dart:25-33`
  Ja possui controle de pausa de animacao ociosa conectado a `DiagnosticsOverrideController.instance.pauseIdleAnimations`.

### 1.4. L-03: Suporte a Drag & Drop Nativo entre Apps (Split Screen) & Switch de Wakelock
- **Arquivo**: `app/lib/widgets/canvas_scaffold.dart:2102-2115`
  ```dart
  child: DropTarget(
    onDragDone: (detail) async {
      final localPos = detail.localPosition;
      final canvasPoint = (localPos - _panOffset) / _zoomScale;
      for (final file in detail.files) {
        final path = file.path;
        final lower = path.toLowerCase();
        if (lower.endsWith('.pdf')) {
          await _insertPdfCardFromPath(path, canvasPoint);
          break;
        } else if (lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.webp') || lower.endsWith('.gif')) {
          await _insertMediaCardFromPath(path, canvasPoint);
          break;
        }
      }
    },
  ```
  O `DropTarget` do pacote `desktop_drop: ^0.8.4` esta presente, mas confia exclusivamente em `file.path`. No Android/iPadOS em modo Split-Screen ou arrastando de apps de terceiros, `file.path` pode ser vazio ou apontar para um Content URI, enquanto `file.readAsBytes()` e o metodo universal garantido. Alem disso, nao ha indicador visual de hover durante o arraste (`onDragEntered` / `onDragExited`).
- **Arquivo**: `app/lib/widgets/settings_models.dart:279, 355, 484, 550, 682`
  O modelo `AppSettingsState` ja define o campo `keepScreenAwake: true`.
- **Arquivo**: `app/lib/widgets/settings_page_view.dart:907-941`
  O metodo `_buildCanvasSettings()` possui controles de Dot Grid e Glow do mouse, mas NAO possui o switch visual para `keepScreenAwake`.

### 1.5. L-04: Exportacao Rapida para Mobile (Share Sheet) & Purga de Icons
- **Arquivo**: `app/lib/widgets/pdf_card_floating_pill.dart:490-530`
  A exportacao de PDF invoca `FilePickerPlatform.instance.saveFile(...)`, que e voltado para desktop e abre dialogos modais de salvamento. Em dispositivos moveis (Android/iPadOS), o usuario necessita do Share Sheet nativo do sistema operacional (`ACTION_SEND` / `UIActivityViewController`) para enviar o PDF ou imagem renderizada diretamente a outros aplicativos.
- **Arquivo**: `app/lib/widgets/ai_sidebar.dart`
  Todos os icones foram migrados para `SvgIcon`.
- **Arquivo**: `app/lib/widgets/note_sidebar.dart:943` e `app/lib/widgets/zoom_hud_pill.dart:34, 61`
  Permanecem ocorrencias de `Icon(Icons...)` legadas.

### 1.6. L-05: Preservacao de Estado no Ciclo de Vida Mobile & Emojis no DevHub
- **Arquivo**: `app/lib/widgets/canvas_scaffold.dart`
  O estado `_CanvasHomeScreenState` NAO implementa `WidgetsBindingObserver` e NAO possui o metodo `didChangeAppLifecycleState`. Ao alternar de aplicativo ou receber chamadas no celular (`AppLifecycleState.paused` / `inactive`), saves pendentes no debounce de 400ms permanecem em memoria, arriscando perda de dados se o sistema operacional finalizar o processo.
- **Arquivo**: `app/lib/services/workspace_storage_service.dart:382-390`
  Possui o metodo `flushPendingSaves()` pronto para descarregar notas pendentes no disco imediatamente.
- **Arquivo**: `app/lib/dev_hub/dev_hub_server.dart:338, 340, 351, 362, 364, 589, 591, 592, 647, 648, 649, 650, 835`
  Foram identificados exatamente 13 emojis em strings de template HTML/Markdown. Uma varredura completa em `app/lib/` confirmou que estes sao os unicos emojis restantes no codigo-fonte.

### 1.7. L-06: Acessibilidade Tatil, Semantica Mobile & Modularidade
- **Arquivo**: `app/lib/main.dart:58-60`
  ```dart
  runApp(
    ValueListenableBuilder<Key>(
      valueListenable: rootKeyNotifier,
      builder: (context, key, _) {
        return ExcludeSemantics(
          child: ConNotesApp(key: key),
        );
      },
    ),
  );
  ```
  `ExcludeSemantics` envolve toda a aplicacao raiz `ConNotesApp`, silenciando completamente todos os servicos de acessibilidade (TalkBack, VoiceOver e leitores de tela), violando diretrizes de acessibilidade mobile.
- **Arquivo**: `app/lib/widgets/canvas_layers.dart:1-1233`
  Contem 9 classes publicas declaradas em um unico arquivo de 1.233 linhas (`TileSubChunk`, `CanvasTile`, `StrokePictureCache`, `FreehandOutlineRenderer`, `CommittedStrokesPainter`, `TransientStrokesPictureCache`, `TransientStrokesPainter`, `ActiveStrokePainter`, `NativeCanvasTextureLayer`), violando a regra de modularidade de 1 componente por arquivo.

---

## 2. Logic Chain (Cadeia de Raciocinio e Diagnostico)

1. **Compressao de Midia em Background Isolate (C-10)**:
   - *Premissa*: `prompt_input_box.dart` executa `base64Encode` de imagens no thread da UI (L216, L232).
   - *Efeito*: Imagens capturadas por cameras modernas (5MB a 25MB) causam travamentos perceptiveis e risco de OOM na UI de 120 FPS.
   - *Solucao*: Invocar `MediaCompressionService.compressImageBytes` com micro-indicador pulsante (`CanvasMediaLoadingPulse`) enquanto o processamento ocorre no Isolate em segundo plano.

2. **Wakelock Inteligente e Bateria (C-10 & L-03)**:
   - *Premissa*: `ScreenWakelockService` nao possui timeout nem monitoramento do ciclo de vida.
   - *Efeito*: A tela permanece ligada indefinidamente, drenando a bateria caso o usuario deixe o tablet sobre a mesa.
   - *Solucao*: Implementar temporizador de inatividade de 5 minutos resetado a cada interacao (`reportUserActivity()`) e liberacao automatica ao pausar a aplicacao. Adicionar o switch Moscaro v2 em `settings_page_view.dart`.

3. **Compensacao de Titulo no Windows Desktop (M-05)**:
   - *Premissa*: `MoscaroWindowTitleBar` tem 38px de altura no topo e `SafeArea.top` e 0 no desktop.
   - *Efeito*: `HomeNavigationBar` fica com seus botoes e titulos parcialmente cobertos pelo cabecalho da janela no Windows.
   - *Solucao*: Aplicar padding superior dinamico de 48px em `home_scaffold.dart` quando no desktop.

4. **Otimizacao de VRAM e Texturas GPU (M-09)**:
   - *Premissa*: `_maxGpuTextures` fixado em 128 pode alocar 512MB de VRAM. Em celulares com 4GB-8GB de RAM compartilhada, isso aciona o OOM killer.
   - *Efeito*: Crash da aplicacao durante sessoes longas com muitos tracos.
   - *Solucao*: Definir limite dinamico de 32 texturas (128MB) no mobile (`Platform.isAndroid || Platform.isIOS`) e 128 no desktop.

5. **Drag & Drop Resiliente em Split Screen (L-03)**:
   - *Premissa*: No Android/iPadOS, o arraste entre janelas frequentemente entrega objetos `XFile` cujo `file.path` e virtual ou inacessivel diretamente por `File(path)`.
   - *Efeito*: Falha silenciosa ao arrastar imagens de navegadores ou gerenciadores de arquivos para o canvas.
   - *Solucao*: Ler os bytes via `await file.readAsBytes()` e persistir em cache temporario antes de instanciar cards de PDF ou Midia, exibindo borda de realce ao passar sobre o canvas.

6. **Share Sheet Nativo para Exportacao Mobile (L-04)**:
   - *Premissa*: O dialogo `FilePicker.saveFile` e desenhado para sistemas com sistema de arquivos tradicional (Windows/Mac/Linux).
   - *Efeito*: No Android/iOS o fluxo e truncado ou restrito a pastas do app.
   - *Solucao*: Criar `MobileShareService` via canal de plataforma `connotes/share` com fallback resiliente para desktop.

7. **Preservacao de Estado e Ciclo de Vida (L-05)**:
   - *Premissa*: O Android pode destruir activities em background sem executar `dispose()`.
   - *Efeito*: Debounces pendentes em `WorkspaceStorageService` sao perdidos.
   - *Solucao*: Registrar `WidgetsBindingObserver` em `_CanvasHomeScreenState`. No evento `AppLifecycleState.paused` ou `inactive`, acionar imediatamente `flushPendingSaves()`, cancelar timers e desligar wakelock.

8. **Acessibilidade e Semantica (L-06)**:
   - *Premissa*: `ExcludeSemantics` no `main.dart:58` desativa a arvore semantica de todo o aplicativo.
   - *Efeito*: Nenhum elemento do conNotes e lido por leitores de tela (TalkBack/VoiceOver).
   - *Solucao*: Remover o `ExcludeSemantics` da raiz e mante-lo apenas sobre os CustomPainters de renderizacao de tinta de alta frequencia.

9. **Purga de Emojis e Modularidade (L-05 & L-06)**:
   - *Premissa*: 13 emojis em `dev_hub_server.dart` violam a regra Zero Emojis. 9 classes em `canvas_layers.dart` violam modularidade.
   - *Solucao*: Limpar todos os emojis e extrair os painters/renderizadores para arquivos dedicados reexportados por `canvas_layers.dart`.

---

## 3. Caveats (Ressalvas e Suposicoes)

1. **Compilacao Flutter em Ambiente Docker/Linux Headless**:
   - O binario `flutter` nao esta presente no PATH padrao desta maquina virtual (ambiente headless Linux focado em Rust core e ferramentas de analise de codigo).
   - Todos os 28 testes Rust (`cargo test`) em `connotes_core` executam e passam com 100% de sucesso.
   - As mudancas no codigo Dart devem ser mantidas sintaticamente perfeitas e sem dependencias externas novas nao registradas no `pubspec.yaml`.

2. **Compatibilidade do `desktop_drop`**:
   - `desktop_drop: ^0.8.4` esta presente em `pubspec.yaml` e no lockfile. A leitura resiliente com `file.readAsBytes()` previne incompatibilidades com Content URIs no Android.

3. **Canal de Plataforma para Share Sheet e Wakelock**:
   - Os servicos `ScreenWakelockService` e `MobileShareService` utilizam `MethodChannel` resilientes com bloco `try-catch` e fallback seguro para plataformas sem implementacao nativa compilada, garantindo zero crashes em desktop ou testes unitarios.

---

## 4. Conclusion & Estrategia Cirurgica para o Worker da Fase 4

A Fase 4 deve ser implementada seguindo o plano de 7 passos cirurgicos abaixo:

### Passo 1: Ingestao Assincrona no `PromptInputBox` (C-10)
- **Arquivo**: `app/lib/widgets/prompt_input_box.dart`
- **Importar**: `import '../services/media_compression_service.dart';`
- **Adicionar Estado**: `bool _isCompressing = false;`
- **Modificar `_pickImage()` e `_handlePaste()`**:
  Envolver o processamento em `setState(() => _isCompressing = true);` e utilizar:
  ```dart
  final compressed = await MediaCompressionService.compressImageBytes(bytes);
  if (compressed != null) {
    final base64Data = compressed.dataUri.split(',').last;
    setState(() {
      _attachedImages.add((bytes: bytes, base64: base64Data));
    });
  }
  ```
  No `build()`, se `_isCompressing == true`, exibir um card em miniatura com borda pulsante e indicador de carregamento discreto.

### Passo 2: Wakelock Inteligente com Timeout de 5 Minutos (C-10 & L-03)
- **Arquivo**: `app/lib/services/screen_wakelock_service.dart`
- Adicionar:
  ```dart
  Timer? _inactivityTimer;
  static const Duration inactivityTimeout = Duration(minutes: 5);
  bool _userSettingKeepAwake = true;

  void reportUserActivity() {
    if (!_userSettingKeepAwake) return;
    _inactivityTimer?.cancel();
    if (!_isEnabled) {
      enable();
    }
    _inactivityTimer = Timer(inactivityTimeout, () {
      disable();
    });
  }

  void releaseOnPause() {
    _inactivityTimer?.cancel();
    disable();
  }

  void resumeOnAppResume() {
    if (_userSettingKeepAwake) {
      reportUserActivity();
    }
  }
  ```
- **Arquivo**: `app/lib/widgets/settings_page_view.dart`
  Em `_buildCanvasSettings()`, adicionar o `SettingsToggleTile` para "Manter Tela Acesa Durante Anotações":
  ```dart
  SettingsToggleTile(
    title: 'Manter Tela Acesa Durante Anotações',
    description: 'Evita o desligamento da tela enquanto o canvas estiver em uso ativo.',
    value: widget.settings.keepScreenAwake,
    onChanged: (val) {
      widget.onUpdateSettings(widget.settings.copyWith(keepScreenAwake: val));
      ScreenWakelockService.instance.syncWithSetting(val);
    },
  ),
  ```

### Passo 3: Padding Superior no Desktop Windows (M-05)
- **Arquivo**: `app/lib/widgets/home/home_scaffold.dart:166-168`
  Substituir o padding estatico por:
  ```dart
  final bool isDesktop = !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
  final double topPadding = isDesktop ? 48.0 : 16.0;
  Padding(
    padding: EdgeInsets.fromLTRB(28, topPadding, 28, 8),
    child: HomeNavigationBar(...)
  )
  ```

### Passo 4: Limite Dinamico de VRAM de Texturas no Mobile (M-09)
- **Arquivo**: `app/lib/widgets/canvas_layers.dart:369` (ou `stroke_picture_cache.dart`)
  Substituir `static const int _maxGpuTextures = 128;` por:
  ```dart
  static int get _maxGpuTextures {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      return 32; // 128MB max no mobile para prevenir OOM
    }
    return 128;
  }
  ```

### Passo 5: Drag & Drop Resiliente em Split Screen (L-03)
- **Arquivo**: `app/lib/widgets/canvas_scaffold.dart:2102-2120`
  Adicionar deteccao segura por nome e bytes:
  ```dart
  onDragDone: (detail) async {
    final localPos = detail.localPosition;
    final canvasPoint = (localPos - _panOffset) / _zoomScale;
    for (final file in detail.files) {
      final name = file.name.toLowerCase();
      String path = file.path;
      if (path.isEmpty || !File(path).existsSync()) {
        final bytes = await file.readAsBytes();
        final tempDir = await getTemporaryDirectory();
        final tempFile = File('${tempDir.path}/drop_${DateTime.now().millisecondsSinceEpoch}_${file.name}');
        await tempFile.writeAsBytes(bytes);
        path = tempFile.path;
      }
      if (name.endsWith('.pdf')) {
        await _insertPdfCardFromPath(path, canvasPoint);
        break;
      } else if (name.endsWith('.png') || name.endsWith('.jpg') || name.endsWith('.jpeg') || name.endsWith('.webp') || name.endsWith('.gif')) {
        await _insertMediaCardFromPath(path, canvasPoint);
        break;
      }
    }
  },
  ```

### Passo 6: Exportacao Rapida para Mobile & Purga de Icons (L-04)
- **Arquivo Novo**: `app/lib/services/mobile_share_service.dart`
  Servico modular para acionar o Share Sheet nativo em dispositivos moveis (`MethodChannel('connotes/share')`) com fallback transparente para salvamento em arquivo no desktop.
- **Arquivo**: `app/lib/widgets/pdf_card_floating_pill.dart:490-535`
  Em plataformas moveis (`Platform.isAndroid || Platform.isIOS`), apos exportar para arquivo temporario, invocar `MobileShareService.instance.shareFile(...)`.
- **Purga de `Icons.`**:
  Substituir ocorrencias remanescentes em `zoom_hud_pill.dart` e `note_sidebar.dart` por `SvgIcon`.

### Passo 7: Ciclo de Vida Mobile & Purga de Emojis (L-05)
- **Arquivo**: `app/lib/widgets/canvas_scaffold.dart`
  Adicionar `WidgetsBindingObserver` ao `_CanvasHomeScreenState`:
  ```dart
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ...
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ...
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      WorkspaceStorageService.instance.flushPendingSaves();
      ScreenWakelockService.instance.releaseOnPause();
      _drawAndHoldTimer?.cancel();
      _eraseCommitTimer?.cancel();
    } else if (state == AppLifecycleState.resumed) {
      ScreenWakelockService.instance.resumeOnAppResume();
    }
  }
  ```
- **Arquivo**: `app/lib/dev_hub/dev_hub_server.dart`
  Substituir cirurgicamente todos os 13 emojis das linhas 338, 340, 351, 362, 364, 589, 591, 592, 647, 648, 649, 650 e 835 por rotulos textuais limpos (ex: `[STATUS: OK]`, `[CPU]`, `[GPU]`, `[PERF]`).

### Passo 8: Acessibilidade Mobile & Modularidade (L-06)
- **Arquivo**: `app/lib/main.dart:58-60`
  Remover o `ExcludeSemantics` ao redor de `ConNotesApp`:
  ```dart
  runApp(
    ValueListenableBuilder<Key>(
      valueListenable: rootKeyNotifier,
      builder: (context, key, _) {
        return ConNotesApp(key: key);
      },
    ),
  );
  ```
- **Arquivo**: `app/lib/widgets/canvas_layers.dart`
  Extrair as classes auxiliares (`FreehandOutlineRenderer`, `CanvasTile`, `StrokePictureCache`, `CommittedStrokesPainter`, `TransientStrokesPainter`, `ActiveStrokePainter`, `NativeCanvasTextureLayer`) para arquivos dedicados em `app/lib/widgets/` mantendo as re-exportacoes em `canvas_layers.dart`.

---

## 5. Verification Method (Metodo de Verificacao Independente)

O Worker da Fase 4 podera verificar de forma independente e confiavel o resultado atraves dos seguintes comandos:

1. **Rust Core Tests**:
   ```bash
   cd connotes_core && cargo test
   ```
   *Criterio de Aceitacao*: Todos os 28 testes devem passar (`28 passed; 0 failed`).

2. **Verificacao de Ausencia Total de Emojis**:
   ```bash
   python3 -c '
   import os, re
   emoji_pattern = re.compile(r"[\U00010000-\U0010ffff]|[\u2600-\u27bf]")
   found = []
   for root, _, files in os.walk("app/lib"):
       for file in files:
           if file.endswith(".dart"):
               p = os.path.join(root, file)
               with open(p, "r", encoding="utf-8", errors="ignore") as f:
                   for i, line in enumerate(f, 1):
                       m = emoji_pattern.findall(line)
                       if m:
                           found.append(f"{p}:{i}: {m}")
   if found:
       print("ERRO: Emojis detectados:\n" + "\n".join(found))
       exit(1)
   else:
       print("SUCESSO: Zero emojis detectados em app/lib!")
   '
   ```
   *Criterio de Aceitacao*: Saida `SUCESSO: Zero emojis detectados em app/lib!`.

3. **Verificacao de Wakelock e Ciclo de Vida**:
   Inspecionar `app/lib/widgets/canvas_scaffold.dart` garantindo a presenca de `WidgetsBindingObserver`, `flushPendingSaves()` e `releaseOnPause()`.

4. **Sincronizacao do Grafo Graphify**:
   ```bash
   export PATH="$HOME/.local/bin:$PATH" && graphify update .
   ```
   *Criterio de Aceitacao*: Grafo atualizado sem erros.

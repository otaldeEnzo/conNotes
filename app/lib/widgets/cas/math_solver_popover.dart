import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../../models/canvas_card_model.dart';
import '../../models/cas_models.dart';
import '../../services/cas/cas_ffi_service.dart';
import '../../services/cas/math_decimal_disambiguator.dart';
import '../../services/cas/math_hwr_model_manager.dart';
import '../../services/cas/math_vision_ai_service.dart';
import '../../services/settings_service.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../latex_stem_symbols_palette.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../svg_icon.dart';
import 'cas_card_formatter.dart';
import 'cas_hwr_alternatives_bar.dart';

/// Popover flutuante Moscaro v2 do Motor CAS Local.
/// Exibe o LaTeX reconhecido sempre editavel, seletor de operacao,
/// toggle angular RAD/DEG, resultado em LaTeX, passo a passo expansivel
/// e acoes para inserir no canvas ou copiar.
class MathSolverPopover extends StatefulWidget {
  final MathRecognitionResult recognition;
  final bool isRecognizing;
  final VoidCallback onClose;
  final VoidCallback? onRescan;
  final VoidCallback? onCropCanvasRegion;
  final VoidCallback? onRefineWithAi;
  final ValueChanged<String>? onAskAi;
  final ValueChanged<Offset>? onDragDelta;
  final ValueChanged<String>? onPlotExpression;
  final void Function({
    required String title,
    required String content,
    required bool isFullResolution,
  }) onInsertCard;

  const MathSolverPopover({
    super.key,
    required this.recognition,
    this.isRecognizing = false,
    required this.onClose,
    this.onRescan,
    this.onCropCanvasRegion,
    this.onRefineWithAi,
    this.onAskAi,
    this.onDragDelta,
    this.onPlotExpression,
    required this.onInsertCard,
  });

  @override
  State<MathSolverPopover> createState() => _MathSolverPopoverState();
}

enum _CasInputKind { empty, equation, matrix, numeric, symbolic }

class _MathSolverPopoverState extends State<MathSolverPopover> {
  late final TextEditingController _exprController;
  late final FocusNode _exprFocusNode;
  final ScrollController _scrollController = ScrollController();

  CasOperation _operation = CasOperation.auto;
  late CasAngleMode _angleMode;
  String _selectedVar = 'x';
  String _limitTarget = '0';
  String _limitDir = '';
  final TextEditingController _limitTargetController = TextEditingController(
    text: '0',
  );
  bool _showNumericResult = false;
  int _derivOrder = 1;
  String? _matrixOp;
  bool _taylorMode = false;
  final TextEditingController _evalPointController = TextEditingController();
  final List<String> _history = <String>[];
  CasSolveResult? _result;
  bool _stepsExpanded = false;
  bool _isEditingExpr = false;
  bool _showLatexPalette = false;
  bool _showHistory = false;
  bool _copied = false;
  bool _copiedText = false;
  bool _onnxInstalled = true;
  bool _isDownloadingOnnx = false;
  double _downloadProgress = 0.0;
  String? _downloadStatus;
  Timer? _debounce;

  static String _normalizeDisplayLatex(String raw) {
    final decimalSep = SettingsService.instance.currentSettings.decimalSeparator;
    return MathDecimalDisambiguator.normalizeDisplayLatex(raw, decimalSep);
  }

  @override
  void initState() {
    super.initState();
    _exprController = TextEditingController(
      text: _normalizeDisplayLatex(widget.recognition.latex),
    );
    _isEditingExpr = widget.recognition.latex.isEmpty &&
        widget.recognition.source == MathRecognitionSource.manual &&
        !widget.isRecognizing;
    _exprFocusNode = FocusNode()
      ..addListener(() {
        globalIsEditingText = _exprFocusNode.hasFocus;
        if (mounted) {
          setState(() {
            if (!_exprFocusNode.hasFocus) {
              _isEditingExpr = false;
            }
          });
        }
      });
    _angleMode = CasAngleMode.rad;
    _checkOnnxStatus();
    _solveNow();
  }

  Future<void> _checkOnnxStatus() async {
    final installed = await MathHwrModelManager.instance.isProfileInstalled(
      MathHwrModelProfile.handwrittenTexTellerInt8,
    );
    if (mounted) {
      setState(() => _onnxInstalled = installed);
    }
  }

  Future<void> _startOnnxDownload() async {
    if (_isDownloadingOnnx) return;
    setState(() {
      _isDownloadingOnnx = true;
      _downloadProgress = 0.0;
      _downloadStatus = 'Iniciando download...';
    });
    final ok = await MathHwrModelManager.instance.downloadModel(
      onProgress: (progress, status) {
        if (mounted) {
          setState(() {
            _downloadProgress = progress;
            _downloadStatus = status;
          });
        }
      },
    );
    if (mounted) {
      setState(() {
        _isDownloadingOnnx = false;
        _onnxInstalled = ok;
        _downloadStatus = ok ? null : 'Falha ao baixar modelo ONNX.';
      });
      if (ok) {
        widget.onRescan?.call();
      }
    }
  }

  @override
  void didUpdateWidget(covariant MathSolverPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recognition.latex != widget.recognition.latex ||
        !listEquals(
          oldWidget.recognition.alternatives,
          widget.recognition.alternatives,
        )) {
      _exprController.text = _normalizeDisplayLatex(widget.recognition.latex);
      _solveNow();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (_exprFocusNode.hasFocus) {
      globalIsEditingText = false;
    }
    _exprFocusNode.dispose();
    _exprController.dispose();
    _limitTargetController.dispose();
    _evalPointController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleSolve() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), _solveNow);
  }

  _CasInputKind _classifyInput(String text, CasSolveResult? res) {
    final t = text.trim();
    if (t.isEmpty) return _CasInputKind.empty;
    if (t.contains(r'\begin{matrix}') ||
        t.contains(r'\begin{pmatrix}') ||
        t.contains(r'\begin{bmatrix}') ||
        t.contains(r'\begin{vmatrix}') ||
        t.contains('[[')) {
      return _CasInputKind.matrix;
    }
    if (t.contains('=') ||
        t.contains('<') ||
        t.contains('>') ||
        t.contains(r'\le') ||
        t.contains(r'\ge') ||
        t.contains(r'\begin{cases}')) {
      return _CasInputKind.equation;
    }
    if (res != null && res.success && res.detectedVariables.isEmpty) {
      return _CasInputKind.numeric;
    }
    return _CasInputKind.symbolic;
  }

  void _recordHistory(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    _history.remove(t);
    _history.insert(0, t);
    if (_history.length > 5) {
      _history.removeLast();
    }
  }

  void _solveNow() {
    final text = _exprController.text.trim();
    var exprToSolve = text;
    var opToUse = _operation;

    if (text.isNotEmpty) {
      // Para operações de cálculo (Derivar, Integrar, Limite, Taylor), se a
      // entrada for uma definição de função (ex: y = 5.tan(5t) ou f(x) = ...),
      // extrai apenas o lado direito e prepara a expressão respeitando o separador decimal.
      final decimalSep = SettingsService.instance.currentSettings.decimalSeparator;
      String calcExpr = MathDecimalDisambiguator.prepareForCasSolver(
        text,
        decimalSep,
      );
      exprToSolve = calcExpr;
      if (_operation == CasOperation.differentiate ||
          _operation == CasOperation.integrate ||
          _operation == CasOperation.limit ||
          _taylorMode) {
        final fnMatch = RegExp(
          r'^[a-zA-Z](?:_[a-zA-Z0-9]+)?(?:\([a-zA-Z,\s]+\))?\s*=\s*(.+)$',
        ).firstMatch(calcExpr);
        if (fnMatch != null) {
          calcExpr = fnMatch.group(1)!.trim();
          exprToSolve = calcExpr;
        }
      }

      if (_matrixOp != null) {
        final isAlreadyDetBars =
            text.contains(r'\begin{vmatrix}') ||
            text.contains(r'\begin{Vmatrix}') ||
            text.startsWith('|') ||
            text.startsWith(r'\left|') ||
            text.startsWith(r'\lvert');
        if (_matrixOp == 'det' && isAlreadyDetBars) {
          exprToSolve = text;
        } else {
          var matExpr = text
              .replaceAll(r'\begin{vmatrix}', r'\begin{matrix}')
              .replaceAll(r'\end{vmatrix}', r'\end{matrix}')
              .replaceAll(r'\begin{Vmatrix}', r'\begin{matrix}')
              .replaceAll(r'\end{Vmatrix}', r'\end{matrix}')
              .trim();
          for (final prefix in const [r'\left|', r'\lvert', '|']) {
            if (matExpr.startsWith(prefix)) {
              matExpr = matExpr.substring(prefix.length).trim();
              break;
            }
          }
          for (final suffix in const [r'\right|', r'\rvert', '|']) {
            if (matExpr.endsWith(suffix)) {
              matExpr = matExpr
                  .substring(0, matExpr.length - suffix.length)
                  .trim();
              break;
            }
          }
          exprToSolve = '$_matrixOp($matExpr)';
        }
        opToUse = CasOperation.auto;
      } else if (_taylorMode) {
        exprToSolve = 'taylor($calcExpr, $_selectedVar, 0, 5)';
        opToUse = CasOperation.auto;
      } else if (_operation == CasOperation.differentiate && _derivOrder > 1) {
        exprToSolve = '\\frac{d^$_derivOrder}{d$_selectedVar^$_derivOrder}($calcExpr)';
        opToUse = CasOperation.auto;
      } else if (_operation == CasOperation.limit &&
          !calcExpr.contains(r'\lim') &&
          !calcExpr.startsWith('lim')) {
        final target = _limitTarget.trim().isEmpty ? '0' : _limitTarget.trim();
        exprToSolve = '\\lim_{$_selectedVar \\to $target$_limitDir} ($calcExpr)';
      }

      final evalPt = _evalPointController.text.trim();
      if (evalPt.isNotEmpty &&
          _matrixOp == null &&
          !_taylorMode &&
          _operation != CasOperation.limit &&
          !text.contains('=')) {
        exprToSolve = '($exprToSolve) | $_selectedVar = $evalPt';
      }
    }

    var res = CasFfiService.instance.solve(
      expression: exprToSolve,
      operation: opToUse,
      variable: _selectedVar,
      angleMode: _angleMode,
    );
    var nextVar = _selectedVar;
    if (res.detectedVariables.isNotEmpty &&
        !res.detectedVariables.contains(_selectedVar)) {
      nextVar = res.detectedVariables.first;
    }
    if (res.success && text.isNotEmpty) {
      _recordHistory(text);
    }
    if (mounted) {
      setState(() {
        _selectedVar = nextVar;
        _result = res;
      });
    }
  }

  void _startEditingExpr() {
    if (!_isEditingExpr) {
      setState(() => _isEditingExpr = true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_exprFocusNode.hasFocus) {
        _exprFocusNode.requestFocus();
      }
    });
  }

  void _insertSnippet(String snippet) {
    final text = _exprController.text;
    final sel = _exprController.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final nextText = text.replaceRange(start, end, snippet);
    _exprController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
    _startEditingExpr();
    _solveNow();
  }

  void _copyLatex() {
    final res = _result;
    final toCopy = (res != null && res.success && res.resultLatex.isNotEmpty)
        ? res.resultLatex
        : _exprController.text;
    Clipboard.setData(ClipboardData(text: toCopy));
    setState(() => _copied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  void _copyPlainText() {
    final res = _result;
    final toCopy = (res != null && res.success && res.resultPlain.isNotEmpty)
        ? res.resultPlain
        : _exprController.text;
    Clipboard.setData(ClipboardData(text: toCopy));
    setState(() => _copiedText = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedText = false);
    });
  }

  String _sourceLabel(MathRecognitionResult rec) {
    if (rec.engine == 'hybrid_vision_ai') return 'IA Visual';
    if (rec.engine == 'rust_ort_online_hmer') return 'Online HMER';
    if (rec.engine == 'rust_ort_texteller') return 'TexTeller INT8';
    if (rec.engine == 'rust_ort_pix2text') return 'Pix2Text MFR';
    if (rec.engine == 'rust_ort_unimernet') return 'UniMERNet';
    if (rec.engine == 'rust_ort_mathwriting') return 'MathWriting';
    if (rec.engine == 'rust_ort_onnx') return 'ONNX Local';
    switch (rec.source) {
      case MathRecognitionSource.card:
        return 'Card';
      case MathRecognitionSource.handwriting:
        return 'Manuscrito';
      case MathRecognitionSource.image:
        return 'Imagem/PDF';
      case MathRecognitionSource.mixed:
        return 'Hibrido';
      case MathRecognitionSource.manual:
        return 'Manual';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final isLight = MoscaroTokens.isLight;
    final res = _result;
    final bool hasDetectedDeg =
        widget.recognition.detectedDegrees || (res?.detectedDegrees ?? false);

    final screenSize = MediaQuery.sizeOf(context);
    final maxW = math.min(440.0, math.max(240.0, screenSize.width - 24.0));
    final maxH = math.min(540.0, math.max(240.0, screenSize.height - 48.0));

    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
        child: MoscaroSleekScrollbar(
          controller: _scrollController,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header (arrastavel para mover o popover)
                MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: (details) => widget.onDragDelta?.call(details.delta),
                    child: Row(
                      children: [
                        SvgIcon(name: 'cas_math', size: 17, color: accent),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Motor CAS Local',
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: TextStyle(
                              color: MoscaroTokens.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _BadgePill(
                          text: _sourceLabel(widget.recognition),
                          color: MoscaroTokens.textSecondary,
                          filled: false,
                        ),
                        if (hasDetectedDeg) ...[
                          const SizedBox(width: 5),
                          _BadgePill(
                            text: 'Graus (°)',
                            color: accent,
                            filled: true,
                          ),
                        ],
                        const SizedBox(width: 6),
                        _AngleModeToggle(
                          mode: _angleMode,
                          accent: accent,
                          onChanged: (next) {
                            setState(() => _angleMode = next);
                            _solveNow();
                          },
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () => setState(() => _showLatexPalette = !_showLatexPalette),
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: Tooltip(
                              message: 'Simbolos e atalhos LaTeX',
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: _showLatexPalette
                                      ? accent.withValues(alpha: 0.2)
                                      : accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: _showLatexPalette
                                        ? accent.withValues(alpha: 0.6)
                                        : accent.withValues(alpha: 0.35),
                                    width: 0.7,
                                  ),
                                ),
                                child: SvgIcon(
                                  name: 'plus',
                                  size: 13.5,
                                  color: accent,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (widget.onCropCanvasRegion != null) ...[
                          GestureDetector(
                            onTap: widget.onCropCanvasRegion,
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Tooltip(
                                message: 'Recortar regiao do canvas',
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: accent.withValues(alpha: 0.35),
                                      width: 0.7,
                                    ),
                                  ),
                                  child: SvgIcon(
                                    name: 'select',
                                    size: 13.5,
                                    color: accent,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (_history.isNotEmpty) ...[
                          GestureDetector(
                            onTap: () => setState(() => _showHistory = !_showHistory),
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Tooltip(
                                message: 'Historico recente',
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: _showHistory
                                        ? accent.withValues(alpha: 0.22)
                                        : accent.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: _showHistory
                                          ? accent.withValues(alpha: 0.6)
                                          : accent.withValues(alpha: 0.3),
                                      width: 0.7,
                                    ),
                                  ),
                                  child: SvgIcon(
                                    name: 'clock',
                                    size: 13.5,
                                    color: accent,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (widget.onRefineWithAi != null &&
                            MathVisionAiService.instance.isVisionAiAvailable &&
                            (widget.recognition.source == MathRecognitionSource.handwriting ||
                                widget.recognition.source == MathRecognitionSource.image)) ...[
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: widget.onRefineWithAi,
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Tooltip(
                                message: 'Refinar reconhecimento com IA Visual',
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: accent.withValues(alpha: 0.35),
                                      width: 0.7,
                                    ),
                                  ),
                                  child: SvgIcon(
                                    name: 'sparkles',
                                    size: 13.5,
                                    color: accent,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (widget.onRescan != null) ...[
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: widget.onRescan,
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Tooltip(
                                message: 'Re-escanear regiao',
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: SvgIcon(
                                    name: 'refresh',
                                    size: 14,
                                    color: MoscaroTokens.iconInactive,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: widget.onClose,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: SvgIcon(
                                name: 'close',
                                size: 15,
                                color: MoscaroTokens.iconInactive,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                if ((widget.recognition.source == MathRecognitionSource.handwriting ||
                        widget.recognition.source == MathRecognitionSource.image) &&
                    !_onnxInstalled) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: accent.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _isDownloadingOnnx
                                    ? (_downloadStatus ?? 'Baixando TexTeller INT8...')
                                    : (_downloadStatus ??
                                        'Modelo TexTeller INT8 (~285 MB, manuscrito + PDF)'),
                                style: TextStyle(
                                  color: MoscaroTokens.textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: _isDownloadingOnnx ? null : _startOnnxDownload,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  _isDownloadingOnnx
                                      ? '${(_downloadProgress * 100).round()}%'
                                      : 'Baixar ONNX',
                                  style: TextStyle(
                                    color: accent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_isDownloadingOnnx) ...[
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: _downloadProgress.clamp(0.0, 1.0),
                              minHeight: 3,
                              backgroundColor: Colors.white12,
                              valueColor: AlwaysStoppedAnimation<Color>(accent),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                if (widget.isRecognizing) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Reconhecendo expressao com modelo local...',
                          style: TextStyle(color: accent, fontSize: 11.5),
                        ),
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            backgroundColor: Colors.white12,
                            valueColor: AlwaysStoppedAnimation<Color>(accent),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                if (widget.recognition.error != null &&
                    widget.recognition.error!.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: MoscaroTokens.auroraAmber.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: MoscaroTokens.auroraAmber.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      widget.recognition.error!,
                      style: TextStyle(
                        color: MoscaroTokens.auroraAmber,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],

                // LaTeX renderizado por padrao; ao clicar/focar alterna para edicao em codigo
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _startEditingExpr,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: isLight
                          ? Colors.black.withValues(alpha: 0.04)
                          : Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _exprFocusNode.hasFocus
                            ? accent.withValues(alpha: 0.7)
                            : (isLight
                                ? MoscaroTokens.borderSubtle
                                : MoscaroTokens.borderGlow),
                      ),
                    ),
                    child: _isEditingExpr || _exprFocusNode.hasFocus || _exprController.text.trim().isEmpty
                        ? TextField(
                            controller: _exprController,
                            focusNode: _exprFocusNode,
                            onChanged: (_) => _scheduleSolve(),
                            onTapOutside: (_) => _exprFocusNode.unfocus(),
                            onSubmitted: (_) {
                              _exprFocusNode.unfocus();
                              _solveNow();
                            },
                            maxLines: 3,
                            minLines: 1,
                            style: TextStyle(
                              color: MoscaroTokens.textPrimary,
                              fontSize: 13,
                              fontFamily: 'monospace',
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              hintText: r'Ex: x^2 - 5x + 6 = 0, \int_0^1 x^2 dx, dist(0,0,3,4)',
                              hintStyle: TextStyle(
                                color: MoscaroTokens.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          )
                        : MouseRegion(
                            cursor: SystemMouseCursors.text,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: _safeTex(
                                _exprController.text.trim(),
                                color: MoscaroTokens.textPrimary,
                                fontSize: 15,
                              ),
                            ),
                          ),
                  ),
                ),

                Builder(
                  builder: (context) {
                    final decimalSep =
                        SettingsService.instance.currentSettings.decimalSeparator;
                    final primaryDisplay =
                        _normalizeDisplayLatex(widget.recognition.latex);
                    final effectiveAlternatives = <String>[];
                    void addAlt(String rawAlt) {
                      final normalizedAlt = _normalizeDisplayLatex(rawAlt);
                      if (normalizedAlt.isNotEmpty &&
                          !effectiveAlternatives.contains(normalizedAlt)) {
                        effectiveAlternatives.add(normalizedAlt);
                      }
                    }

                    for (final alt in widget.recognition.alternatives) {
                      addAlt(alt);
                    }
                    final extraVariants =
                        MathDecimalDisambiguator.generateCandidateVariants(
                          _exprController.text,
                          decimalSep,
                          StrokePunctuationProfile.empty,
                        );
                    for (final (variantLatex, _) in extraVariants) {
                      if (variantLatex != _exprController.text.trim()) {
                        addAlt(variantLatex);
                      }
                    }
                    if (effectiveAlternatives.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return CasHwrAlternativesBar(
                      activeLatex: _exprController.text,
                      primaryLatex: primaryDisplay,
                      alternatives: effectiveAlternatives,
                      accent: accent,
                      isLight: isLight,
                      onSelect: (selectedLatex) {
                        setState(() {
                          _exprController.text = selectedLatex;
                          _isEditingExpr = false;
                        });
                        _solveNow();
                      },
                    );
                  },
                ),

                if (_showLatexPalette) ...[
                  const SizedBox(height: 8),
                  LatexStemSymbolsPalette(
                    onSelectSymbol: (snippet) {
                      _insertSnippet(snippet);
                    },
                    onClose: () => setState(() => _showLatexPalette = false),
                  ),
                ],
                const SizedBox(height: 8),

                // Seletor rapido de operacao (contextual ao tipo de input)
                Builder(
                  builder: (context) {
                    final kind = _classifyInput(_exprController.text, res);
                    if (kind == _CasInputKind.empty) {
                      return const SizedBox.shrink();
                    }
                    if (kind == _CasInputKind.matrix) {
                      return Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final mOp in const <(String?, String)>[
                            (null, 'Auto'),
                            ('det', 'Determinante'),
                            ('inv', 'Inversa'),
                            ('transpose', 'Transposta'),
                            ('rref', 'RREF'),
                            ('eigenvalues', 'Autovalores'),
                          ])
                            GestureDetector(
                              onTap: () {
                                setState(() {
                                  _matrixOp = mOp.$1;
                                  _taylorMode = false;
                                  _operation = CasOperation.auto;
                                });
                                _solveNow();
                              },
                              child: _BadgePill(
                                text: mOp.$2,
                                color: accent,
                                filled: _matrixOp == mOp.$1,
                              ),
                            ),
                        ],
                      );
                    }

                    final ops = switch (kind) {
                      _CasInputKind.equation => const <(CasOperation, String)>[
                        (CasOperation.auto, 'Auto'),
                        (CasOperation.solve, 'Resolver'),
                        (CasOperation.simplify, 'Simplificar'),
                        (CasOperation.differentiate, 'Derivar'),
                        (CasOperation.integrate, 'Integrar'),
                        (CasOperation.limit, 'Limite'),
                      ],
                      _CasInputKind.numeric => const <(CasOperation, String)>[
                        (CasOperation.auto, 'Auto'),
                        (CasOperation.factor, 'Fatorar'),
                      ],
                      _ => const <(CasOperation, String)>[
                        (CasOperation.auto, 'Auto'),
                        (CasOperation.simplify, 'Simplificar'),
                        (CasOperation.expand, 'Expandir'),
                        (CasOperation.factor, 'Fatorar'),
                        (CasOperation.differentiate, 'Derivar'),
                        (CasOperation.integrate, 'Integrar'),
                        (CasOperation.limit, 'Limite'),
                      ],
                    };

                    return Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final entry in ops)
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _matrixOp = null;
                                _taylorMode = false;
                                _operation = entry.$1;
                              });
                              _solveNow();
                            },
                            child: _BadgePill(
                              text: entry.$2,
                              color: accent,
                              filled: !_taylorMode && _operation == entry.$1,
                            ),
                          ),
                        if (kind == _CasInputKind.symbolic)
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _matrixOp = null;
                                _taylorMode = !_taylorMode;
                                if (_taylorMode) {
                                  _operation = CasOperation.auto;
                                }
                              });
                              _solveNow();
                            },
                            child: _BadgePill(
                              text: 'Taylor',
                              color: accent,
                              filled: _taylorMode,
                            ),
                          ),
                      ],
                    );
                  },
                ),
                if (_operation == CasOperation.differentiate &&
                    !_taylorMode &&
                    _matrixOp == null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Ordem:',
                        style: TextStyle(
                          color: MoscaroTokens.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      for (final order in const <int>[1, 2, 3])
                        GestureDetector(
                          onTap: () {
                            setState(() => _derivOrder = order);
                            _solveNow();
                          },
                          child: _BadgePill(
                            text: '${order}a',
                            color: accent,
                            filled: _derivOrder == order,
                          ),
                        ),
                    ],
                  ),
                ],
                if (_classifyInput(_exprController.text, res) ==
                        _CasInputKind.symbolic &&
                    _operation != CasOperation.limit &&
                    !_taylorMode) ...[
                  const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$_selectedVar =',
                        style: TextStyle(
                          color: MoscaroTokens.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 64,
                        height: 24,
                        child: TextField(
                          controller: _evalPointController,
                          onChanged: (_) => _scheduleSolve(),
                          style: TextStyle(
                            color: MoscaroTokens.textPrimary,
                            fontSize: 11.5,
                            fontFamily: 'monospace',
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            hintText: 'ponto',
                            hintStyle: TextStyle(
                              color: MoscaroTokens.textMuted,
                              fontSize: 11,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: MoscaroTokens.borderSubtle,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: accent.withValues(alpha: 0.7),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_history.length > 1) ...[
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Text(
                          'Recentes:',
                          style: TextStyle(
                            color: MoscaroTokens.textMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 6),
                        for (final item in _history.skip(1)) ...[
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _exprController.text = item;
                                _matrixOp = null;
                                _taylorMode = false;
                                _isEditingExpr = false;
                              });
                              _solveNow();
                            },
                            child: _BadgePill(
                              text: item.length > 18
                                  ? '${item.substring(0, 18)}...'
                                  : item,
                              color: accent,
                              filled: false,
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                      ],
                    ),
                  ),
                ],
                if (_operation == CasOperation.limit) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '$_selectedVar →',
                        style: TextStyle(
                          color: MoscaroTokens.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      for (final preset in const <(String, String)>[
                        ('0', '0'),
                        ('1', '1'),
                        (r'\infty', '∞'),
                        (r'-\infty', '-∞'),
                      ])
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              _limitTarget = preset.$1;
                              _limitTargetController.text = preset.$1;
                            });
                            _solveNow();
                          },
                          child: _BadgePill(
                            text: preset.$2,
                            color: accent,
                            filled: _limitTarget == preset.$1,
                          ),
                        ),
                      SizedBox(
                        width: 56,
                        height: 24,
                        child: TextField(
                          controller: _limitTargetController,
                          onChanged: (val) {
                            _limitTarget = val;
                            _scheduleSolve();
                          },
                          style: TextStyle(
                            color: MoscaroTokens.textPrimary,
                            fontSize: 11.5,
                            fontFamily: 'monospace',
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            hintText: 'val',
                            hintStyle: TextStyle(
                              color: MoscaroTokens.textMuted,
                              fontSize: 11,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: MoscaroTokens.borderSubtle,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: accent.withValues(alpha: 0.7),
                              ),
                            ),
                          ),
                        ),
                      ),
                      for (final dir in const <(String, String)>[
                        ('', '±'),
                        ('^{+}', '+'),
                        ('^{-}', '-'),
                      ])
                        GestureDetector(
                          onTap: () {
                            setState(() => _limitDir = dir.$1);
                            _solveNow();
                          },
                          child: _BadgePill(
                            text: dir.$2,
                            color: accent,
                            filled: _limitDir == dir.$1,
                          ),
                        ),
                    ],
                  ),
                ],
                if (res != null && res.detectedVariables.length > 1) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Variavel:',
                        style: TextStyle(
                          color: MoscaroTokens.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      for (final v in res.detectedVariables)
                        GestureDetector(
                          onTap: () {
                            setState(() => _selectedVar = v);
                            _solveNow();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: _selectedVar == v
                                  ? accent.withValues(alpha: 0.2)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _selectedVar == v
                                    ? accent.withValues(alpha: 0.7)
                                    : MoscaroTokens.borderSubtle,
                              ),
                            ),
                            child: Text(
                              v,
                              style: TextStyle(
                                color: _selectedVar == v
                                    ? accent
                                    : MoscaroTokens.textSecondary,
                                fontSize: 11,
                                fontWeight: _selectedVar == v
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),

                // Painel de Resultado
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isLight
                        ? Colors.black.withValues(alpha: 0.035)
                        : Colors.white.withValues(alpha: 0.045),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: (res != null && res.success)
                          ? accent.withValues(alpha: 0.35)
                          : MoscaroTokens.borderSubtle,
                    ),
                  ),
                  child: _buildResultBody(res, accent),
                ),

                // Secao expansivel "Passo a passo"
                if (res != null && res.steps.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: () =>
                        setState(() => _stepsExpanded = !_stepsExpanded),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: isLight
                              ? Colors.black.withValues(alpha: 0.03)
                              : Colors.white.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            SvgIcon(
                              name: 'steps_list',
                              size: 14,
                              color: accent,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              'Passo a passo (${res.steps.length})',
                              style: TextStyle(
                                color: MoscaroTokens.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            SvgIcon(
                              name: _stepsExpanded ? 'chevron_up' : 'chevron_down',
                              size: 14,
                              color: MoscaroTokens.iconInactive,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_stepsExpanded)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (int i = 0; i < res.steps.length; i++)
                            Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: isLight
                                    ? Colors.black.withValues(alpha: 0.025)
                                    : Colors.white.withValues(alpha: 0.03),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: MoscaroTokens.borderSubtle,
                                  width: 0.8,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${i + 1}. ${res.steps[i].title}',
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (res.steps[i].explanation.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      res.steps[i].explanation,
                                      style: TextStyle(
                                        color: MoscaroTokens.textSecondary,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                  if (res.steps[i].latex.isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: _safeTex(
                                        res.steps[i].latex,
                                        fontSize: 13.5,
                                        color: MoscaroTokens.textPrimary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                ],

                const SizedBox(height: 10),
                // Rodape de acoes
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    if (widget.onCropCanvasRegion != null)
                      _ActionChipButton(
                        iconName: 'select',
                        label: 'Recortar regiao',
                        accent: accent,
                        primary: _exprController.text.trim().isEmpty,
                        onTap: widget.onCropCanvasRegion!,
                      ),
                    _ActionChipButton(
                      iconName: 'copy_code',
                      label: _copied ? 'Copiado' : 'Copiar LaTeX',
                      accent: accent,
                      primary: false,
                      onTap: _copyLatex,
                    ),
                    _ActionChipButton(
                      iconName: 'copy',
                      label: _copiedText ? 'Copiado' : 'Copiar Texto',
                      accent: accent,
                      primary: false,
                      onTap: _copyPlainText,
                    ),
                    if (widget.onAskAi != null &&
                        _exprController.text.trim().isNotEmpty)
                      _ActionChipButton(
                        iconName: 'sparkles',
                        label: 'Perguntar a IA',
                        accent: accent,
                        primary: false,
                        onTap: () {
                          final expr = _exprController.text.trim();
                          final ans = (res != null && res.success)
                              ? (res.resultPlain.isNotEmpty
                                  ? res.resultPlain
                                  : res.resultLatex)
                              : '';
                          final prompt = ans.isNotEmpty
                              ? 'Explique passo a passo esta expressao e seu resultado:\nExpressao: $expr\nResultado: $ans'
                              : 'Ajude-me a resolver esta expressao: $expr';
                          widget.onAskAi?.call(prompt);
                        },
                      ),
                    if (widget.onPlotExpression != null)
                      _ActionChipButton(
                        iconName: 'activity',
                        label: 'Plotar',
                        accent: accent,
                        primary: false,
                        onTap: () {
                          final expr = _exprController.text.trim();
                          widget.onPlotExpression?.call(expr);
                        },
                      ),
                    if (res != null && res.success) ...[
                      _ActionChipButton(
                        iconName: 'insert_card',
                        label: 'Inserir Resultado',
                        accent: accent,
                        primary: false,
                        onTap: () {
                          widget.onInsertCard(
                            title: 'Resultado CAS',
                            content: CasCardFormatter.formatResultContent(res),
                            isFullResolution: false,
                          );
                        },
                      ),
                      _ActionChipButton(
                        iconName: 'insert_card',
                        label: 'Inserir Resolucao',
                        accent: accent,
                        primary: true,
                        onTap: () {
                          widget.onInsertCard(
                            title: 'Resolucao CAS',
                            content:
                                CasCardFormatter.formatResolutionContent(res),
                            isFullResolution: true,
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ],
            ),
            ),
          ),
        ),
      ).moscaroV2(
        borderRadius: 18,
        borderColor: accent.withValues(alpha: 0.35),
        padding: const EdgeInsets.all(14),
      ),
    );
  }

  String _formatFriendlyCasError(String raw) {
    var msg = raw.trim();
    if (msg.isEmpty) return 'Nao foi possivel interpretar a expressao.';

    const tokenLabels = <String, String>{
      'LBracket': '"["',
      'RBracket': '"]"',
      'LBrace': '"{"',
      'RBrace': '"}"',
      'LParen': '"("',
      'RParen': '")"',
      'Plus': '"+"',
      'Minus': '"-"',
      'Star': '"*"',
      'Slash': '"/"',
      'Caret': '"^"',
      'Eq': '"="',
      'Comma': '","',
      'Semicolon': '";"',
      'Pipe': '"|"',
    };

    msg = msg.replaceAllMapped(RegExp(r'Some\(([^)]+)\)'), (m) => m.group(1)!);
    msg = msg.replaceAllMapped(RegExp(r'Ident\("([^"]+)"\)'), (m) => '"${m.group(1)}"');
    msg = msg.replaceAllMapped(RegExp(r'Num\(([^)]+)\)'), (m) => m.group(1)!);
    for (final entry in tokenLabels.entries) {
      msg = msg.replaceAll(entry.key, entry.value);
    }

    if (msg.startsWith('Token inesperado proximo a ')) {
      final tok = msg.substring('Token inesperado proximo a '.length);
      return 'Sintaxe invalida proximo a $tok. Toque na formula acima para ajustar.';
    }
    if (msg.startsWith('Esperado ')) {
      return '$msg. Verifique se todos os parenteses e chaves estao fechados.';
    }
    if (msg.contains('Fim inesperado da expressao')) {
      return 'Expressao incompleta — verifique o final da formula.';
    }
    if (msg.startsWith('Caractere nao suportado:')) {
      final ch = msg.substring('Caractere nao suportado:'.length).trim();
      return 'Simbolo $ch nao suportado no calculo. Remova ou substitua na formula acima.';
    }
    return msg;
  }

  Widget _buildResultBody(CasSolveResult? res, Color accent) {
    if (_exprController.text.trim().isEmpty) {
      return Text(
        'Digite uma expressao matematica acima ou abra a paleta (+) para inserir simbolos.',
        style: TextStyle(color: MoscaroTokens.textMuted, fontSize: 12),
      );
    }
    if (res == null) {
      return Text(
        'Aguardando expressao...',
        style: TextStyle(color: MoscaroTokens.textSecondary, fontSize: 12),
      );
    }
    if (!res.success) {
      return Text(
        _formatFriendlyCasError(
          res.error ?? 'Nao foi possivel resolver a expressao.',
        ),
        style: TextStyle(
          color: MoscaroTokens.auroraAmber,
          fontSize: 12,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Resultado',
              style: TextStyle(
                color: MoscaroTokens.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            if (res.numericValue != null &&
                res.numericValue != res.resultLatex &&
                res.numericValue != res.resultPlain) ...[
              GestureDetector(
                onTap: () =>
                    setState(() => _showNumericResult = !_showNumericResult),
                child: _BadgePill(
                  text: _showNumericResult ? 'Decimal' : 'Exato',
                  color: accent,
                  filled: _showNumericResult,
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (res.resultLatex.trim().isNotEmpty) ...[
              GestureDetector(
                onTap: () {
                  setState(() {
                    _exprController.text = res.resultLatex;
                    _operation = CasOperation.auto;
                    _showNumericResult = false;
                    _isEditingExpr = false;
                  });
                  _solveNow();
                },
                child: _BadgePill(
                  text: 'Usar',
                  color: accent,
                  filled: false,
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (res.usedNumericFallback)
              _BadgePill(
                text: 'Numerico (Camada 2)',
                color: accent,
                filled: true,
              ),
          ],
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: _safeTex(
            (_showNumericResult && res.numericValue != null)
                ? res.numericValue!
                : res.resultLatex,
            fontSize: 17,
            color: MoscaroTokens.textPrimary,
          ),
        ),
        if (res.numericValue != null &&
            res.numericValue != res.resultLatex &&
            res.numericValue != res.resultPlain) ...[
          const SizedBox(height: 4),
          Text(
            '≈ ${res.numericValue}',
            style: TextStyle(
              color: MoscaroTokens.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ],
    );
  }

  Widget _safeTex(String tex, {required double fontSize, required Color color}) {
    if (tex.trim().isEmpty) {
      return Text(' ', style: TextStyle(color: color, fontSize: fontSize));
    }
    return Math.tex(
      tex,
      mathStyle: MathStyle.display,
      textStyle: TextStyle(color: color, fontSize: fontSize),
      onErrorFallback: (_) => SelectableText(
        tex,
        style: TextStyle(
          color: color,
          fontSize: fontSize * 0.85,
          fontFamily: 'monospace',
        ),
      ),
    );
  }
}

class _AngleModeToggle extends StatelessWidget {
  final CasAngleMode mode;
  final Color accent;
  final ValueChanged<CasAngleMode> onChanged;

  const _AngleModeToggle({
    required this.mode,
    required this.accent,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: MoscaroTokens.isLight
            ? Colors.black.withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: MoscaroTokens.borderSubtle, width: 0.7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSegment('RAD', CasAngleMode.rad),
          _buildSegment('DEG', CasAngleMode.deg),
        ],
      ),
    );
  }

  Widget _buildSegment(String label, CasAngleMode target) {
    final active = mode == target;
    return GestureDetector(
      onTap: () => onChanged(target),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: active ? accent.withValues(alpha: 0.22) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? accent : MoscaroTokens.textSecondary,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _BadgePill extends StatelessWidget {
  final String text;
  final Color color;
  final bool filled;

  const _BadgePill({
    required this.text,
    required this.color,
    required this.filled,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: filled ? color.withValues(alpha: 0.16) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 0.8),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ActionChipButton extends StatelessWidget {
  final String iconName;
  final String label;
  final Color accent;
  final bool primary;
  final VoidCallback onTap;

  const _ActionChipButton({
    required this.iconName,
    required this.label,
    required this.accent,
    required this.primary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = primary ? accent : MoscaroTokens.textPrimary;
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: primary
                ? accent.withValues(alpha: 0.18)
                : (MoscaroTokens.isLight
                    ? Colors.black.withValues(alpha: 0.05)
                    : Colors.white.withValues(alpha: 0.06)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: primary
                  ? accent.withValues(alpha: 0.65)
                  : MoscaroTokens.borderSubtle,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgIcon(name: iconName, size: 13, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:math' as math;
import 'dart:ui';
import '../../models/cas_models.dart';
import '../../widgets/settings_models.dart';
import 'cas_ffi_service.dart';

/// Perfil de pontuação manuscrita extraído da geometria física dos traços.
class StrokePunctuationProfile {
  final int commaCount;
  final int dotCount;
  final bool hasStrokeEvidence;
  /// Sequência ordenada da esquerda para a direita: `true` = vírgula, `false` = ponto.
  final List<bool> isCommaSequence;

  const StrokePunctuationProfile({
    required this.commaCount,
    required this.dotCount,
    required this.hasStrokeEvidence,
    this.isCommaSequence = const [],
  });

  static const StrokePunctuationProfile empty = StrokePunctuationProfile(
    commaCount: 0,
    dotCount: 0,
    hasStrokeEvidence: false,
    isCommaSequence: [],
  );
}

class _StrokeStats {
  final double left;
  final double top;
  final double right;
  final double bottom;
  final double width;
  final double height;
  final double pathLength;
  final Offset center;

  const _StrokeStats({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.width,
    required this.height,
    required this.pathLength,
    required this.center,
  });

  factory _StrokeStats.fromPoints(List<Offset> pts) {
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    var len = 0.0;
    for (var i = 0; i < pts.length; i++) {
      final p = pts[i];
      if (p.dx < minX) minX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy > maxY) maxY = p.dy;
      if (i > 0) {
        len += (p - pts[i - 1]).distance;
      }
    }
    final w = (maxX - minX).clamp(0.0, double.infinity);
    final h = (maxY - minY).clamp(0.0, double.infinity);
    return _StrokeStats(
      left: minX,
      top: minY,
      right: maxX,
      bottom: maxY,
      width: w,
      height: h,
      pathLength: len,
      center: Offset((minX + maxX) * 0.5, (minY + maxY) * 0.5),
    );
  }
}

/// Serviço para desambiguar separadores decimais (`,` vs `.`) e pontos de multiplicação
/// no reconhecimento manuscrito (TexTeller INT8) e no envio para o Motor CAS Local.
class MathDecimalDisambiguator {
  MathDecimalDisambiguator._();

  static const Set<String> _nonMultiplicativeBraceCommands = {
    'begin',
    'end',
    'text',
    'mathrm',
    'mathbf',
    'mathit',
    'operatorname',
  };

  /// Analisa a geometria dos traços manuscritos para contar vírgulas na linha de base
  /// versus pontos de multiplicação centralizados entre dígitos.
  static StrokePunctuationProfile analyzeStrokePunctuation(
    List<List<Offset>> strokes,
  ) {
    final allStats = <_StrokeStats>[];
    for (final s in strokes) {
      if (s.isEmpty) continue;
      allStats.add(_StrokeStats.fromPoints(s));
    }
    if (allStats.isEmpty) return StrokePunctuationProfile.empty;

    final refStrokes = <_StrokeStats>[];
    for (final st in allStats) {
      final isWideBar = st.width > 2.4 * st.height && st.width > 24.0;
      final isTiny = math.max(st.width, st.height) < 6.0;
      if (!isWideBar && !isTiny) {
        refStrokes.add(st);
      }
    }
    if (refStrokes.length < 2) return StrokePunctuationProfile.empty;

    final heights = refStrokes.map((s) => s.height).toList()..sort();
    final medianDigitH = heights[heights.length ~/ 2].clamp(8.0, 10000.0);

    var commas = 0;
    var dots = 0;
    final detectedEvents = <(double x, bool isComma)>[];

    for (var i = 0; i < allStats.length; i++) {
      final sep = allStats[i];
      if (sep.width > 0.55 * medianDigitH ||
          sep.height > 0.80 * medianDigitH ||
          sep.pathLength > 1.30 * medianDigitH) {
        continue;
      }

      // Ignora traços empilhados verticalmente no mesmo X (ex: '=' ou pontos de '÷').
      var hasVerticalPartner = false;
      for (var j = 0; j < allStats.length; j++) {
        if (i == j) continue;
        final other = allStats[j];
        final xOverlap = math.min(sep.right, other.right) -
            math.max(sep.left, other.left);
        final sameXSpan = xOverlap > 0 ||
            (sep.center.dx - other.center.dx).abs() <= 0.45 * medianDigitH;
        final yGap = (sep.center.dy - other.center.dy).abs();
        if (sameXSpan &&
            yGap > 0.05 * medianDigitH &&
            yGap <= 1.2 * medianDigitH &&
            other.width <= 0.9 * medianDigitH &&
            other.height <= 0.8 * medianDigitH) {
          hasVerticalPartner = true;
          break;
        }
      }
      if (hasVerticalPartner) continue;

      _StrokeStats? leftRef;
      var leftDist = double.infinity;
      _StrokeStats? rightRef;
      var rightDist = double.infinity;

      for (final ref in refStrokes) {
        if (identical(ref, sep)) continue;
        final inVerticalBand =
            sep.center.dy >= ref.top - 0.15 * medianDigitH &&
            sep.center.dy <= ref.bottom + 0.45 * medianDigitH;
        if (!inVerticalBand) continue;

        if (ref.right <= sep.center.dx + 0.25 * medianDigitH) {
          final dist = (sep.center.dx - ref.right).abs();
          if (dist <= 2.0 * medianDigitH && dist < leftDist) {
            leftDist = dist;
            leftRef = ref;
          }
        }
        if (ref.left >= sep.center.dx - 0.25 * medianDigitH) {
          final dist = (ref.left - sep.center.dx).abs();
          if (dist <= 2.0 * medianDigitH && dist < rightDist) {
            rightDist = dist;
            rightRef = ref;
          }
        }
      }

      if (leftRef == null || rightRef == null) continue;

      final lineTop = math.min(leftRef.top, rightRef.top);
      final lineBottom = math.max(leftRef.bottom, rightRef.bottom);
      final lineH = math.max(lineBottom - lineTop, 1.0);
      final relCenterY = (sep.center.dy - lineTop) / lineH;
      final relBottomY = (sep.bottom - lineTop) / lineH;
      final relHeight = sep.height / medianDigitH;
      final aspectHOverW = sep.height / math.max(sep.width, 1.0);

      final isComma = relBottomY >= 0.80 &&
          (relHeight >= 0.14 || aspectHOverW >= 1.25 || relBottomY >= 0.98) &&
          relCenterY >= 0.55;

      if (isComma) {
        commas++;
      } else {
        dots++;
      }
      detectedEvents.add((sep.center.dx, isComma));
    }

    detectedEvents.sort((a, b) => a.$1.compareTo(b.$1));

    return StrokePunctuationProfile(
      commaCount: commas,
      dotCount: dots,
      hasStrokeEvidence: true,
      isCommaSequence: detectedEvents.map((e) => e.$2).toList(growable: false),
    );
  }

  /// Remove '=' solto no início/final e colapsa espaços inseridos pelo BPE entre dígitos e `,` / `.`.
  static String collapseNumericPunctuationWhitespace(String raw) {
    var out = raw
        .trim()
        .replaceFirst(RegExp(r'^\s*=\s*'), '')
        .replaceFirst(RegExp(r'\s*=\s*$'), '')
        .trim();
    final spaceBeforeAndMaybeAfter = RegExp(r'(\d)\s+([,.])\s*(\d)');
    final spaceAfter = RegExp(r'(\d)\s*([,.])\s+(\d)');
    while (spaceBeforeAndMaybeAfter.hasMatch(out) || spaceAfter.hasMatch(out)) {
      out = out.replaceAllMapped(
        spaceBeforeAndMaybeAfter,
        (m) => '${m.group(1)}${m.group(2)}${m.group(3)}',
      );
      out = out.replaceAllMapped(
        spaceAfter,
        (m) => '${m.group(1)}${m.group(2)}${m.group(3)}',
      );
    }
    return out;
  }

  /// Normaliza o LaTeX para exibição limpa de acordo com o separador decimal escolhido.
  static String normalizeDisplayLatex(String raw, DecimalSeparatorMode mode) {
    var out = collapseNumericPunctuationWhitespace(raw);
    if (out.isEmpty) return out;

    if (mode == DecimalSeparatorMode.comma) {
      // 1. Se veio no padrão inglês com `\cdot` ou `\times` explícito e sem vírgulas,
      // converte decimais de ponto simples (`0.5 \cdot 4.8` -> `0,5 \cdot 4,8`).
      final hasComma = out.contains(',');
      final hasExplicitMult =
          out.contains(r'\cdot') || out.contains(r'\times');
      if (!hasComma && hasExplicitMult) {
        out = out.replaceAllMapped(
          RegExp(r'(?<!\.\d*)\b(\d+)\.(\d+)\b(?!\.\d)'),
          (m) => '${m.group(1)},${m.group(2)}',
        );
      }

      // 2. Converte pontos multiplicativos em `\cdot`.
      out = out
          .replaceAllMapped(
            RegExp(r'(\)|\^\d+|\^\{[^}]+\})\s*\.\s*(\d)'),
            (m) => '${m.group(1)} \\cdot ${m.group(2)}',
          )
          .replaceAllMapped(
            RegExp(r'(\d)\.\s*([a-zA-Z\\(])'),
            (m) => '${m.group(1)} \\cdot ${m.group(2)}',
          )
          .replaceAll(RegExp(r'(?<=\d)\.(?=\d)'), r' \cdot ');

      // 3. Resolve cadeias de vírgulas num mesmo token (ex: `0,5,4,8` ou `0,65,13`).
      out = out.replaceAllMapped(RegExp(r'\b\d+(?:,\d+){2,}\b'), (m) {
        final parts = m.group(0)!.split(',');
        if (parts.length == 3) {
          final a = parts[0];
          final b = parts[1];
          final c = parts[2];
          if (b == '0' && a != '0') {
            return '$a \\cdot $b,$c';
          }
          return '$a,$b \\cdot $c';
        }
        final buf = StringBuffer();
        var i = 0;
        while (i + 1 < parts.length) {
          if (buf.isNotEmpty) buf.write(r' \cdot ');
          buf.write('${parts[i]},${parts[i + 1]}');
          i += 2;
        }
        if (i < parts.length) {
          if (buf.isNotEmpty) buf.write(r' \cdot ');
          buf.write(parts[i]);
        }
        return buf.toString();
      });

      return out;
    }

    // DecimalSeparatorMode.dot
    return out.replaceAllMapped(
      RegExp(r'(\d)\.\s*([a-zA-Z\\(])'),
      (m) => '${m.group(1)} \\cdot ${m.group(2)}',
    );
  }

  /// Gera variantes candidatas ordenadas com penalidade de variação para desambiguação.
  static List<(String displayLatex, double variantPenalty)>
  generateCandidateVariants(
    String raw,
    DecimalSeparatorMode mode,
    StrokePunctuationProfile profile,
  ) {
    final results = <(String, double)>[];
    final seen = <String>{};

    void addVariant(String latex, double penalty) {
      final trimmed = latex.trim();
      if (trimmed.isEmpty) return;
      if (seen.add(trimmed)) {
        results.add((trimmed, penalty));
      }
    }

    final primary = normalizeDisplayLatex(raw, mode);
    addVariant(primary, 0.0);

    final cleaned = collapseNumericPunctuationWhitespace(raw);
    if (cleaned.isEmpty) return results;

    if (mode == DecimalSeparatorMode.comma) {
      // Reparo 0 (Per-Position): aplica a sequência física esquerda->direita de pontos/vírgulas
      // diretamente nas posições correspondentes do LaTeX (ex: `220.18^3 + 121.47^2 \cdot 7230`
      // com [dot, comma, dot] -> `220 \cdot 18^3 + 121,47^2 \cdot 7230`).
      if (profile.hasStrokeEvidence && profile.isCommaSequence.isNotEmpty) {
        final guided = _applyPositionalStrokeSequence(
          cleaned,
          profile.isCommaSequence,
        );
        if (guided != null && guided.isNotEmpty) {
          addVariant(normalizeDisplayLatex(guided, mode), -0.15);
        }
      }

      // Reparo 1: token `d.d` isolado dentro de expressão mista com vírgulas
      // (ex: `\frac{0,5.4,8}{13 + 1.9 + 1,8}` onde `1.9` era `1,9`).
      final hasCommaBetweenDigits = RegExp(r'(?<=\d),(?=\d)').hasMatch(cleaned);
      final hasExplicitMult =
          cleaned.contains(r'\cdot') || cleaned.contains(r'\times');
      if (hasCommaBetweenDigits ||
          (profile.hasStrokeEvidence && profile.commaCount > 0)) {
        if (hasCommaBetweenDigits ||
            hasExplicitMult ||
            profile.commaCount > 0) {
          final repaired = cleaned.replaceAllMapped(
            RegExp(r'(?<![,.\d])(\d+)\.(\d+)(?![,.\d])'),
            (m) => '${m.group(1)},${m.group(2)}',
          );
          if (repaired != cleaned) {
            addVariant(normalizeDisplayLatex(repaired, mode), 0.08);
          }
        }
      }

      // Reparo 2: quadra de pontos `a.b.c.d` quando há evidência de vírgulas decimais.
      if (RegExp(r'\b\d+(?:\.\d+){3}\b').hasMatch(cleaned) &&
          (profile.commaCount >= 2 ||
              RegExp(r'\b0\.\d+\.\d+\.\d+\b').hasMatch(cleaned))) {
        final quadRepaired = cleaned.replaceAllMapped(
          RegExp(r'\b(\d+)\.(\d+)\.(\d+)\.(\d+)\b'),
          (m) => '${m.group(1)},${m.group(2)} \\cdot ${m.group(3)},${m.group(4)}',
        );
        if (quadRepaired != cleaned) {
          addVariant(normalizeDisplayLatex(quadRepaired, mode), 0.12);
        }
      }

      // Reparo 3: alternativa oposta para cadeia de 3 partes `a,b,c`.
      if (RegExp(r'\b\d+,\d+,\d+\b').hasMatch(cleaned)) {
        final altGrouping = cleaned.replaceAllMapped(
          RegExp(r'\b(\d+),(\d+),(\d+)\b'),
          (m) {
            final a = m.group(1)!;
            final b = m.group(2)!;
            final c = m.group(3)!;
            if (b == '0' && a != '0') {
              return '$a,$b \\cdot $c';
            }
            return '$a \\cdot $b,$c';
          },
        );
        addVariant(normalizeDisplayLatex(altGrouping, mode), 0.20);
      }
    } else {
      // DecimalSeparatorMode.dot
      if (RegExp(r'\b(\d+\.\d+)\.(\d+\.\d+)\b').hasMatch(cleaned)) {
        final asPair = cleaned.replaceFirstMapped(
          RegExp(r'\b(\d+\.\d+)\.(\d+\.\d+)\b'),
          (m) => '${m.group(1)} \\cdot ${m.group(2)}',
        );
        addVariant(asPair, 0.10);

        final asAllMult = cleaned.replaceFirstMapped(
          RegExp(r'\b\d+(?:\.\d+){2,}\b'),
          (m) => m.group(0)!.replaceAll('.', r' \cdot '),
        );
        addVariant(asAllMult, 0.15);
      }
    }

    return results;
  }

  /// Aplica a sequência esquerda->direita `[isComma, ...]` aos separadores numéricos do LaTeX.
  static String? _applyPositionalStrokeSequence(
    String cleaned,
    List<bool> isCommaSequence,
  ) {
    // 1. Tenta casar todos os separadores entre operandos numéricos (`\cdot`, `.`, `,`).
    final allSepRegex = RegExp(
      r'(\d|\)|\^\d+|\^\{[^}]+\})(\s*(?:\\cdot|[,.])\s*)(\d)',
    );
    final allMatches = allSepRegex.allMatches(cleaned).toList();
    if (allMatches.length == isCommaSequence.length) {
      return _rewriteMatchesBySequence(cleaned, allMatches, isCommaSequence);
    }

    // 2. Fallback: casa apenas separadores `.` e `,` entre dígitos quando `\cdot` já está explícito.
    final dotCommaRegex = RegExp(r'(\d)(\s*[,.]\s*)(\d)');
    final dcMatches = dotCommaRegex.allMatches(cleaned).toList();
    if (dcMatches.isNotEmpty && dcMatches.length == isCommaSequence.length) {
      return _rewriteMatchesBySequence(cleaned, dcMatches, isCommaSequence);
    }

    // 3. Fallback: se a sequência tem mais eventos (ex: `\cdot` no final), tenta usar o prefixo
    // que casa exatamente com os slots `.`/`,` entre dígitos.
    if (dcMatches.isNotEmpty &&
        dcMatches.length < isCommaSequence.length &&
        isCommaSequence.take(dcMatches.length).any((c) => c)) {
      return _rewriteMatchesBySequence(
        cleaned,
        dcMatches,
        isCommaSequence.take(dcMatches.length).toList(),
      );
    }

    return null;
  }

  static String _rewriteMatchesBySequence(
    String source,
    List<RegExpMatch> matches,
    List<bool> isCommaSequence,
  ) {
    final buf = StringBuffer();
    var cursor = 0;
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      buf.write(source.substring(cursor, m.start));
      final left = m.group(1)!;
      final right = m.group(3)!;
      final leftEndsWithDigit = left.isNotEmpty &&
          left.codeUnitAt(left.length - 1) >= 48 &&
          left.codeUnitAt(left.length - 1) <= 57;
      final useComma = isCommaSequence[i] && leftEndsWithDigit;
      buf.write(left);
      buf.write(useComma ? ',' : r' \cdot ');
      buf.write(right);
      cursor = m.end;
    }
    buf.write(source.substring(cursor));
    return buf.toString();
  }

  /// Prepara o LaTeX para execução segura no Motor CAS Local.
  static String prepareForCasSolver(String latex, DecimalSeparatorMode mode) {
    var calcExpr = normalizeDisplayLatex(latex, mode)
        .replaceFirst(RegExp(r'^\s*=\s*'), '')
        .replaceFirst(RegExp(r'\s*=\s*$'), '')
        .replaceAllMapped(
          RegExp(r'(\d)\.\s*([a-zA-Z\\(])'),
          (m) => '${m.group(1)} * ${m.group(2)}',
        );

    if (mode == DecimalSeparatorMode.comma) {
      calcExpr = calcExpr
          .replaceAll(RegExp(r'(?<=\d)\.(?=\d)'), ' * ')
          .replaceAll(RegExp(r'(?<=\d),(?=\d)'), '.');
    } else {
      calcExpr = calcExpr.replaceAllMapped(
        RegExp(r'\b\d+(?:\.\d+){2,}\b'),
        (m) => m.group(0)!.replaceAll('.', ' * '),
      );
    }

    // Multiplicação implícita segura após `)`, expoente simples ou `}` não-estrutural.
    calcExpr = calcExpr
        .replaceAllMapped(
          RegExp(r'\)\s*(\d)'),
          (m) => ') * ${m.group(1)}',
        )
        .replaceAllMapped(
          RegExp(r'(\^\d)\s+(\d)'),
          (m) => '${m.group(1)} * ${m.group(2)}',
        );

    return _insertSafeImplicitMultAfterBrace(calcExpr);
  }

  static String _insertSafeImplicitMultAfterBrace(String s) {
    final buf = StringBuffer();
    var i = 0;
    while (i < s.length) {
      final ch = s[i];
      if (ch == '}') {
        buf.write('}');
        final afterIdx = i + 1;
        var wsEnd = afterIdx;
        while (wsEnd < s.length && s[wsEnd] == ' ') {
          wsEnd++;
        }
        if (wsEnd < s.length &&
            s.codeUnitAt(wsEnd) >= 48 &&
            s.codeUnitAt(wsEnd) <= 57) {
          final cmd = _findCommandForClosingBrace(s, i);
          if (cmd == null || !_nonMultiplicativeBraceCommands.contains(cmd)) {
            buf.write(' * ');
            i = wsEnd;
            continue;
          }
        }
      } else {
        buf.write(ch);
      }
      i++;
    }
    return buf.toString();
  }

  static String? _findCommandForClosingBrace(String s, int closeIdx) {
    var depth = 0;
    var openIdx = -1;
    for (var j = closeIdx; j >= 0; j--) {
      if (s[j] == '}') {
        depth++;
      } else if (s[j] == '{') {
        depth--;
        if (depth == 0) {
          openIdx = j;
          break;
        }
      }
    }
    if (openIdx <= 0) return null;
    var endCmd = openIdx;
    while (endCmd > 0 && s[endCmd - 1] == ' ') {
      endCmd--;
    }
    var startCmd = endCmd;
    while (startCmd > 0) {
      final code = s.codeUnitAt(startCmd - 1);
      final isLetter =
          (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
      if (!isLetter) break;
      startCmd--;
    }
    if (startCmd > 0 && s[startCmd - 1] == '\\' && startCmd < endCmd) {
      return s.substring(startCmd, endCmd);
    }
    return null;
  }

  /// Reordena os beams do reconhecimento usando evidência física de vírgulas/pontos
  /// e validação real do parser/solver do CAS Local.
  static MathRecognitionResult rerankRecognition(
    MathRecognitionResult rawResult, {
    required List<List<Offset>> strokes,
    required DecimalSeparatorMode mode,
  }) {
    if (rawResult.latex.trim().isEmpty) return rawResult;

    final profile = analyzeStrokePunctuation(strokes);
    final rawBeams = <String>[
      rawResult.latex,
      ...rawResult.alternatives,
    ];

    final bestBaseByDisplay = <String, double>{};
    final insertionOrder = <String>[];

    for (var beamIndex = 0; beamIndex < rawBeams.length; beamIndex++) {
      final rawBeam = rawBeams[beamIndex].trim();
      if (rawBeam.isEmpty) continue;
      final variants = generateCandidateVariants(rawBeam, mode, profile);
      for (final (displayLatex, variantPenalty) in variants) {
        final baseScore = -0.30 * beamIndex - variantPenalty;
        final prev = bestBaseByDisplay[displayLatex];
        if (prev == null) {
          bestBaseByDisplay[displayLatex] = baseScore;
          insertionOrder.add(displayLatex);
        } else if (baseScore > prev) {
          bestBaseByDisplay[displayLatex] = baseScore;
        }
      }
    }

    if (insertionOrder.isEmpty) return rawResult;

    // Pré-ordena pelo score base para limitar chamadas ao CAS FFI a no máximo 5 candidatas.
    final preSorted = List<String>.from(insertionOrder)
      ..sort((a, b) => bestBaseByDisplay[b]!.compareTo(bestBaseByDisplay[a]!));

    final scored = <(String latex, double score, int orderIdx)>[];
    final casAvailable = CasFfiService.instance.isNativeAvailable;
    final hasStrokeCounts =
        profile.hasStrokeEvidence && (profile.commaCount + profile.dotCount) > 0;

    for (var idx = 0; idx < preSorted.length; idx++) {
      final cand = preSorted[idx];
      var score = bestBaseByDisplay[cand]!;

      if (hasStrokeCounts) {
        final candCommas = RegExp(r'(?<=\d),(?=\d)').allMatches(cand).length;
        final candMults = RegExp(r'\\cdot\b').allMatches(cand).length;
        final err = (candCommas - profile.commaCount).abs() +
            (candMults - profile.dotCount).abs();
        score -= 0.85 * err;

        // Bônus adicional quando a ordem exata esquerda->direita bate com os traços
        if (profile.isCommaSequence.isNotEmpty) {
          final candMatches = RegExp(
            r'(\d|\)|\^\d+|\^\{[^}]+\})(\s*(?:\\cdot|[,.])\s*)(\d)',
          ).allMatches(cand).toList();
          if (candMatches.length == profile.isCommaSequence.length) {
            var exactOrder = true;
            for (var k = 0; k < candMatches.length; k++) {
              final sepToken = candMatches[k].group(2)!.trim();
              final candIsComma = sepToken == ',';
              if (candIsComma != profile.isCommaSequence[k]) {
                exactOrder = false;
                break;
              }
            }
            if (exactOrder) {
              score += 1.20;
            }
          }
        }
      }

      // Penaliza alucinações típicas de fração invertida aninhada (`\frac{1}{\frac{...}{...}}`).
      if (RegExp(r'\\frac\s*\{\s*1\s*\}\s*\{\s*\\frac').hasMatch(cand) ||
          RegExp(r'\\frac.*\\frac.*\\frac').hasMatch(cand)) {
        score -= 3.50;
      }

      if (casAvailable && idx < 5) {
        final prepared = prepareForCasSolver(cand, mode);
        final solveRes = CasFfiService.instance.solve(expression: prepared);
        if (solveRes.success) {
          score += 1.40;
        } else {
          score -= 1.40;
        }
      }

      scored.add((cand, score, idx));
    }

    scored.sort((a, b) {
      final cmp = b.$2.compareTo(a.$2);
      if (cmp != 0) return cmp;
      return a.$3.compareTo(b.$3);
    });

    final ranked = scored.map((e) => e.$1).toList(growable: false);
    return MathRecognitionResult(
      latex: ranked.first,
      confidence: rawResult.confidence,
      source: rawResult.source,
      detectedDegrees: rawResult.detectedDegrees,
      detectedGeometry: rawResult.detectedGeometry,
      canvasBounds: rawResult.canvasBounds,
      engine: rawResult.engine,
      alternatives: ranked.skip(1).take(4).toList(growable: false),
      error: rawResult.error,
    );
  }
}

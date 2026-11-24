import '../../models/cas_models.dart';

/// Formata resultados e resolucoes do Motor CAS para insercao em cards no canvas.
class CasCardFormatter {
  const CasCardFormatter._();

  /// Remove delimitadores externos redundantes e envolve em bloco display LaTeX.
  static String wrapDisplayLatex(String raw) {
    var s = raw.trim();
    while (true) {
      if (s.startsWith(r'$$') && s.endsWith(r'$$') && s.length >= 4) {
        s = s.substring(2, s.length - 2).trim();
      } else if (s.startsWith(r'$') && s.endsWith(r'$') && s.length >= 2) {
        s = s.substring(1, s.length - 1).trim();
      } else if (s.startsWith(r'\[') && s.endsWith(r'\]') && s.length >= 4) {
        s = s.substring(2, s.length - 2).trim();
      } else if (s.startsWith(r'\(') && s.endsWith(r'\)') && s.length >= 4) {
        s = s.substring(2, s.length - 2).trim();
      } else {
        break;
      }
    }
    if (s.isEmpty) return '';
    return '\$\$$s\$\$';
  }

  /// Formata apenas o resultado final para insercao rapida no canvas.
  static String formatResultContent(CasSolveResult res) {
    return wrapDisplayLatex(res.resultLatex);
  }

  /// Formata a resolucao completa (expressao, passos e resultado) em Markdown + LaTeX.
  static String formatResolutionContent(CasSolveResult res) {
    final sections = <String>[];

    final parsedBlock = wrapDisplayLatex(res.parsedLatex);
    if (parsedBlock.isNotEmpty) {
      sections.add('**Expressao**\n$parsedBlock');
    }

    if (res.steps.isNotEmpty) {
      final stepsBuf = StringBuffer()..writeln('**Passo a passo**');
      for (int i = 0; i < res.steps.length; i++) {
        final step = res.steps[i];
        final title = step.title.trim();
        final explanation = step.explanation.trim();
        if (title.isNotEmpty && explanation.isNotEmpty) {
          stepsBuf.writeln('${i + 1}. **$title**: $explanation');
        } else if (title.isNotEmpty) {
          stepsBuf.writeln('${i + 1}. **$title**');
        } else if (explanation.isNotEmpty) {
          stepsBuf.writeln('${i + 1}. $explanation');
        }
        final stepLatex = wrapDisplayLatex(step.latex);
        if (stepLatex.isNotEmpty) {
          stepsBuf.writeln(stepLatex);
        }
      }
      sections.add(stepsBuf.toString().trimRight());
    }

    final resultBlock = wrapDisplayLatex(res.resultLatex);
    if (resultBlock.isNotEmpty) {
      sections.add('**Resultado**\n$resultBlock');
    }

    return sections.join('\n\n').trim();
  }
}

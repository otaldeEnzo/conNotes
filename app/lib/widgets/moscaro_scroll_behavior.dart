import 'package:flutter/material.dart';

/// Comportamento global de rolagem do conNotes (padrão moscaro-v2).
///
/// - Parada firme nas bordas via [ClampingScrollPhysics] (sem efeito elástico/bounce).
/// - Oculta scrollbars nativas grossas para que apenas [MoscaroSleekScrollbar]
///   controle a estética das barras de rolagem.
/// - Remove indicadores visuais padrão de overscroll do Material.
class MoscaroScrollBehavior extends MaterialScrollBehavior {
  const MoscaroScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const ClampingScrollPhysics();
  }

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}

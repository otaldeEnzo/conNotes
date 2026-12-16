import '../widgets/canvas_dot_grid_painter.dart';
import '../widgets/ink_models.dart';
import 'canvas_card_model.dart';
import 'split_media_item_model.dart';

/// Modos de foco da nota de Tela Dividida.
enum SplitMediaFocusMode {
  split,
  mediaOnly,
  canvasOnly;

  static SplitMediaFocusMode fromName(String? name) {
    return SplitMediaFocusMode.values.firstWhere(
      (e) => e.name == name,
      orElse: () => SplitMediaFocusMode.split,
    );
  }
}

/// Vinculação 1:1 entre uma mídia (e página, no caso de PDF) e seu canvas dedicado.
class SplitMediaCanvasBindingModel {
  final String mediaItemId;
  final int pageIndex;
  final List<InkStroke> strokes;
  final List<InkStroke> mediaStrokes;
  final List<CanvasCardModel> cards;
  double panX;
  double panY;
  double zoomScale;
  CanvasBackgroundType backgroundType;
  double? gridSpacing;

  SplitMediaCanvasBindingModel({
    required this.mediaItemId,
    this.pageIndex = 0,
    List<InkStroke>? strokes,
    List<InkStroke>? mediaStrokes,
    List<CanvasCardModel>? cards,
    this.panX = 0.0,
    this.panY = 0.0,
    this.zoomScale = 1.0,
    this.backgroundType = CanvasBackgroundType.dotGrid,
    this.gridSpacing,
  })  : strokes = strokes ?? [],
        mediaStrokes = mediaStrokes ?? [],
        cards = cards ?? [];

  /// Chave canônica para indexação O(1) do canvas por mídia + página.
  static String makeKey(String mediaItemId, int pageIndex) =>
      '${mediaItemId}_$pageIndex';

  String get bindingKey => makeKey(mediaItemId, pageIndex);

  Map<String, dynamic> toJson() {
    return {
      'mediaItemId': mediaItemId,
      'pageIndex': pageIndex,
      'panX': panX,
      'panY': panY,
      'zoomScale': zoomScale,
      'backgroundType': backgroundType.name,
      if (gridSpacing != null) 'gridSpacing': gridSpacing,
      'strokes': strokes.map((s) => s.toJson()).toList(),
      'mediaStrokes': mediaStrokes.map((s) => s.toJson()).toList(),
      'cards': cards.map((c) => c.toMap()).toList(),
    };
  }

  factory SplitMediaCanvasBindingModel.fromJson(Map<String, dynamic> json) {
    final bgName = json['backgroundType'] as String? ?? 'dotGrid';
    final parsedBg = CanvasBackgroundType.values.firstWhere(
      (e) => e.name == bgName,
      orElse: () => CanvasBackgroundType.dotGrid,
    );
    final rawStrokes = json['strokes'] as List<dynamic>? ?? [];
    final rawMediaStrokes = json['mediaStrokes'] as List<dynamic>? ?? [];
    final rawCards = json['cards'] as List<dynamic>? ?? [];

    return SplitMediaCanvasBindingModel(
      mediaItemId: json['mediaItemId'] as String? ?? '',
      pageIndex: (json['pageIndex'] as num?)?.toInt() ?? 0,
      panX: (json['panX'] as num?)?.toDouble() ?? 0.0,
      panY: (json['panY'] as num?)?.toDouble() ?? 0.0,
      zoomScale: (json['zoomScale'] as num?)?.toDouble() ?? 1.0,
      backgroundType: parsedBg,
      gridSpacing: (json['gridSpacing'] as num?)?.toDouble(),
      strokes: rawStrokes
          .map((s) => InkStroke.fromJson(Map<String, dynamic>.from(s as Map)))
          .toList(),
      mediaStrokes: rawMediaStrokes
          .map((s) => InkStroke.fromJson(Map<String, dynamic>.from(s as Map)))
          .toList(),
      cards: rawCards
          .map((c) => CanvasCardModel.fromMap(Map<String, dynamic>.from(c as Map)))
          .toList(),
    );
  }
}

/// Estado completo da nota de Tela Dividida (lista ordenada de mídias + bindings de canvas).
class SplitMediaNoteState {
  final List<SplitMediaItemModel> mediaItems;
  final Map<String, SplitMediaCanvasBindingModel> canvasBindings;
  String? activeMediaId;
  double splitRatio;
  bool isMediaOnLeft;
  bool isVerticalSplit;
  bool invertMediaColors;
  SplitMediaFocusMode focusMode;

  SplitMediaNoteState({
    List<SplitMediaItemModel>? mediaItems,
    Map<String, SplitMediaCanvasBindingModel>? canvasBindings,
    this.activeMediaId,
    this.splitRatio = 0.5,
    this.isMediaOnLeft = true,
    this.isVerticalSplit = false,
    this.invertMediaColors = false,
    this.focusMode = SplitMediaFocusMode.split,
  })  : mediaItems = mediaItems ?? [],
        canvasBindings = canvasBindings ?? {};

  SplitMediaItemModel? get activeMedia {
    if (mediaItems.isEmpty) return null;
    if (activeMediaId != null) {
      for (final item in mediaItems) {
        if (item.id == activeMediaId) return item;
      }
    }
    return mediaItems.first;
  }

  /// Retorna ou cria sob demanda o canvas vinculado à mídia e página especificada.
  SplitMediaCanvasBindingModel getOrCreateBinding(
    String mediaItemId,
    int pageIndex, {
    CanvasBackgroundType defaultBg = CanvasBackgroundType.dotGrid,
    double? defaultGridSpacing,
  }) {
    final key = SplitMediaCanvasBindingModel.makeKey(mediaItemId, pageIndex);
    return canvasBindings.putIfAbsent(
      key,
      () => SplitMediaCanvasBindingModel(
        mediaItemId: mediaItemId,
        pageIndex: pageIndex,
        backgroundType: defaultBg,
        gridSpacing: defaultGridSpacing,
      ),
    );
  }

  /// Reordena os itens de mídia e atualiza seus `orderIndex`.
  void reorderMedia(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= mediaItems.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    if (newIndex < 0 || newIndex >= mediaItems.length) return;
    final moved = mediaItems.removeAt(oldIndex);
    mediaItems.insert(newIndex, moved);
    for (var i = 0; i < mediaItems.length; i++) {
      mediaItems[i].orderIndex = i;
    }
  }

  /// Remove uma mídia e todos os seus bindings de canvas associados.
  void removeMedia(String mediaId) {
    mediaItems.removeWhere((m) => m.id == mediaId);
    canvasBindings.removeWhere((_, b) => b.mediaItemId == mediaId);
    for (var i = 0; i < mediaItems.length; i++) {
      mediaItems[i].orderIndex = i;
    }
    if (activeMediaId == mediaId) {
      activeMediaId = mediaItems.isNotEmpty ? mediaItems.first.id : null;
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'activeMediaId': activeMediaId,
      'splitRatio': splitRatio.clamp(0.2, 0.8),
      'isMediaOnLeft': isMediaOnLeft,
      'isVerticalSplit': isVerticalSplit,
      'invertMediaColors': invertMediaColors,
      'focusMode': focusMode.name,
      'mediaItems': mediaItems.map((m) => m.toJson()).toList(),
      'canvasBindings': {
        for (final entry in canvasBindings.entries) entry.key: entry.value.toJson(),
      },
    };
  }

  factory SplitMediaNoteState.fromJson(Map<String, dynamic> json) {
    final rawItems = json['mediaItems'] as List<dynamic>? ?? [];
    final items = rawItems
        .map((m) => SplitMediaItemModel.fromJson(Map<String, dynamic>.from(m as Map)))
        .toList()
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));

    final rawBindings = json['canvasBindings'] as Map<String, dynamic>? ?? {};
    final bindings = <String, SplitMediaCanvasBindingModel>{};
    for (final entry in rawBindings.entries) {
      if (entry.value is Map) {
        bindings[entry.key] = SplitMediaCanvasBindingModel.fromJson(
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
    }

    return SplitMediaNoteState(
      mediaItems: items,
      canvasBindings: bindings,
      activeMediaId: json['activeMediaId'] as String?,
      splitRatio: ((json['splitRatio'] as num?)?.toDouble() ?? 0.5).clamp(0.2, 0.8),
      isMediaOnLeft: json['isMediaOnLeft'] as bool? ?? true,
      isVerticalSplit: json['isVerticalSplit'] as bool? ?? false,
      invertMediaColors: json['invertMediaColors'] as bool? ?? false,
      focusMode: SplitMediaFocusMode.fromName(json['focusMode'] as String?),
    );
  }
}

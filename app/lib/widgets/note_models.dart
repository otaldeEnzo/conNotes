import 'dart:convert';
import 'dart:ui';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'ink_models.dart';
import 'spatial_index.dart';
import 'selection_models.dart';
import 'canvas_layers.dart';
import '../models/canvas_card_model.dart';
import '../models/ai_message_model.dart';
import '../models/split_media_canvas_binding_model.dart';
import 'undo_commands.dart';
import 'canvas_dot_grid_painter.dart';

/// Tipos de Documento Suportados no Ecossistema conNotes
enum NoteType {
  canvas,
  text,
  pdf,
  code,
  simulation,
  splitMedia;

  String get extension => switch (this) {
    NoteType.canvas => '.cncanvas',
    NoteType.text => '.cntext',
    NoteType.pdf => '.cnpdf',
    NoteType.code => '.cncode',
    NoteType.simulation => '.cnsim',
    NoteType.splitMedia => '.cnsplit',
  };

  static NoteType fromExtensionOrName(String val) {
    if (val.endsWith('.cncanvas') || val == 'canvas') return NoteType.canvas;
    if (val.endsWith('.cntext') || val == 'text') return NoteType.text;
    if (val.endsWith('.cnpdf') || val == 'pdf') return NoteType.pdf;
    if (val.endsWith('.cncode') || val == 'code') return NoteType.code;
    if (val.endsWith('.cnsim') || val == 'simulation') return NoteType.simulation;
    if (val.endsWith('.cnsplit') || val == 'splitMedia') return NoteType.splitMedia;
    return NoteType.canvas;
  }
}

/// Modelo para Cadernos e Pastas de Disciplinas no Workspace
class NotebookFolder {
  final String id;
  String name;
  String folderPath;
  Color color;
  String iconKey;
  bool isPinned;
  final List<NoteDocument> notes;
  final List<NotebookFolder> subFolders;

  NotebookFolder({
    required this.id,
    required this.name,
    required this.folderPath,
    this.color = const Color(0xFF00E1FF),
    this.iconKey = 'book',
    this.isPinned = false,
    List<NoteDocument>? notes,
    List<NotebookFolder>? subFolders,
  })  : notes = notes ?? [],
        subFolders = subFolders ?? [];
}

/// Modelo que representa uma Nota e seus dados associados
class NoteDocument {
  final String id;
  String title;
  NoteType noteType;
  String? filePath;
  bool isFavorite;
  List<String> tags;
  String? themeId;
  CanvasBackgroundType backgroundType;
  double? gridSpacing;
  DateTime createdAt;
  DateTime updatedAt;

  final List<NoteDocument> children; // Subnotas hierárquicas
  
  // Lista ordenada para renderização (z-index)
  final List<InkStroke> _strokesList;
  final Map<String, int> _strokeIndex = {};
  
  // Mapa de busca O(1) e SpatialIndex para buscas espaciais (inicializados sob demanda ao abrir a nota)
  final Map<String, InkStroke> _strokeMap = {};
  final SpatialIndex _spatialIndex = SpatialIndex(cellSize: 512.0);
  SpatialIndex get spatialIndex {
    _ensureCanvasIndicesInitialized();
    return _spatialIndex;
  }

  // Cache Skia Picture para 144Hz instantâneo durante Pan / Zoom / Hover
  final StrokePictureCache _pictureCache = StrokePictureCache();
  StrokePictureCache get pictureCache {
    _ensureCanvasIndicesInitialized();
    return _pictureCache;
  }

  bool _canvasIndicesInitialized = false;

  /// Pré-aquece o SpatialIndex, os tiles e os `ui.Picture` do viewport salvo antes da primeira pintura
  /// (ex: ao passar o mouse na aba ou pré-aquecer abas vizinhas).
  void prewarmCanvasIndices({Size viewportSize = const Size(1600, 1000)}) {
    _ensureCanvasIndicesInitialized();
    final effZoom = zoomScale > 0.05 ? zoomScale : 1.0;
    final viewportRect = Rect.fromLTRB(
      -panX / effZoom,
      -panY / effZoom,
      (-panX + viewportSize.width) / effZoom,
      (-panY + viewportSize.height) / effZoom,
    );
    _pictureCache.prewarmViewport(viewportRect, zoomScale: effZoom);
  }

  void _ensureCanvasIndicesInitialized() {
    if (_canvasIndicesInitialized) return;
    _canvasIndicesInitialized = true;
    final attachedToCardIds = <String>{
      for (final c in cards) ...c.allAttachedStrokeIds,
    };
    for (final stroke in _strokesList) {
      stroke.boundingBox ??= SelectionGeometry.computeStrokeBounds(stroke);
      if (stroke.parentCardId == null && !attachedToCardIds.contains(stroke.id)) {
        _pictureCache.insertStrokeToTiles(stroke);
      }
    }
    _spatialIndex.bulkLoad(_strokesList);
  }

  double panX;
  double panY;
  double zoomScale;
  String? nativeDocId;
  final List<CanvasCardModel> cards;
  final List<AiMessage> aiChatHistory;
  final Map<String, dynamic> contextualBarStates;
  SplitMediaNoteState? splitMediaState;
  String? aiSummary;
  DateTime? summaryUpdatedAt;

  /// `false` quando a nota foi carregada apenas do índice leve (`.workspace_index.json`)
  /// e ainda não teve seus `strokes` / `cards` hidratados do arquivo `.cncanvas`.
  bool isContentLoaded;
  int? indexedStrokeCount;
  int? indexedCardCount;

  int get displayStrokeCount =>
      isContentLoaded ? _strokesList.length : (indexedStrokeCount ?? _strokesList.length);
  int get displayCardCount =>
      isContentLoaded ? cards.length : (indexedCardCount ?? cards.length);

  /// Hidrata in-place uma nota stub (metadados do índice) com o conteúdo completo lido do `.cncanvas`.
  void hydrateFrom(NoteDocument fullDoc) {
    _strokesList
      ..clear()
      ..addAll(fullDoc._strokesList);
    _strokeMap.clear();
    _strokeIndex.clear();
    _cachedPointCount = 0;
    for (int i = 0; i < _strokesList.length; i++) {
      final stroke = _strokesList[i];
      _strokeMap[stroke.id] = stroke;
      _strokeIndex[stroke.id] = i;
      _cachedPointCount += stroke.points.length;
    }
    cards
      ..clear()
      ..addAll(fullDoc.cards);
    aiChatHistory
      ..clear()
      ..addAll(fullDoc.aiChatHistory);
    contextualBarStates
      ..clear()
      ..addAll(fullDoc.contextualBarStates);
    panX = fullDoc.panX;
    panY = fullDoc.panY;
    zoomScale = fullDoc.zoomScale;
    backgroundType = fullDoc.backgroundType;
    gridSpacing = fullDoc.gridSpacing;
    themeId = fullDoc.themeId;
    if (fullDoc.aiSummary != null && fullDoc.aiSummary!.isNotEmpty) {
      aiSummary = fullDoc.aiSummary;
    }
    summaryUpdatedAt = fullDoc.summaryUpdatedAt ?? summaryUpdatedAt;
    splitMediaState = fullDoc.splitMediaState ?? splitMediaState;
    _canvasIndicesInitialized = false;
    _pictureCache.clear();
    _spatialIndex.clear();
    indexedStrokeCount = _strokesList.length;
    indexedCardCount = cards.length;
    isContentLoaded = true;
    _strokesVersion++;
  }

  NoteDocument({
    required this.id,
    required this.title,
    this.noteType = NoteType.canvas,
    this.filePath,
    this.isFavorite = false,
    List<String>? tags,
    this.themeId,
    this.backgroundType = CanvasBackgroundType.dotGrid,
    this.gridSpacing,
    List<NoteDocument>? children,
    List<InkStroke>? strokes,
    List<CanvasCardModel>? cards,
    List<AiMessage>? aiChatHistory,
    Map<String, dynamic>? contextualBarStates,
    this.splitMediaState,
    this.panX = 0.0,
    this.panY = 0.0,
    this.zoomScale = 1.0,
    this.nativeDocId,
    this.aiSummary,
    this.summaryUpdatedAt,
    this.isContentLoaded = true,
    this.indexedStrokeCount,
    this.indexedCardCount,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : tags = tags ?? [],
        children = children ?? [],
        _strokesList = strokes != null ? List<InkStroke>.from(strokes) : [],
        cards = cards ?? [],
        aiChatHistory = aiChatHistory ?? [],
        contextualBarStates = contextualBarStates != null
            ? Map<String, dynamic>.from(contextualBarStates)
            : {},
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now() {
    // Desduplica traços por ID mantendo a primeira ocorrência (precisão float original)
    final seenIds = <String>{};
    _strokesList.removeWhere((s) => !seenIds.add(s.id));
    for (int i = 0; i < _strokesList.length; i++) {
      final stroke = _strokesList[i];
      _strokeMap[stroke.id] = stroke;
      _strokeIndex[stroke.id] = i;
      _cachedPointCount += stroke.points.length;
    }
  }

  /// Retorna a lista de traços (acesso direto sem wrapper para zero-allocation)
  List<InkStroke> get strokes => _strokesList;

  /// Versão dos traços para invalidação reativa de caches
  int _strokesVersion = 0;
  int get strokesVersion => _strokesVersion;
  void incrementStrokesVersion() => _strokesVersion++;

  /// Contadores cacheados para telemetria sem iteração
  int _cachedPointCount = 0;
  int get strokeCount => _strokesList.length;
  int get pointCount => _cachedPointCount;
  
  InkStroke? getStroke(String id) => _strokeMap[id];

  void addStroke(InkStroke stroke) {
    _ensureCanvasIndicesInitialized();
    if (_strokeMap.containsKey(stroke.id)) {
      updateStroke(stroke);
      return;
    }
    // Pre-compute e cachear bounding box se ainda não existir
    stroke.boundingBox ??= SelectionGeometry.computeStrokeBounds(stroke);
    
    _strokesList.add(stroke);
    _strokeMap[stroke.id] = stroke;
    _strokeIndex[stroke.id] = _strokesList.length - 1;
    _cachedPointCount += stroke.points.length;
    _strokesVersion++;
    _spatialIndex.insert(stroke.id, stroke.boundingBox!);
    if (stroke.parentCardId == null) {
      _pictureCache.insertStrokeToTiles(stroke);
    }
  }

  /// Adiciona múltiplos traços em lote sem destruir o cache dos tiles existentes
  void addAllStrokes(List<InkStroke> newStrokes) {
    if (newStrokes.isEmpty) return;
    _ensureCanvasIndicesInitialized();
    final toUpdate = <InkStroke>[];
    final seenInBatch = <String>{};
    bool addedAny = false;
    for (var i = 0; i < newStrokes.length; i++) {
      final s = newStrokes[i];
      if (!seenInBatch.add(s.id)) continue;
      if (_strokeMap.containsKey(s.id)) {
        toUpdate.add(s);
        continue;
      }
      _strokesList.add(s);
      s.boundingBox ??= SelectionGeometry.computeStrokeBounds(s);
      _strokeMap[s.id] = s;
      _strokeIndex[s.id] = _strokesList.length - 1;
      _cachedPointCount += s.points.length;
      _spatialIndex.insert(s.id, s.boundingBox!);
      if (s.parentCardId == null) {
        _pictureCache.insertStrokeToTiles(s);
      }
      addedAny = true;
    }
    if (addedAny) {
      _strokesVersion++;
    }
    if (toUpdate.isNotEmpty) {
      updateAllStrokes(toUpdate);
    }
  }

  void removeStroke(String id) {
    removeAllStrokes([id]);
  }

  void removeStrokes(List<InkStroke> strokes) {
    removeAllStrokes(strokes.map((s) => s.id));
  }

  /// Remove múltiplos traços em lote cirúrgico
  void removeAllStrokes(Iterable<String> ids) {
    final idSet = ids is Set<String> ? ids : ids.toSet();
    if (idSet.isEmpty) return;
    _ensureCanvasIndicesInitialized();
    final removedBounds = <String, Rect>{};
    int minRemovedIndex = _strokesList.length;

    for (final id in idSet) {
      final stroke = _strokeMap.remove(id);
      if (stroke != null) {
        final idx = _strokeIndex.remove(id);
        if (idx != null && idx < minRemovedIndex) {
          minRemovedIndex = idx;
        }
        _cachedPointCount -= stroke.points.length;
        final bounds = stroke.boundingBox ?? SelectionGeometry.computeStrokeBounds(stroke);
        _spatialIndex.remove(id, bounds);
        removedBounds[id] = bounds;
      }
    }

    if (removedBounds.isNotEmpty) {
      if (removedBounds.length == 1 &&
          minRemovedIndex < _strokesList.length &&
          idSet.contains(_strokesList[minRemovedIndex].id)) {
        _strokesList.removeAt(minRemovedIndex);
      } else {
        _strokesList.removeWhere((s) => idSet.contains(s.id));
        minRemovedIndex = 0;
      }

      for (int i = minRemovedIndex; i < _strokesList.length; i++) {
        _strokeIndex[_strokesList[i].id] = i;
      }
      _strokesVersion++;
    }

    _pictureCache.removeStrokesFromTiles({
      for (final id in idSet) id: removedBounds[id] ?? Rect.zero,
    });
  }

  void updateStroke(InkStroke updatedStroke) {
    updateAllStrokes([updatedStroke]);
  }

  /// Atualiza múltiplos traços em lote unificado O(1) de tiles
  void updateAllStrokes(List<InkStroke> updatedStrokes) {
    if (updatedStrokes.isEmpty) return;
    _ensureCanvasIndicesInitialized();
    final oldBoundsMap = <String, Rect>{};
    final validUpdates = <InkStroke>[];
    bool removedFromCanvasTiles = false;

    for (var i = 0; i < updatedStrokes.length; i++) {
      final updated = updatedStrokes[i];
      final old = _strokeMap[updated.id];
      if (old != null) {
        final oldBounds = old.boundingBox ?? SelectionGeometry.computeStrokeBounds(old);
        final newBounds = updated.boundingBox ?? SelectionGeometry.computeStrokeBounds(updated);
        updated.boundingBox = newBounds;

        final index = _strokeIndex[updated.id];
        if (index != null) {
          _strokesList[index] = updated;
        }
        _strokeMap[updated.id] = updated;
        _cachedPointCount += updated.points.length - old.points.length;

        _spatialIndex.update(updated.id, oldBounds, newBounds);

        if (updated.parentCardId == null) {
          oldBoundsMap[updated.id] = oldBounds;
          validUpdates.add(updated);
        } else if (old.parentCardId == null && updated.parentCardId != null) {
          _pictureCache.removeStrokesFromTiles({updated.id: oldBounds});
          removedFromCanvasTiles = true;
        }
      }
    }

    if (validUpdates.isEmpty) {
      if (removedFromCanvasTiles) {
        _strokesVersion++;
      }
      return;
    }

    _pictureCache.removeStrokesFromTiles(oldBoundsMap);
    for (var i = 0; i < validUpdates.length; i++) {
      _pictureCache.insertStrokeToTiles(validUpdates[i]);
    }
    _strokesVersion++;
  }

  /// Mantido para retrocompatibilidade
  void updateStrokes(Iterable<InkStroke> updatedStrokes) {
    updateAllStrokes(updatedStrokes.toList());
  }

  /// Gera um hash determinístico leve do conteúdo estrutural da nota para anti-entropy no sync.
  String computeSyncContentHash() {
    final strokeIds = _strokesList.map((s) => s.id).toList()..sort();
    final cardIds = cards.map((c) => '${c.id}:${c.updatedAt.millisecondsSinceEpoch}').toList()..sort();
    final sortedTags = List<String>.from(tags)..sort();
    final raw = jsonEncode({
      't': title,
      'bg': backgroundType.name,
      if (gridSpacing != null) 'gs': gridSpacing,
      'fav': isFavorite,
      if (sortedTags.isNotEmpty) 'tags': sortedTags,
      if (themeId != null) 'th': themeId,
      's': strokeIds,
      'c': cardIds,
    });
    return sha256.convert(utf8.encode(raw)).toString().substring(0, 16);
  }

  /// Limpa todos os traços do documento.
  void clearStrokes() {
    _strokesList.clear();
    _strokeMap.clear();
    _strokeIndex.clear();
    _cachedPointCount = 0;
    _strokesVersion++;
    _spatialIndex.clear();
    _pictureCache.invalidate();
    _canvasIndicesInitialized = true;
  }

  /// Converte o documento para a estrutura JSON padronizada do formato .cncanvas
  Map<String, dynamic> toCnCanvasMap({bool includeHistory = true}) {
    return {
      'connotesHeader': {
        'docType': noteType.name,
        'schemaVersion': 1,
        'generator': 'conNotes Desktop v1.0',
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      },
      'metadata': {
        'noteId': id,
        'title': title,
        'tags': tags,
        'isFavorite': isFavorite,
        'themeId': themeId,
        'aiSummary': aiSummary,
        'summaryUpdatedAt': summaryUpdatedAt?.toIso8601String(),
      },
      'canvasData': {
        'panX': panX,
        'panY': panY,
        'zoomScale': zoomScale,
        'backgroundType': backgroundType.name,
        if (gridSpacing != null) 'gridSpacing': gridSpacing,
        'strokes': _strokesList.map((s) => s.toJson()).toList(),
        'cards': cards.map((c) => c.toMap()).toList(),
        if (contextualBarStates.isNotEmpty) 'contextualBarStates': contextualBarStates,
        if (includeHistory) 'historyData': AppUndoManager.instance.serializeHistory(id, maxCommands: 50),
      },
      'aiChatHistory': aiChatHistory.map((m) => m.toJson()).toList(),
      'childrenSubnotes': children.map((c) => c.toCnCanvasMap(includeHistory: includeHistory)).toList(),
      if (splitMediaState != null) 'splitMediaData': splitMediaState!.toJson(),
    };
  }

  Map<String, dynamic> toJson() => toCnCanvasMap();

  factory NoteDocument.fromJson(Map<String, dynamic> json, {String? filePath}) {
    return NoteDocument.fromCnCanvasMap(json, filePath: filePath);
  }

  /// Reconstrói o NoteDocument a partir do mapa JSON do .cncanvas
  factory NoteDocument.fromCnCanvasMap(Map<String, dynamic> map, {String? filePath}) {
    final header = map['connotesHeader'] as Map<String, dynamic>? ?? {};
    final docTypeStr = header['docType'] as String? ?? 'canvas';
    final noteType = NoteType.fromExtensionOrName(docTypeStr);

    final metadata = map['metadata'] as Map<String, dynamic>? ?? {};
    final canvasData = map['canvasData'] as Map<String, dynamic>? ?? {};

    final id = metadata['noteId'] as String? ?? (map['id'] as String? ?? 'note_${DateTime.now().millisecondsSinceEpoch}');
    final title = metadata['title'] as String? ?? (map['title'] as String? ?? 'Sem Título');
    final tags = (metadata['tags'] as List<dynamic>?)?.map((t) => t.toString()).toList() ?? [];
    final isFavorite = metadata['isFavorite'] as bool? ?? false;
    final themeId = metadata['themeId'] as String?;

    final panX = (canvasData['panX'] as num?)?.toDouble() ?? (map['panX'] as num?)?.toDouble() ?? 0.0;
    final panY = (canvasData['panY'] as num?)?.toDouble() ?? (map['panY'] as num?)?.toDouble() ?? 0.0;
    final zoomScale = (canvasData['zoomScale'] as num?)?.toDouble() ?? 1.0;

    CanvasBackgroundType parsedBg = CanvasBackgroundType.dotGrid;
    final bgStr = (canvasData['backgroundType'] as String?) ?? (metadata['backgroundType'] as String?);
    if (bgStr != null) {
      for (final b in CanvasBackgroundType.values) {
        if (b.name == bgStr) {
          parsedBg = b;
          break;
        }
      }
    }

    final rawStrokes = (canvasData['strokes'] as List<dynamic>?) ?? (map['strokes'] as List<dynamic>?) ?? [];
    final List<InkStroke> strokes = rawStrokes
        .map((s) => InkStroke.fromJson(s as Map<String, dynamic>))
        .toList();

    final rawCards = (canvasData['cards'] as List<dynamic>?) ?? (map['cards'] as List<dynamic>?) ?? [];
    final List<CanvasCardModel> parsedCards = rawCards
        .map((c) => CanvasCardModel.fromMap(c as Map<String, dynamic>))
        .toList();

    final rawAiChat = (map['aiChatHistory'] as List<dynamic>?) ??
        (metadata['aiChatHistory'] as List<dynamic>?) ??
        [];
    final List<AiMessage> parsedAiChatHistory = rawAiChat
        .map((m) => AiMessage.fromJson(Map<String, dynamic>.from(m as Map)))
        .toList();

    final rawChildren = (map['childrenSubnotes'] as List<dynamic>?) ?? (map['children'] as List<dynamic>?) ?? [];
    final List<NoteDocument> children = rawChildren
        .map((c) => NoteDocument.fromCnCanvasMap(c as Map<String, dynamic>))
        .toList();

    final historyData = (canvasData['historyData'] as Map<String, dynamic>?) ??
        (map['historyData'] as Map<String, dynamic>?);
    final rawBarStates = canvasData['contextualBarStates'];
    final Map<String, dynamic>? contextualBarStates =
        rawBarStates is Map ? Map<String, dynamic>.from(rawBarStates) : null;
    if (historyData != null) {
      AppUndoManager.instance.restoreHistory(id, historyData);
    }

    DateTime parseDate(dynamic val) {
      if (val is String) {
        try {
          return DateTime.parse(val);
        } catch (_) {}
      }
      return DateTime.now();
    }

    final double? parsedGridSpacing =
        (canvasData['gridSpacing'] as num?)?.toDouble();
    final rawSplitMedia = map['splitMediaData'];
    final SplitMediaNoteState? parsedSplitMedia = rawSplitMedia is Map
        ? SplitMediaNoteState.fromJson(Map<String, dynamic>.from(rawSplitMedia))
        : (noteType == NoteType.splitMedia ? SplitMediaNoteState() : null);
    return NoteDocument(
      id: id,
      title: title,
      noteType: noteType,
      filePath: filePath ?? (map['filePath'] as String?),
      isFavorite: isFavorite,
      tags: tags,
      themeId: themeId,
      backgroundType: parsedBg,
      gridSpacing: parsedGridSpacing,
      panX: panX,
      panY: panY,
      zoomScale: zoomScale,
      strokes: strokes,
      cards: parsedCards,
      aiChatHistory: parsedAiChatHistory,
      contextualBarStates: contextualBarStates,
      splitMediaState: parsedSplitMedia,
      children: children,
      aiSummary: metadata['aiSummary'] as String?,
      summaryUpdatedAt: metadata['summaryUpdatedAt'] != null ? parseDate(metadata['summaryUpdatedAt']) : null,
      createdAt: parseDate(header['createdAt']),
      updatedAt: parseDate(header['updatedAt']),
    );
  }
}

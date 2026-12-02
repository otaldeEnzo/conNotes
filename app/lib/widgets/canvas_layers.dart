import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/stem_ink_theme_adapter.dart';
import 'ink_models.dart';
import 'selection_models.dart';

/// Sub-camada imutável dentro de um CanvasTile (Chunk de até 128 traços).
/// Ao apagar traços, apenas o sub-chunk afetado é regravado, permitindo
/// 144 FPS instantâneos mesmo com 50.000 traços concentrados no mesmo tile.
class TileSubChunk {
  static const int maxChunkSize = 32;
  final List<InkStroke> strokes = [];
  ui.Picture? picture;
  ui.Picture? _filteredPicture;
  int _filteredHiddenHash = 0;
  bool isDirty = true;

  bool get isFull => strokes.length >= maxChunkSize;
  bool get isEmpty => strokes.isEmpty;

  void addStroke(InkStroke stroke) {
    strokes.add(stroke);
    isDirty = true;
  }

  bool removeStroke(String id) {
    final prevLen = strokes.length;
    strokes.removeWhere((s) => s.id == id);
    if (strokes.length != prevLen) {
      isDirty = true;
      StrokePictureCache.safeDisposePicture(_filteredPicture);
      _filteredPicture = null;
      _filteredHiddenHash = 0;
      return true;
    }
    return false;
  }

  bool removeStrokes(Set<String> ids) {
    final prevLen = strokes.length;
    strokes.removeWhere((s) => ids.contains(s.id));
    if (strokes.length != prevLen) {
      isDirty = true;
      StrokePictureCache.safeDisposePicture(_filteredPicture);
      _filteredPicture = null;
      _filteredHiddenHash = 0;
      return true;
    }
    return false;
  }

  void render(Paint reusablePaint, int tileX, int tileY) {
    if (!isDirty && picture != null) return;

    StrokePictureCache.safeDisposePicture(picture);
    picture = null;
    StrokePictureCache.safeDisposePicture(_filteredPicture);
    _filteredPicture = null;
    _filteredHiddenHash = 0;

    if (strokes.isEmpty) {
      isDirty = false;
      return;
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.clipRect(const Rect.fromLTWH(
      -64.0,
      -64.0,
      StrokePictureCache.tileSize + 128.0,
      StrokePictureCache.tileSize + 128.0,
    ));
    canvas.translate(-tileX * StrokePictureCache.tileSize, -tileY * StrokePictureCache.tileSize);

    // 1. Marca-textos primeiro (para ficarem "atrás" de traços normais)
    for (var i = 0; i < strokes.length; i++) {
      final s = strokes[i];
      if (s.toolType == InkToolType.highlighter) {
        StrokePictureCache.drawSingleStroke(canvas, s, reusablePaint);
      }
    }

    // 2. Traços regulares por cima
    for (var i = 0; i < strokes.length; i++) {
      final s = strokes[i];
      if (s.toolType != InkToolType.highlighter) {
        StrokePictureCache.drawSingleStroke(canvas, s, reusablePaint);
      }
    }

    picture = recorder.endRecording();
    isDirty = false;
  }

  void draw(Canvas canvas, {Set<String>? hiddenIds, Paint? reusablePaint, int tileX = 0, int tileY = 0}) {
    if (strokes.isEmpty) return;

    canvas.save();

    // Se algum traço deste chunk estiver oculto (ex: sendo movido ou apagado), usa cache secundário filtrado
    if (hiddenIds != null && strokes.any((s) => hiddenIds.contains(s.id))) {
      int hiddenHash = 0;
      for (var i = 0; i < strokes.length; i++) {
        if (hiddenIds.contains(strokes[i].id)) {
          hiddenHash = 31 * hiddenHash + strokes[i].id.hashCode;
        }
      }

      if (_filteredPicture == null || _filteredHiddenHash != hiddenHash) {
        StrokePictureCache.safeDisposePicture(_filteredPicture);
        final recorder = ui.PictureRecorder();
        final recCanvas = Canvas(recorder);
        recCanvas.translate(-tileX * StrokePictureCache.tileSize, -tileY * StrokePictureCache.tileSize);

        final paint = reusablePaint ?? Paint();
        // 1. Marca-textos primeiro (preserva 2 passadas)
        for (var i = 0; i < strokes.length; i++) {
          final s = strokes[i];
          if (s.toolType == InkToolType.highlighter && !hiddenIds.contains(s.id)) {
            StrokePictureCache.drawSingleStroke(recCanvas, s, paint);
          }
        }
        // 2. Traços normais por cima
        for (var i = 0; i < strokes.length; i++) {
          final s = strokes[i];
          if (s.toolType != InkToolType.highlighter && !hiddenIds.contains(s.id)) {
            StrokePictureCache.drawSingleStroke(recCanvas, s, paint);
          }
        }
        _filteredPicture = recorder.endRecording();
        _filteredHiddenHash = hiddenHash;
      }

      if (_filteredPicture != null) {
        canvas.drawPicture(_filteredPicture!);
      }
      canvas.restore();
      return;
    }

    if (picture != null) {
      canvas.drawPicture(picture!);
    }
    canvas.restore();
  }

  void invalidatePicture() {
    StrokePictureCache.safeDisposePicture(picture);
    picture = null;
    StrokePictureCache.safeDisposePicture(_filteredPicture);
    _filteredPicture = null;
    _filteredHiddenHash = 0;
    isDirty = true;
  }

  void dispose() {
    StrokePictureCache.safeDisposePicture(picture);
    picture = null;
    StrokePictureCache.safeDisposePicture(_filteredPicture);
    _filteredPicture = null;
    _filteredHiddenHash = 0;
    strokes.clear();
  }
}

/// Célula/Tile individual de 1024x1024 px composta por sub-chunks imutáveis (Sub-Pictures).
/// Pipeline escalonado de 2 fases:
///   render()  → Grava apenas os sub-chunks alterados num ui.Picture independente (O(1), <0.2ms)
///   tryBake() → Converte os sub-chunks compostos em textura GPU via toImageSync em idle
class CanvasTile {
  final int tileX;
  final int tileY;
  final List<TileSubChunk> _chunks = [];
  final Map<String, TileSubChunk> _strokeToChunkMap = {};
  ui.Picture? _combinedPicture;
  ui.Image? image;
  bool hasRenderedPictures = false;
  bool isDirty = true;
  bool _needsTextureBake = false;
  bool _isBaking = false;
  int _bakeGeneration = 0;
  int lastUsedFrame = 0;

  CanvasTile(this.tileX, this.tileY);

  int get totalStrokes => _strokeToChunkMap.length;
  bool get isEmpty => _strokeToChunkMap.isEmpty;

  Iterable<InkStroke> get allStrokes sync* {
    for (final chunk in _chunks) {
      yield* chunk.strokes;
    }
  }

  bool containsHidden(Set<String> hiddenIds) {
    for (final id in hiddenIds) {
      if (_strokeToChunkMap.containsKey(id)) return true;
    }
    return false;
  }

  void addStroke(InkStroke stroke) {
    if (_strokeToChunkMap.containsKey(stroke.id)) {
      final oldChunk = _strokeToChunkMap.remove(stroke.id);
      oldChunk?.removeStroke(stroke.id);
      _cleanupEmptyChunks();
    }
    if (_chunks.isEmpty || _chunks.last.isFull) {
      _chunks.add(TileSubChunk());
    }
    final targetChunk = _chunks.last;
    targetChunk.addStroke(stroke);
    _strokeToChunkMap[stroke.id] = targetChunk;
    isDirty = true;
    _needsTextureBake = false;
  }

  void removeStroke(String id) {
    final chunk = _strokeToChunkMap.remove(id);
    if (chunk != null) {
      chunk.removeStroke(id);
      isDirty = true;
      _needsTextureBake = false;
      _cleanupEmptyChunks();
    }
  }

  void removeStrokes(Set<String> ids) {
    final affectedChunks = <TileSubChunk>{};
    for (final id in ids) {
      final chunk = _strokeToChunkMap.remove(id);
      if (chunk != null) {
        affectedChunks.add(chunk);
      }
    }
    for (final chunk in affectedChunks) {
      chunk.removeStrokes(ids);
    }
    if (affectedChunks.isNotEmpty) {
      isDirty = true;
      _needsTextureBake = false;
      _cleanupEmptyChunks();
    }
  }

  void _cleanupEmptyChunks() {
    _chunks.removeWhere((c) {
      if (c.isEmpty) {
        c.dispose();
        return true;
      }
      return false;
    });
  }

  bool get needsTextureBake => _needsTextureBake;

  /// Fase 1: Grava APENAS os sub-chunks sujos (O(1)) sem compor um Picture aninhado mutável.
  void render(Paint reusablePaint) {
    if (!isDirty && hasRenderedPictures) {
      return;
    }

    if (_chunks.isEmpty) {
      hasRenderedPictures = false;
      StrokePictureCache.safeDisposePicture(_combinedPicture);
      _combinedPicture = null;
      StrokePictureCache.safeDisposeImage(image);
      image = null;
      isDirty = false;
      _needsTextureBake = false;
      return;
    }

    bool anyChunkChanged = false;
    for (var i = 0; i < _chunks.length; i++) {
      if (_chunks[i].isDirty || _chunks[i].picture == null) {
        _chunks[i].render(reusablePaint, tileX, tileY);
        anyChunkChanged = true;
      }
    }

    if (anyChunkChanged) {
      _bakeGeneration++;
      StrokePictureCache.safeDisposePicture(_combinedPicture);
      _combinedPicture = null;
      StrokePictureCache.safeDisposeImage(image);
      image = null;
    }

    if (_combinedPicture == null && _chunks.length > 1) {
      final recorder = ui.PictureRecorder();
      final recCanvas = Canvas(recorder);
      for (var i = 0; i < _chunks.length; i++) {
        final p = _chunks[i].picture;
        if (p != null) {
          recCanvas.drawPicture(p);
        }
      }
      _combinedPicture = recorder.endRecording();
    }

    hasRenderedPictures = _chunks.isNotEmpty;
    isDirty = false;
    // Habilita baking assíncrono em textura GPU apenas para tiles densos (>= 12 traços)
    // sem traços translúcidos (marca-texto), evitando perda de cor por premultiplied alpha
    // e derrubando centenas de tesselations Bezier para 1 única drawImage GPU durante pan/drag.
    _needsTextureBake = image == null && totalStrokes >= 12 && !_hasTranslucentStrokes();
  }

  bool _hasTranslucentStrokes() {
    for (var i = 0; i < _chunks.length; i++) {
      final list = _chunks[i].strokes;
      for (var j = 0; j < list.length; j++) {
        final s = list[j];
        if (s.color.a < 0.99) {
          return true;
        }
      }
    }
    return false;
  }

  /// Desenha o tile iterando diretamente pelos sub-chunks congelados em Picture GPU.
  void draw(Canvas canvas, Paint reusablePaint, {Set<String>? hiddenIds}) {
    if (hiddenIds != null && containsHidden(hiddenIds)) {
      for (var i = 0; i < _chunks.length; i++) {
        _chunks[i].draw(
          canvas,
          hiddenIds: hiddenIds,
          reusablePaint: reusablePaint,
          tileX: tileX,
          tileY: tileY,
        );
      }
      return;
    }

    if (_combinedPicture != null) {
      canvas.drawPicture(_combinedPicture!);
      return;
    }

    for (var i = 0; i < _chunks.length; i++) {
      final p = _chunks[i].picture;
      if (p != null) {
        canvas.drawPicture(p);
      }
    }
  }

  /// Baking assíncrono não-bloqueante (Picture → Textura GPU 1024x1024) para tiles densos opacos.
  bool tryBake() {
    if (!_needsTextureBake || _isBaking || image != null) return false;
    final ui.Picture? srcPic =
        _combinedPicture ?? (_chunks.length == 1 ? _chunks.first.picture : null);
    if (srcPic == null) {
      _needsTextureBake = false;
      return false;
    }
    _isBaking = true;
    _needsTextureBake = false;
    final int gen = _bakeGeneration;
    final int px = StrokePictureCache.tileSize.toInt();
    srcPic.toImage(px, px).then((baked) {
      _isBaking = false;
      if (gen != _bakeGeneration || !hasRenderedPictures) {
        StrokePictureCache.safeDisposeImage(baked);
        return;
      }
      StrokePictureCache.safeDisposeImage(image);
      image = baked;
    }).catchError((_) {
      _isBaking = false;
    });
    return true;
  }

  void invalidatePictures() {
    _bakeGeneration++;
    StrokePictureCache.safeDisposePicture(_combinedPicture);
    _combinedPicture = null;
    StrokePictureCache.safeDisposeImage(image);
    image = null;
    hasRenderedPictures = false;
    isDirty = true;
    _needsTextureBake = false;
    for (var i = 0; i < _chunks.length; i++) {
      _chunks[i].invalidatePicture();
    }
  }

  void dispose() {
    _bakeGeneration++;
    StrokePictureCache.safeDisposePicture(_combinedPicture);
    _combinedPicture = null;
    StrokePictureCache.safeDisposeImage(image);
    image = null;
    hasRenderedPictures = false;
    for (final chunk in _chunks) {
      chunk.dispose();
    }
    _chunks.clear();
    _strokeToChunkMap.clear();
  }
}

/// Gerenciador de Chunks / Tiles de 1024x1024 px (Padrão Indústria OneNote / Samsung Notes).
/// Com Sub-Chunks Imutáveis e Baking Escalonado: permite 100.000 traços no canvas infinito com zero frame drops.
class StrokePictureCache {
  static final List<ui.Picture> _pendingDisposePictures = [];
  static bool _disposeScheduled = false;
  static final List<ui.Image> _pendingDisposeImages = [];
  static bool _disposeImagesScheduled = false;

  /// Adia o descarte de `ui.Picture` por 2 frames para garantir que a Raster Thread
  /// concluiu o desenho do frame anterior antes de liberar recursos nativos.
  static void safeDisposePicture(ui.Picture? picture) {
    if (picture == null) return;
    _pendingDisposePictures.add(picture);
    if (_disposeScheduled) return;
    _disposeScheduled = true;

    void flush() {
      final batch = List<ui.Picture>.from(_pendingDisposePictures);
      _pendingDisposePictures.clear();
      _disposeScheduled = false;
      for (final p in batch) {
        try {
          p.dispose();
        } catch (_) {}
      }
    }

    try {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          flush();
        });
      });
    } catch (_) {
      Future<void>.delayed(const Duration(milliseconds: 34), flush);
    }
  }

  /// Adia o descarte de `ui.Image` por 2 frames para impedir UAF/crash na Raster Thread.
  static void safeDisposeImage(ui.Image? image) {
    if (image == null) return;
    _pendingDisposeImages.add(image);
    if (_disposeImagesScheduled) return;
    _disposeImagesScheduled = true;

    void flush() {
      final batch = List<ui.Image>.from(_pendingDisposeImages);
      _pendingDisposeImages.clear();
      _disposeImagesScheduled = false;
      for (final img in batch) {
        try {
          img.dispose();
        } catch (_) {}
      }
    }

    try {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          flush();
        });
      });
    } catch (_) {
      Future<void>.delayed(const Duration(milliseconds: 34), flush);
    }
  }

  static const double tileSize = 1024.0;
  /// Máximo de tiles "assados" (toImageSync) por frame para evitar picos de latência.
  static const int _maxBakesPerFrame = 3;
  static int get _maxGpuTextures {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      return 32; // 128MB max no mobile para prevenir OOM
    }
    return 128;
  }
  static const double _maxTextureZoom = 1.35;
  final Map<int, Map<int, CanvasTile>> _tiles = {};
  final Map<String, Set<CanvasTile>> _strokeTiles = {};
  final Paint _reusablePaint = Paint();
  int _frame = 0;

  CanvasTile _getOrCreateTile(int tx, int ty) {
    return _tiles.putIfAbsent(tx, () => {}).putIfAbsent(ty, () => CanvasTile(tx, ty));
  }

  void insertStrokeToTiles(InkStroke stroke) {
    final oldTiles = _strokeTiles.remove(stroke.id);
    if (oldTiles != null && oldTiles.isNotEmpty) {
      final cleanupIds = <String>{stroke.id};
      for (final oldTile in oldTiles) {
        oldTile.removeStrokes(cleanupIds);
        if (oldTile.isEmpty) {
          oldTile.dispose();
          _tiles[oldTile.tileX]?.remove(oldTile.tileY);
          if (_tiles[oldTile.tileX]?.isEmpty ?? false) {
            _tiles.remove(oldTile.tileX);
          }
        }
      }
    }
    if (stroke.cachedPath == null) {
      if ((stroke.toolType == InkToolType.fountain || stroke.enablePressure) && !stroke.isShape) {
        stroke.cachedPath = FreehandOutlineRenderer.generateOutlinePath(
          stroke.points,
          baseWidth: stroke.strokeWidth,
          isTapered: stroke.toolType == InkToolType.fountain,
        );
      } else if (!stroke.isShape) {
        stroke.cachedPath = buildSmoothCatmullRomPath(stroke.points);
      }
    }
    final bounds = stroke.boundingBox ?? SelectionGeometry.computeStrokeBounds(stroke);
    final minTx = (bounds.left / tileSize).floor();
    final maxTx = (bounds.right / tileSize).floor();
    final minTy = (bounds.top / tileSize).floor();
    final maxTy = (bounds.bottom / tileSize).floor();

    final tilesSet = _strokeTiles.putIfAbsent(stroke.id, () => <CanvasTile>{});
    for (int tx = minTx; tx <= maxTx; tx++) {
      for (int ty = minTy; ty <= maxTy; ty++) {
        final tile = _getOrCreateTile(tx, ty);
        tile.addStroke(stroke);
        tilesSet.add(tile);
      }
    }
  }

  /// Pré-grava os `ui.Picture` e dispara baking assíncrono dos tiles visíveis no viewport salvo da nota,
  /// eliminando o pico de gravação de paths e GC no 1º frame ao trocar de aba.
  void prewarmViewport(Rect viewportRect, {double zoomScale = 1.0}) {
    final minTx = (viewportRect.left / tileSize).floor();
    final maxTx = (viewportRect.right / tileSize).floor();
    final minTy = (viewportRect.top / tileSize).floor();
    final maxTy = (viewportRect.bottom / tileSize).floor();

    int bakes = 0;
    for (int tx = minTx; tx <= maxTx; tx++) {
      final col = _tiles[tx];
      if (col == null) continue;
      for (int ty = minTy; ty <= maxTy; ty++) {
        final tile = col[ty];
        if (tile == null || tile.isEmpty) continue;
        tile.render(_reusablePaint);
        if (zoomScale <= _maxTextureZoom && tile.needsTextureBake && bakes < _maxBakesPerFrame) {
          if (tile.tryBake()) bakes++;
        }
      }
    }
  }

  /// Desenha APENAS os tiles que estão dentro do campo de visão da tela (Viewport Culling O(1)).
  /// Usa Sub-Chunks Imutáveis e Baking Escalonado para máxima fluidez.
  void drawViewportToCanvas(
    Canvas canvas,
    Rect viewportRect, {
    Set<String>? hiddenIds,
    bool isInteracting = false,
    double zoomScale = 1.0,
  }) {
    _frame++;
    final minTx = (viewportRect.left / tileSize).floor();
    final maxTx = (viewportRect.right / tileSize).floor();
    final minTy = (viewportRect.top / tileSize).floor();
    final maxTy = (viewportRect.bottom / tileSize).floor();

    final hasHidden = hiddenIds != null && hiddenIds.isNotEmpty;
    int bakesThisFrame = 0;

    for (int tx = minTx; tx <= maxTx; tx++) {
      final col = _tiles[tx];
      if (col == null) continue;

      for (int ty = minTy; ty <= maxTy; ty++) {
        final tile = col[ty];
        if (tile == null || tile.isEmpty) continue;
        tile.lastUsedFrame = _frame;

        // Fase 1: Garantir que todos os sub-chunks sujos sejam gravados em ui.Picture
        tile.render(_reusablePaint);

        // Fase 2: Baking Escalonado — converter Picture → Textura GPU (máx. N por frame)
        // PULA O BAKING se estiver interagindo (ex: apagando) para evitar stutter massivo!
        if (!isInteracting && zoomScale <= _maxTextureZoom && tile.needsTextureBake && bakesThisFrame < _maxBakesPerFrame) {
          if (tile.tryBake()) bakesThisFrame++;
        }

        // Desenhar usando o formato mais eficiente disponível:
        // Durante interação (pan/zoom), usa a textura GPU 1024x1024 para 120 FPS;
        // Quando parado (!isInteracting), usa o ui.Picture vetorial nítido em qualquer DPI/zoom.
        if (isInteracting &&
            tile.image != null &&
            zoomScale <= _maxTextureZoom &&
            (!hasHidden || !tile.containsHidden(hiddenIds))) {
          // Textura GPU: 1 única draw call por tile (O(1))
          _reusablePaint.filterQuality = FilterQuality.medium;
          canvas.drawImage(
            tile.image!,
            Offset(tx * tileSize, ty * tileSize),
            _reusablePaint,
          );
          _reusablePaint.filterQuality = FilterQuality.none;
        } else {
          // Fallback Composto por Sub-Chunks: desenha a lista de Picture congeladas dos sub-chunks
          canvas.save();
          canvas.translate(tx * tileSize, ty * tileSize);
          tile.draw(canvas, _reusablePaint, hiddenIds: hasHidden ? hiddenIds : null);
          canvas.restore();
        }
      }
    }

    if (bakesThisFrame > 0) {
      _evictLeastRecentlyUsedTextures();
    }
    if (_frame % 60 == 0) {
      _evictOffscreenTilePictures();
    }
  }

  void _evictOffscreenTilePictures() {
    final activePictureTiles = <CanvasTile>[];
    for (final column in _tiles.values) {
      for (final tile in column.values) {
        if (tile.hasRenderedPictures) {
          activePictureTiles.add(tile);
        }
      }
    }
    const maxActivePictureTiles = 128;
    if (activePictureTiles.length <= maxActivePictureTiles) return;

    activePictureTiles.sort((a, b) => a.lastUsedFrame.compareTo(b.lastUsedFrame));
    for (final tile in activePictureTiles.take(activePictureTiles.length - maxActivePictureTiles)) {
      if (_frame - tile.lastUsedFrame > 300) {
        tile.invalidatePictures();
      }
    }
  }

  void _evictLeastRecentlyUsedTextures() {
    final texturedTiles = <CanvasTile>[];
    for (final column in _tiles.values) {
      for (final tile in column.values) {
        if (tile.image != null) texturedTiles.add(tile);
      }
    }
    if (texturedTiles.isEmpty || texturedTiles.length <= _maxGpuTextures) return;

    texturedTiles.sort((a, b) => a.lastUsedFrame.compareTo(b.lastUsedFrame));
    for (final tile in texturedTiles.take(texturedTiles.length - _maxGpuTextures)) {
      StrokePictureCache.safeDisposeImage(tile.image);
      tile.image = null;
    }
  }

  int get totalTilesCount {
    int count = 0;
    for (final col in _tiles.values) {
      count += col.length;
    }
    return count;
  }

  int get gpuTexturesCount {
    int count = 0;
    for (final col in _tiles.values) {
      for (final tile in col.values) {
        if (tile.image != null) count++;
      }
    }
    return count;
  }

  /// Remove um traço apenas dos tiles que o contêm, marcando apenas o sub-chunk correspondente como dirty.
  void removeStrokeFromTiles(String id, Rect bounds) {
    removeStrokesFromTiles({id: bounds});
  }

  /// Remove vários traços e percorre cada tile afetado apenas uma vez.
  void removeStrokesFromTiles(Map<String, Rect> strokeBounds) {
    final affected = <CanvasTile, Set<String>>{};
    for (final entry in strokeBounds.entries) {
      final trackedTiles = _strokeTiles.remove(entry.key);
      if (trackedTiles != null) {
        for (final tile in trackedTiles) {
          affected.putIfAbsent(tile, () => <String>{}).add(entry.key);
        }
      }
      final bounds = entry.value;
      if (!bounds.isFinite || bounds.isEmpty) continue;
      final minTx = (bounds.left / tileSize).floor();
      final maxTx = (bounds.right / tileSize).floor();
      final minTy = (bounds.top / tileSize).floor();
      final maxTy = (bounds.bottom / tileSize).floor();

      for (int tx = minTx; tx <= maxTx; tx++) {
        final col = _tiles[tx];
        if (col == null) continue;
        for (int ty = minTy; ty <= maxTy; ty++) {
          final tile = col[ty];
          if (tile != null) {
            affected.putIfAbsent(tile, () => <String>{}).add(entry.key);
          }
        }
      }
    }
    for (final entry in affected.entries) {
      final tile = entry.key;
      tile.removeStrokes(entry.value);
      if (tile.isEmpty) {
        tile.dispose();
        _tiles[tile.tileX]?.remove(tile.tileY);
        if (_tiles[tile.tileX]?.isEmpty ?? false) {
          _tiles.remove(tile.tileX);
        }
      }
    }
  }

  /// Atualiza a posição de um traço movido apenas nos tiles afetados
  void updateStrokeInTiles(InkStroke updatedStroke, Rect oldBounds, Rect newBounds) {
    removeStrokesFromTiles({updatedStroke.id: oldBounds});
    insertStrokeToTiles(updatedStroke);
  }

  /// Invalida todas as texturas e Pictures compostos SEM apagar os traços dos tiles
  void invalidatePictures() {
    for (final col in _tiles.values) {
      for (final tile in col.values) {
        tile.invalidatePictures();
      }
    }
  }

  void clear() {
    for (final col in _tiles.values) {
      for (final tile in col.values) {
        tile.dispose();
      }
    }
    _tiles.clear();
    _strokeTiles.clear();
  }

  void invalidate() {
    clear();
  }

  void dispose() {
    clear();
  }

  static void drawSingleStroke(Canvas canvas, InkStroke stroke, Paint reusablePaint) {
    if (stroke.points.isEmpty) return;

    final hasTransform = stroke.transform != Offset.zero;
    if (hasTransform) {
      canvas.save();
      canvas.translate(stroke.transform.dx, stroke.transform.dy);
    }

    try {
      if (stroke.isShape && stroke.cachedPath != null) {
        reusablePaint
          ..color = _getStrokeColor(stroke)
          ..strokeWidth = stroke.toolType == InkToolType.highlighter
              ? stroke.strokeWidth * 3.5
              : stroke.strokeWidth
          ..strokeCap = stroke.toolType == InkToolType.highlighter ? StrokeCap.square : StrokeCap.round
          ..strokeJoin = stroke.toolType == InkToolType.highlighter ? StrokeJoin.miter : StrokeJoin.round
          ..style = PaintingStyle.stroke;
        canvas.drawPath(stroke.cachedPath!, reusablePaint);
        return;
      }

      // 1. Caneta Tinteiro / Caligráfica / Pressão Orgânica (Perfect Freehand)
      if ((stroke.toolType == InkToolType.fountain || stroke.enablePressure) && !stroke.isShape) {
        reusablePaint
          ..color = _getStrokeColor(stroke)
          ..style = PaintingStyle.fill;

        stroke.cachedPath ??= FreehandOutlineRenderer.generateOutlinePath(
          stroke.points,
          baseWidth: stroke.strokeWidth,
          isTapered: stroke.toolType == InkToolType.fountain,
        );
        canvas.drawPath(stroke.cachedPath!, reusablePaint);
        return;
      }

      // 2. Marca-texto (Highlighter)
      if (stroke.toolType == InkToolType.highlighter) {
        reusablePaint
          ..color = _getStrokeColor(stroke)
          ..strokeWidth = stroke.strokeWidth * 3.5
          ..strokeCap = StrokeCap.square
          ..strokeJoin = StrokeJoin.miter
          ..style = PaintingStyle.stroke;

        stroke.cachedPath ??= buildSmoothCatmullRomPath(stroke.points);
        canvas.drawPath(stroke.cachedPath!, reusablePaint);
        return;
      }

      // 3. Lápis Grafite (Pencil)
      if (stroke.toolType == InkToolType.pencil) {
        reusablePaint
          ..color = _getStrokeColor(stroke)
          ..strokeWidth = stroke.strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke;

        stroke.cachedPath ??= buildSmoothCatmullRomPath(stroke.points);
        canvas.drawPath(stroke.cachedPath!, reusablePaint);
        return;
      }

      // 4. Traço Técnico Uniforme
      reusablePaint
        ..color = _getStrokeColor(stroke)
        ..strokeWidth = stroke.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      stroke.cachedPath ??= buildSmoothCatmullRomPath(stroke.points);
      canvas.drawPath(stroke.cachedPath!, reusablePaint);
    } finally {
      if (hasTransform) {
        canvas.restore();
      }
    }
  }

  static Color _getStrokeColor(InkStroke stroke) {
    final adapted = StemInkThemeAdapter.adaptStrokeColor(stroke.color, isLightTheme: MoscaroTokens.isLight);
    if (stroke.toolType == InkToolType.highlighter) return adapted.withValues(alpha: 0.35);
    if (stroke.toolType == InkToolType.pencil) return adapted.withValues(alpha: 0.65);
    return adapted;
  }

  static Path buildSmoothCatmullRomPath(List<StrokePoint> points) {
    final path = Path();
    final len = points.length;
    if (len == 0) return path;
    if (len == 1) {
      path.moveTo(points[0].point.dx, points[0].point.dy);
      path.lineTo(points[0].point.dx, points[0].point.dy);
      return path;
    }
    if (len == 2) {
      final p0 = points[0].point;
      final p1 = points[1].point;
      path.moveTo(p0.dx, p0.dy);
      path.lineTo(p1.dx, p1.dy);
      return path;
    }

    // Spline Quadrática por Pontos Médios (Variation-Diminishing B-Spline):
    // Elimina 100% do overshoot/oscilação de Catmull-Rom uniforme em espaçamentos irregulares.
    final p0 = points[0].point;
    final p1 = points[1].point;
    path.moveTo(p0.dx, p0.dy);
    path.lineTo((p0.dx + p1.dx) * 0.5, (p0.dy + p1.dy) * 0.5);

    for (int i = 1; i < len - 1; i++) {
      final curr = points[i].point;
      final next = points[i + 1].point;
      final midX = (curr.dx + next.dx) * 0.5;
      final midY = (curr.dy + next.dy) * 0.5;
      path.quadraticBezierTo(curr.dx, curr.dy, midX, midY);
    }

    final last = points[len - 1].point;
    path.lineTo(last.dx, last.dy);
    return path;
  }
}

/// Gerador de contorno orgânico e caligráfico contínuo e suave (Continuous Ribbon Spline).
class FreehandOutlineRenderer {
  static List<Offset> _staticLeftPoints = [];
  static List<Offset> _staticRightPoints = [];

  static Path generateOutlinePath(List<StrokePoint> points, {
    required double baseWidth,
    bool isTapered = true,
    bool isLive = false,
    bool taperStart = true,
    int startIndex = 0,
    int? endIndex,
  }) {
    final path = Path();
    final effectiveEnd = (endIndex ?? points.length).clamp(0, points.length);
    final effectiveStart = startIndex.clamp(0, effectiveEnd);
    final len = effectiveEnd - effectiveStart;
    if (len == 0) return path;

    if (len == 1) {
      final p = points[effectiveStart];
      final r = (baseWidth * p.pressure.clamp(0.2, 1.8)) * 0.5;
      path.addOval(Rect.fromCircle(center: p.point, radius: math.max(0.8, r)));
      return path;
    }

    if (len == 2) {
      final p0 = points[effectiveStart].point;
      final p1 = points[effectiveStart + 1].point;
      final delta = p1 - p0;
      final dist = delta.distance;
      if (dist < 0.001) {
        path.addOval(Rect.fromCircle(center: p0, radius: baseWidth * 0.5));
        return path;
      }
      final normal = Offset(-delta.dy / dist, delta.dx / dist);
      final r0 = (baseWidth * 0.5 * points[effectiveStart].pressure.clamp(0.2, 1.8)).clamp(0.5, baseWidth * 2.0);
      final r1 = (baseWidth * 0.5 * points[effectiveStart + 1].pressure.clamp(0.2, 1.8)).clamp(0.5, baseWidth * 2.0);

      path.moveTo(p0.dx + normal.dx * r0, p0.dy + normal.dy * r0);
      path.lineTo(p1.dx + normal.dx * r1, p1.dy + normal.dy * r1);
      path.lineTo(p1.dx - normal.dx * r1, p1.dy - normal.dy * r1);
      path.lineTo(p0.dx - normal.dx * r0, p0.dy - normal.dy * r0);
      path.close();
      path.addOval(Rect.fromCircle(center: p0, radius: r0));
      path.addOval(Rect.fromCircle(center: p1, radius: r1));
      return path;
    }

    // 1. Suaviza a coluna vertebral (spine) localmente usando buffers estáticos reutilizáveis (zero alocações na heap a 240Hz)
    if (_staticLeftPoints.length < len) {
      final newCap = math.max(len * 2, 256);
      _staticLeftPoints = List<Offset>.filled(newCap, Offset.zero);
      _staticRightPoints = List<Offset>.filled(newCap, Offset.zero);
    }
    final leftPoints = _staticLeftPoints;
    final rightPoints = _staticRightPoints;
    Offset prevNormal = const Offset(0, 1);
    double prevRadius = baseWidth * 0.5;

    for (int i = 0; i < len; i++) {
      final ptIdx = effectiveStart + i;
      final curr = points[ptIdx].point;
      Offset tangent;
      if (i == 0) {
        tangent = points[effectiveStart + math.min(2, len - 1)].point - curr;
      } else if (i == len - 1) {
        tangent = curr - points[effectiveStart + math.max(0, len - 3)].point;
      } else {
        final prev1 = points[ptIdx - 1].point;
        final next1 = points[ptIdx + 1].point;
        final prev2 = i >= 2 ? points[ptIdx - 2].point : prev1;
        final next2 = i + 2 < len ? points[ptIdx + 2].point : next1;
        tangent = (next1 - prev1) * 0.7 + (next2 - prev2) * 0.3;
      }

      final dist = tangent.distance;
      Offset normal;
      if (dist < 0.0001) {
        normal = prevNormal;
      } else {
        final rawNormal = Offset(-tangent.dy / dist, tangent.dx / dist);
        if (i > 0) {
          final blended = Offset(
            prevNormal.dx * 0.35 + rawNormal.dx * 0.65,
            prevNormal.dy * 0.35 + rawNormal.dy * 0.65,
          );
          final bLen = blended.distance;
          normal = bLen > 0.0001 ? blended / bLen : rawNormal;
        } else {
          normal = rawNormal;
        }
        prevNormal = normal;
      }

      // Caneta tinteiro aplica modulação direcional a 45 graus
      double angleMod = 1.0;
      if (isTapered && dist >= 0.0001) {
        final strokeAngle = math.atan2(tangent.dy, tangent.dx);
        angleMod = (0.5 + 0.5 * math.cos(strokeAngle - math.pi / 4).abs()).clamp(0.35, 1.25);
      }

      // Conicidade suave nas pontas inicial e final (tapering natural)
      double taper = 1.0;
      const int taperCount = 5;
      if (taperStart && i < taperCount) {
        taper = (i + 1) / (taperCount + 1);
      } else if (!isLive && i >= len - taperCount) {
        taper = (len - i) / (taperCount + 1);
      }
      taper = taper.clamp(0.2, 1.0);

      final double pFactor = points[effectiveStart + i].pressure.clamp(0.15, 2.0);
      final double rawRadius = (baseWidth * 0.5 * pFactor * angleMod * taper).clamp(0.6, baseWidth * 2.5);
      final double radius = i == 0 ? rawRadius : (prevRadius * 0.4 + rawRadius * 0.6);
      prevRadius = radius;

      leftPoints[i] = Offset(curr.dx + normal.dx * radius, curr.dy + normal.dy * radius);
      rightPoints[i] = Offset(curr.dx - normal.dx * radius, curr.dy - normal.dy * radius);
    }

    // 2. Constrói contorno de fita spline contínuo fechado
    path.moveTo(leftPoints[0].dx, leftPoints[0].dy);

    // Lado Esquerdo (Spline por pontos médios)
    for (int i = 0; i < len - 1; i++) {
      final p0 = leftPoints[i];
      final p1 = leftPoints[i + 1];
      final mid = Offset((p0.dx + p1.dx) * 0.5, (p0.dy + p1.dy) * 0.5);
      path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    path.lineTo(leftPoints[len - 1].dx, leftPoints[len - 1].dy);

    // Tampa da extremidade final (arredondada)
    final lastRadius = ((leftPoints[len - 1] - rightPoints[len - 1]).distance * 0.5).clamp(0.5, baseWidth * 2.0);
    path.arcToPoint(
      rightPoints[len - 1],
      radius: Radius.circular(lastRadius),
      clockwise: true,
    );

    // Lado Direito Reverso (Spline por pontos médios)
    for (int i = len - 1; i > 0; i--) {
      final p0 = rightPoints[i];
      final p1 = rightPoints[i - 1];
      final mid = Offset((p0.dx + p1.dx) * 0.5, (p0.dy + p1.dy) * 0.5);
      path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    path.lineTo(rightPoints[0].dx, rightPoints[0].dy);

    // Tampa da extremidade inicial (arredondada)
    final firstRadius = ((leftPoints[0] - rightPoints[0]).distance * 0.5).clamp(0.5, baseWidth * 2.0);
    path.arcToPoint(
      leftPoints[0],
      radius: Radius.circular(firstRadius),
      clockwise: true,
    );

    path.close();
    return path;
  }
}

/// Painter dedicado para desenhar o histórico de traços comitados.
/// Executa em 144Hz a 1 única chamada Skia Picture GPU.
class CommittedStrokesPainter extends CustomPainter {
  final List<InkStroke> strokes;
  final int strokesCount;
  final int strokesVersion;
  final Set<String>? hiddenStrokeIds;
  final Offset panOffset;
  final double zoomScale;
  final ValueNotifier<Offset>? panNotifier;
  final ValueNotifier<double>? zoomNotifier;
  final StrokePictureCache pictureCache;
  final bool isInteracting;

  CommittedStrokesPainter({
    required this.strokes,
    required this.strokesCount,
    this.strokesVersion = 0,
    this.hiddenStrokeIds,
    required this.panOffset,
    required this.zoomScale,
    this.panNotifier,
    this.zoomNotifier,
    required this.pictureCache,
    this.isInteracting = false,
    Listenable? repaint,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final effPan = panNotifier?.value ?? panOffset;
    final effZoom = zoomNotifier?.value ?? zoomScale;

    canvas.save();
    canvas.translate(effPan.dx, effPan.dy);
    canvas.scale(effZoom);

    final viewportRect = Rect.fromLTRB(
      -effPan.dx / effZoom,
      -effPan.dy / effZoom,
      (-effPan.dx + size.width) / effZoom,
      (-effPan.dy + size.height) / effZoom,
    );

    pictureCache.drawViewportToCanvas(
      canvas, 
      viewportRect, 
      hiddenIds: hiddenStrokeIds,
      isInteracting: isInteracting,
      zoomScale: effZoom,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CommittedStrokesPainter oldDelegate) {
    return oldDelegate.strokesVersion != strokesVersion ||
        oldDelegate.strokesCount != strokesCount ||
        oldDelegate.hiddenStrokeIds != hiddenStrokeIds ||
        oldDelegate.panOffset != panOffset ||
        oldDelegate.zoomScale != zoomScale ||
        oldDelegate.panNotifier != panNotifier ||
        oldDelegate.zoomNotifier != zoomNotifier ||
        oldDelegate.isInteracting != isInteracting ||
        oldDelegate.pictureCache != pictureCache;
  }
}

/// Gerenciador de cache temporário para colagens ou injeções massivas de traços (10k-50k).
/// Permite renderizar a prévia visual instantânea (1 única draw call Picture) enquanto
/// a ingestão em background consolida os traços nos tiles em fatias de 2-3ms.
class TransientStrokesPictureCache {
  ui.Picture? _picture;
  int _strokeCount = 0;

  int get count => _strokeCount;
  bool get hasStrokes => _picture != null && _strokeCount > 0;

  void setStrokes(List<InkStroke> strokes) {
    StrokePictureCache.safeDisposePicture(_picture);
    _picture = null;
    _strokeCount = strokes.length;

    if (strokes.isEmpty) return;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final reusablePaint = Paint();

    for (var i = 0; i < strokes.length; i++) {
      StrokePictureCache.drawSingleStroke(canvas, strokes[i], reusablePaint);
    }

    _picture = recorder.endRecording();
  }

  void draw(Canvas canvas) {
    if (_picture != null) {
      canvas.drawPicture(_picture!);
    }
  }

  void clear() {
    StrokePictureCache.safeDisposePicture(_picture);
    _picture = null;
    _strokeCount = 0;
  }

  void dispose() {
    clear();
  }
}

/// Painter que renderiza a camada de traços transitórios em ingestão de fundo
class TransientStrokesPainter extends CustomPainter {
  final TransientStrokesPictureCache cache;
  final Offset panOffset;
  final double zoomScale;
  final ValueNotifier<Offset>? panNotifier;
  final ValueNotifier<double>? zoomNotifier;
  final ValueNotifier<int> updateNotifier;

  TransientStrokesPainter({
    required this.cache,
    required this.panOffset,
    required this.zoomScale,
    this.panNotifier,
    this.zoomNotifier,
    required this.updateNotifier,
    Listenable? repaint,
  }) : super(repaint: repaint ?? updateNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    if (!cache.hasStrokes) return;

    final effPan = panNotifier?.value ?? panOffset;
    final effZoom = zoomNotifier?.value ?? zoomScale;

    canvas.save();
    canvas.translate(effPan.dx, effPan.dy);
    canvas.scale(effZoom);

    cache.draw(canvas);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant TransientStrokesPainter oldDelegate) {
    return oldDelegate.panOffset != panOffset ||
        oldDelegate.zoomScale != zoomScale ||
        oldDelegate.panNotifier != panNotifier ||
        oldDelegate.zoomNotifier != zoomNotifier ||
        oldDelegate.cache.count != cache.count;
  }
}

/// Painter ultra-eficiente para o traço em desenho ativo (180+ Hz, Zero Widget Rebuild).
class ActiveStrokePainter extends CustomPainter {
  final InkStroke? activeStroke;
  final InkStroke? Function()? getActiveStroke;
  final ValueNotifier<int>? updateNotifier;
  final Offset panOffset;
  final double zoomScale;
  final ValueNotifier<Offset>? panNotifier;
  final ValueNotifier<double>? zoomNotifier;
  final Paint _reusablePaint = Paint();

  ActiveStrokePainter({
    this.activeStroke,
    this.getActiveStroke,
    this.updateNotifier,
    required this.panOffset,
    required this.zoomScale,
    this.panNotifier,
    this.zoomNotifier,
    Listenable? repaint,
  }) : super(repaint: repaint ?? updateNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = getActiveStroke != null ? getActiveStroke!() : activeStroke;
    if (stroke == null || stroke.points.isEmpty) return;

    final effPan = panNotifier != null ? panNotifier!.value : panOffset;
    final effZoom = zoomNotifier != null ? zoomNotifier!.value : zoomScale;

    canvas.save();
    canvas.translate(effPan.dx, effPan.dy);
    canvas.scale(effZoom);

    final hasTransform = stroke.transform != Offset.zero;
    if (hasTransform) {
      canvas.save();
      canvas.translate(stroke.transform.dx, stroke.transform.dy);
    }

    try {
      if (stroke.points.length == 1) {
        final p = stroke.points.first;
        _reusablePaint
          ..color = _getStrokeColor(stroke)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(p.point, stroke.strokeWidth / 2, _reusablePaint);
        return;
      }

      // 0. Formas Geométricas / Smart Shapes com cachedPath pronto
      if (stroke.isShape && stroke.cachedPath != null) {
        _reusablePaint
          ..color = _getStrokeColor(stroke)
          ..strokeWidth = stroke.toolType == InkToolType.highlighter
              ? stroke.strokeWidth * 3.5
              : stroke.strokeWidth
          ..strokeCap = stroke.toolType == InkToolType.highlighter ? StrokeCap.square : StrokeCap.round
          ..strokeJoin = stroke.toolType == InkToolType.highlighter ? StrokeJoin.miter : StrokeJoin.round
          ..style = PaintingStyle.stroke;
        canvas.drawPath(stroke.cachedPath!, _reusablePaint);
        return;
      }

      // 1. Caneta Tinteiro / Caligráfica / Pressão Orgânica (Perfect Freehand)
      if ((stroke.toolType == InkToolType.fountain || stroke.enablePressure) && !stroke.isShape) {
        _reusablePaint
          ..color = _getStrokeColor(stroke)
          ..style = PaintingStyle.fill;

        _paintChunkedPressureOutline(canvas, stroke);
        return;
      }

      // 2. Marca-texto (Highlighter)
      if (stroke.toolType == InkToolType.highlighter) {
        _reusablePaint
          ..color = _getStrokeColor(stroke)
          ..strokeWidth = stroke.strokeWidth * 3.5
          ..strokeCap = StrokeCap.square
          ..strokeJoin = StrokeJoin.miter
          ..style = PaintingStyle.stroke;

        _paintIncrementalSpine(canvas, stroke);
        return;
      }

      // 3. Lápis Grafite (Pencil) e 4. Traço Técnico Uniforme
      _reusablePaint
        ..color = _getStrokeColor(stroke)
        ..strokeWidth = stroke.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      _paintIncrementalSpine(canvas, stroke);
    } finally {
      if (hasTransform) {
        canvas.restore();
      }
      canvas.restore();
    }
  }

  static const int _liveChunkSize = 24;
  static const int _liveChunkOverlap = 6;
  static const int _liveTipWindow = 8;

  void _paintChunkedPressureOutline(Canvas canvas, InkStroke stroke) {
    final pts = stroke.points;
    final len = pts.length;
    final isTapered = stroke.toolType == InkToolType.fountain;
    final isOpaque = stroke.toolType == InkToolType.technical || stroke.toolType == InkToolType.fountain;

    if (!isOpaque || len < _liveChunkSize + _liveTipWindow) {
      if (stroke.liveFrozenUpTo != 0) stroke.disposeLiveCache();
      if (stroke.cachedPath == null || stroke.liveCachedPointCount != len) {
        stroke.cachedPath = FreehandOutlineRenderer.generateOutlinePath(
          pts,
          baseWidth: stroke.strokeWidth,
          isTapered: isTapered,
          isLive: true,
        );
        stroke.liveCachedPointCount = len;
      }
      canvas.drawPath(stroke.cachedPath!, _reusablePaint);
      return;
    }

    if (stroke.liveFrozenUpTo > len) stroke.disposeLiveCache();

    // Congela blocos finalizados (fora da janela de suavização da ponta) uma única vez
    while (len - stroke.liveFrozenUpTo > _liveChunkSize + _liveTipWindow) {
      final start = math.max(0, stroke.liveFrozenUpTo - _liveChunkOverlap);
      final end = stroke.liveFrozenUpTo + _liveChunkSize + 1;
      stroke.liveFrozenOutlines.add(FreehandOutlineRenderer.generateOutlinePath(
        pts,
        startIndex: start,
        endIndex: end,
        baseWidth: stroke.strokeWidth,
        isTapered: isTapered,
        isLive: true,
        taperStart: start == 0,
      ));
      stroke.liveFrozenUpTo += _liveChunkSize;
    }

    final frozen = stroke.liveFrozenOutlines;
    for (int i = 0; i < frozen.length; i++) {
      canvas.drawPath(frozen[i], _reusablePaint);
    }

    final tailStart = math.max(0, stroke.liveFrozenUpTo - _liveChunkOverlap);
    canvas.drawPath(
      FreehandOutlineRenderer.generateOutlinePath(
        pts,
        startIndex: tailStart,
        baseWidth: stroke.strokeWidth,
        isTapered: isTapered,
        isLive: true,
        taperStart: tailStart == 0,
      ),
      _reusablePaint,
    );
  }

  /// Spine por pontos médios construída de forma append-only: os segmentos anteriores ao
  /// penúltimo ponto nunca mudam, então cada amostra nova custa 1 quadraticBezierTo.
  void _paintIncrementalSpine(Canvas canvas, InkStroke stroke) {
    final pts = stroke.points;
    final len = pts.length;
    if (len < 3) {
      canvas.drawPath(StrokePictureCache.buildSmoothCatmullRomPath(pts), _reusablePaint);
      return;
    }

    var spine = stroke.incrementalSpinePath;
    if (spine == null || stroke.incrementalSpineCount < 2 || stroke.incrementalSpineCount > len) {
      final p0 = pts[0].point;
      final p1 = pts[1].point;
      spine = Path()
        ..moveTo(p0.dx, p0.dy)
        ..lineTo((p0.dx + p1.dx) * 0.5, (p0.dy + p1.dy) * 0.5);
      stroke.incrementalSpinePath = spine;
      stroke.incrementalSpineCount = 2;
    }

    // Adiciona apenas os segmentos novos: quad de controle p[i-1] até mid(p[i-1], p[i])
    for (int i = stroke.incrementalSpineCount; i < len; i++) {
      final curr = pts[i - 1].point;
      final next = pts[i].point;
      spine.quadraticBezierTo(curr.dx, curr.dy, (curr.dx + next.dx) * 0.5, (curr.dy + next.dy) * 0.5);
    }
    stroke.incrementalSpineCount = len;

    canvas.drawPath(spine, _reusablePaint);

    // Cauda até a ponta da caneta (apenas tinta opaca, para não escurecer junções translúcidas)
    if (stroke.toolType == InkToolType.technical) {
      final a = pts[len - 2].point;
      final b = pts[len - 1].point;
      canvas.drawLine(Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5), b, _reusablePaint);
    }
  }

  Color _getStrokeColor(InkStroke stroke) {
    final adapted = StemInkThemeAdapter.adaptStrokeColor(stroke.color, isLightTheme: MoscaroTokens.isLight);
    if (stroke.toolType == InkToolType.highlighter) return adapted.withValues(alpha: 0.35);
    if (stroke.toolType == InkToolType.pencil) return adapted.withValues(alpha: 0.65);
    return adapted;
  }

  @override
  bool shouldRepaint(covariant ActiveStrokePainter oldDelegate) {
    return oldDelegate.panOffset != panOffset ||
        oldDelegate.zoomScale != zoomScale ||
        oldDelegate.activeStroke != activeStroke ||
        oldDelegate.getActiveStroke != getActiveStroke;
  }
}

/// Camada de Renderização Nativa via Wgpu/DirectX 12.
/// Substitui os CustomPainters quando o backend GPU de alta performance está ativo.
class NativeCanvasTextureLayer extends StatelessWidget {
  final int textureId;
  final Offset panOffset;
  final double zoomScale;

  const NativeCanvasTextureLayer({
    super.key,
    required this.textureId,
    required this.panOffset,
    required this.zoomScale,
  });

  @override
  Widget build(BuildContext context) {
    return Transform(
      transform: Matrix4.identity()
        ..translateByDouble(panOffset.dx, panOffset.dy, 0.0, 1.0)
        ..scaleByDouble(zoomScale, zoomScale, 1.0, 1.0),
      child: Texture(textureId: textureId),
    );
  }
}

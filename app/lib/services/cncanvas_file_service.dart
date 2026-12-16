import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/painting.dart';
import '../widgets/note_models.dart';
import '../widgets/ink_models.dart';
import '../widgets/selection_models.dart';
import '../widgets/canvas_dot_grid_painter.dart';
import '../widgets/undo_commands.dart';
import '../models/canvas_card_model.dart';
import '../models/ai_message_model.dart';
import '../models/split_media_canvas_binding_model.dart';

/// Estrutura pura Dart (100% sendable entre Isolates, sem handles nativos de dart:ui)
/// contendo o documento já parseado fora da UI thread.
class _ParsedNotePayload {
  final String id;
  final String title;
  final NoteType noteType;
  final String? filePath;
  final bool isFavorite;
  final List<String> tags;
  final String? themeId;
  final CanvasBackgroundType backgroundType;
  final double? gridSpacing;
  final double panX;
  final double panY;
  final double zoomScale;
  final List<InkStroke> strokes;
  final List<CanvasCardModel> cards;
  final List<AiMessage> aiChatHistory;
  final List<_ParsedNotePayload> children;
  final String? aiSummary;
  final DateTime? summaryUpdatedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final Map<String, dynamic>? historyData;
  final Map<String, dynamic>? contextualBarStates;
  final Map<String, dynamic>? splitMediaData;

  const _ParsedNotePayload({
    required this.id,
    required this.title,
    required this.noteType,
    required this.filePath,
    required this.isFavorite,
    required this.tags,
    required this.themeId,
    required this.backgroundType,
    this.gridSpacing,
    required this.panX,
    required this.panY,
    required this.zoomScale,
    required this.strokes,
    required this.cards,
    required this.aiChatHistory,
    required this.children,
    required this.aiSummary,
    required this.summaryUpdatedAt,
    required this.createdAt,
    required this.updatedAt,
    required this.historyData,
    this.contextualBarStates,
    this.splitMediaData,
  });

  static _ParsedNotePayload fromMap(Map<String, dynamic> map, {String? filePath}) {
    final header = map['connotesHeader'] as Map<String, dynamic>? ?? const {};
    final docTypeStr = header['docType'] as String? ?? 'canvas';
    final noteType = NoteType.fromExtensionOrName(docTypeStr);

    final metadata = map['metadata'] as Map<String, dynamic>? ?? const {};
    final canvasData = map['canvasData'] as Map<String, dynamic>? ?? const {};

    final id = metadata['noteId'] as String? ??
        (map['id'] as String? ?? 'note_${DateTime.now().millisecondsSinceEpoch}');
    final title = metadata['title'] as String? ?? (map['title'] as String? ?? 'Sem Título');
    final tags = (metadata['tags'] as List<dynamic>?)?.map((t) => t.toString()).toList() ?? <String>[];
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

    final rawStrokes = (canvasData['strokes'] as List<dynamic>?) ?? (map['strokes'] as List<dynamic>?) ?? const [];
    final strokes = List<InkStroke>.generate(rawStrokes.length, (i) {
      final stroke = InkStroke.fromJson(rawStrokes[i] as Map<String, dynamic>);
      stroke.boundingBox ??= SelectionGeometry.computeStrokeBounds(stroke);
      return stroke;
    }, growable: true);

    final rawCards = (canvasData['cards'] as List<dynamic>?) ?? (map['cards'] as List<dynamic>?) ?? const [];
    final cards = List<CanvasCardModel>.generate(
      rawCards.length,
      (i) => CanvasCardModel.fromMap(rawCards[i] as Map<String, dynamic>),
      growable: true,
    );

    final rawAiChat = (map['aiChatHistory'] as List<dynamic>?) ??
        (metadata['aiChatHistory'] as List<dynamic>?) ??
        const [];
    final aiChatHistory = List<AiMessage>.generate(
      rawAiChat.length,
      (i) => AiMessage.fromJson(Map<String, dynamic>.from(rawAiChat[i] as Map)),
      growable: true,
    );

    final rawChildren = (map['childrenSubnotes'] as List<dynamic>?) ?? (map['children'] as List<dynamic>?) ?? const [];
    final children = List<_ParsedNotePayload>.generate(
      rawChildren.length,
      (i) => _ParsedNotePayload.fromMap(rawChildren[i] as Map<String, dynamic>),
      growable: true,
    );

    final historyData = (canvasData['historyData'] as Map<String, dynamic>?) ??
        (map['historyData'] as Map<String, dynamic>?);
    final rawBarStates = canvasData['contextualBarStates'];
    final contextualBarStates =
        rawBarStates is Map ? Map<String, dynamic>.from(rawBarStates) : null;

    DateTime parseDate(dynamic val) {
      if (val is String) {
        try {
          return DateTime.parse(val);
        } catch (_) {}
      }
      return DateTime.now();
    }

    return _ParsedNotePayload(
      id: id,
      title: title,
      noteType: noteType,
      filePath: filePath ?? (map['filePath'] as String?),
      isFavorite: isFavorite,
      tags: tags,
      themeId: themeId,
      backgroundType: parsedBg,
      gridSpacing: (canvasData['gridSpacing'] as num?)?.toDouble(),
      panX: panX,
      panY: panY,
      zoomScale: zoomScale,
      strokes: strokes,
      cards: cards,
      aiChatHistory: aiChatHistory,
      children: children,
      aiSummary: metadata['aiSummary'] as String?,
      summaryUpdatedAt: metadata['summaryUpdatedAt'] is String
          ? DateTime.tryParse(metadata['summaryUpdatedAt'] as String)
          : null,
      createdAt: parseDate(header['createdAt'] ?? map['createdAt']),
      updatedAt: parseDate(header['updatedAt'] ?? map['updatedAt']),
      historyData: historyData,
      contextualBarStates: contextualBarStates,
      splitMediaData: map['splitMediaData'] is Map
          ? Map<String, dynamic>.from(map['splitMediaData'] as Map)
          : null,
    );
  }

  NoteDocument toNoteDocument() {
    if (historyData != null) {
      AppUndoManager.instance.restoreHistory(id, historyData!);
    }
    return NoteDocument(
      id: id,
      title: title,
      noteType: noteType,
      filePath: filePath,
      isFavorite: isFavorite,
      tags: tags,
      themeId: themeId,
      backgroundType: backgroundType,
      gridSpacing: gridSpacing,
      panX: panX,
      panY: panY,
      zoomScale: zoomScale,
      strokes: strokes,
      cards: cards,
      aiChatHistory: aiChatHistory,
      contextualBarStates: contextualBarStates,
      splitMediaState: splitMediaData != null
          ? SplitMediaNoteState.fromJson(splitMediaData!)
          : (noteType == NoteType.splitMedia ? SplitMediaNoteState() : null),
      children: children.map((c) => c.toNoteDocument()).toList(),
      aiSummary: aiSummary,
      summaryUpdatedAt: summaryUpdatedAt,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

/// Motor Especializado no Formato Autônomo e Híbrido .cncanvas (conNotes Infinite Canvas)
class CncanvasFileService {
  CncanvasFileService._();

  static final Map<String, Future<void>> _activeWrites = {};

  /// Salva um NoteDocument no disco no formato híbrido .cncanvas com escrita atômica e visualizador Web Reader embutido
  static Future<void> saveToCnCanvasFile(NoteDocument doc, String targetPath) {
    final normalizedKey = targetPath.replaceAll('\\', '/').toLowerCase();
    final previous = _activeWrites[normalizedKey] ?? Future<void>.value();
    final current = previous.catchError((_) {}).then((_) => _performSaveToCnCanvasFile(doc, targetPath));
    _activeWrites[normalizedKey] = current;
    return current.whenComplete(() {
      if (identical(_activeWrites[normalizedKey], current)) {
        _activeWrites.remove(normalizedKey);
      }
    });
  }

  static Future<void> _performSaveToCnCanvasFile(NoteDocument doc, String targetPath) async {
    final file = File(targetPath);
    final parentDir = file.parent;
    if (!await parentDir.exists()) {
      await parentDir.create(recursive: true);
    }

    // doc contém referências a dart:ui (como cachedPath em InkStroke e pictureCache),
    // que são 'unsendable' em isolates do Dart (NativePath não pode cruzar SendPort).
    // Portanto, construímos o jsonMap e os SVGs no isolate da UI (onde dart:ui vive)
    // e passamos apenas estruturas primitivas (String, Map<String, dynamic>) para o worker isolate!
    final jsonMap = doc.toCnCanvasMap();
    final strokesSvg = _generateSvgPaths(doc.strokes);
    final cardsSvg = _generateCardsSvg(doc.cards);
    final docTitle = doc.title;
    final docIdHash = doc.id.hashCode.abs();
    final panX = doc.panX;
    final panY = doc.panY;
    final zoomScale = doc.zoomScale;

    await Isolate.run(() async {
      // Escapa '</' como '<\/' (válido na RFC 8259) para impedir que '</script>' no conteúdo quebre o bloco HTML
      final rawJsonStr = jsonEncode(jsonMap).replaceAll('</', r'<\/');
      final htmlContent = _generateStandaloneHtmlContentFromPrimitives(
        docTitle: docTitle,
        embeddedJson: rawJsonStr,
        strokesSvg: strokesSvg,
        cardsSvg: cardsSvg,
        panX: panX,
        panY: panY,
        zoomScale: zoomScale,
      );

      final tmpPath = '$targetPath.${DateTime.now().microsecondsSinceEpoch}.$docIdHash.tmp';
      final tmpFile = File(tmpPath);
      await tmpFile.writeAsString(htmlContent, flush: true);

      if (await tmpFile.exists() && await tmpFile.length() > 0) {
        try {
          await tmpFile.rename(targetPath);
        } on FileSystemException {
          await tmpFile.copy(targetPath);
          try {
            await tmpFile.delete();
          } catch (_) {}
        }
      }
    });

    doc.filePath = targetPath;
  }

  /// Extrai e decodifica o JSON embutido de um arquivo `.cncanvas` (função pura segura para Isolate).
  static Map<String, dynamic>? _parseCnCanvasContent(String content) {
    const startTag = '<script id="connotes-data" type="application/json">';
    const endTag = '</script>';
    final startIndex = content.indexOf(startTag);
    if (startIndex != -1) {
      final jsonStart = startIndex + startTag.length;
      final endIndex = content.indexOf(endTag, jsonStart);
      if (endIndex != -1) {
        try {
          // jsonDecode ignora whitespace nas extremidades — evita cópia extra de 10+ MB com .trim()
          final jsonString = content.substring(jsonStart, endIndex);
          return jsonDecode(jsonString) as Map<String, dynamic>;
        } catch (_) {
          const motorMarker = '<!-- MOTOR OFFLINE DE PAN & ZOOM';
          final motorIdx = content.indexOf(motorMarker, jsonStart);
          final searchLimit = motorIdx != -1 ? motorIdx : content.length;
          final fallbackEndIdx = content.lastIndexOf(endTag, searchLimit);
          if (fallbackEndIdx > jsonStart) {
            try {
              final recoveredJson = content.substring(jsonStart, fallbackEndIdx);
              return jsonDecode(recoveredJson) as Map<String, dynamic>;
            } catch (_) {}
          }
        }
      }
    }

    try {
      return jsonDecode(content) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Lê e decodifica um lote de arquivos `.cncanvas` em 1 único Worker Isolate (zero I/O ou JSON na main thread).
  static Future<Map<String, ({DateTime lastModified, Map<String, dynamic> jsonMap})>> loadBatchMapsFromFiles(
    List<String> filePaths,
  ) async {
    if (filePaths.isEmpty) return const {};
    return Isolate.run(() async {
      final results = <String, ({DateTime lastModified, Map<String, dynamic> jsonMap})>{};
      const int chunkSize = 8;
      for (int i = 0; i < filePaths.length; i += chunkSize) {
        final end = (i + chunkSize < filePaths.length) ? i + chunkSize : filePaths.length;
        final chunk = filePaths.sublist(i, end);
        await Future.wait(chunk.map((path) async {
          try {
            final file = File(path);
            final stat = await file.stat();
            if (stat.type != FileSystemEntityType.file) return;
            final content = await file.readAsString();
            final map = _parseCnCanvasContent(content);
            if (map != null) {
              results[path] = (lastModified: stat.modified, jsonMap: map);
            }
          } catch (_) {}
        }));
      }
      return results;
    });
  }

  /// Carrega um NoteDocument a partir de um arquivo .cncanvas do disco.
  /// Leitura de disco, extração HTML, `jsonDecode`, criação de `InkStroke`/`CanvasCardModel`/`AiMessage`
  /// e cálculo de `boundingBox` ocorrem 100% dentro de um Worker Isolate — zero alocações de 10+ MB
  /// ou pausas de GC na UI thread!
  static Future<NoteDocument?> loadFromCnCanvasFile(String filePath) async {
    final payload = await Isolate.run<_ParsedNotePayload?>(() {
      final file = File(filePath);
      if (!file.existsSync()) return null;
      final content = file.readAsStringSync();
      final jsonMap = _parseCnCanvasContent(content);
      if (jsonMap == null) return null;
      return _ParsedNotePayload.fromMap(jsonMap, filePath: filePath);
    });

    if (payload == null) return null;
    return payload.toNoteDocument();
  }

  /// Exporta uma cópia estrita .html se o usuário desejar enviar para terceiros
  static Future<void> exportToHtml(NoteDocument doc, String targetPath) async {
    await saveToCnCanvasFile(doc, targetPath);
  }

  /// Constrói a casca HTML5 autônoma a partir de tipos primitivos (seguro para isolates)
  static String _generateStandaloneHtmlContentFromPrimitives({
    required String docTitle,
    required String embeddedJson,
    required String strokesSvg,
    required String cardsSvg,
    required double panX,
    required double panY,
    required double zoomScale,
  }) {
    final titleEscaped = const HtmlEscape().convert(docTitle);

    return '''<!DOCTYPE html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8"/>
  <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data: blob:; connect-src 'none';"/>
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=5.0, user-scalable=yes"/>
  <meta name="connotes-doc-type" content="canvas"/>
  <meta name="connotes-schema-version" content="1"/>
  <meta name="generator" content="conNotes Desktop v1.0"/>
  <title>conNotes - $titleEscaped</title>
  <style>
    :root {
      --bg-deep: #07090e;
      --bg-surface: #0e121a;
      --accent-cyan: #00e1ff;
      --glass-bg: rgba(14, 18, 26, 0.85);
      --glass-border: rgba(0, 225, 255, 0.25);
    }
    * { box-sizing: border-box; margin: 0; padding: 0; user-select: none; }
    body {
      background: var(--bg-deep);
      color: #ffffff;
      font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif;
      overflow: hidden;
      width: 100vw;
      height: 100vh;
    }
    #canvas-container {
      width: 100vw;
      height: 100vh;
      cursor: grab;
      position: absolute;
      top: 0;
      left: 0;
      background: radial-gradient(circle at center, #0f1726 0%, #06080d 100%);
    }
    #canvas-container:active { cursor: grabbing; }
    #svg-stage {
      width: 100%;
      height: 100%;
      position: absolute;
      top: 0;
      left: 0;
      transform-origin: 0 0;
    }
    .hud-header {
      position: fixed;
      top: 20px;
      left: 50%;
      transform: translateX(-50%);
      background: var(--glass-bg);
      backdrop-filter: blur(20px);
      -webkit-backdrop-filter: blur(20px);
      border: 1px solid var(--glass-border);
      border-radius: 30px;
      padding: 8px 20px;
      display: flex;
      align-items: center;
      gap: 16px;
      box-shadow: 0 8px 32px rgba(0, 0, 0, 0.5), 0 0 15px rgba(0, 225, 255, 0.15);
      z-index: 100;
    }
    .hud-title {
      font-size: 13px;
      font-weight: 600;
      color: #fff;
      display: flex;
      align-items: center;
      gap: 8px;
    }
    .badge-mode {
      background: rgba(0, 225, 255, 0.15);
      color: var(--accent-cyan);
      font-size: 10px;
      font-weight: bold;
      padding: 2px 8px;
      border-radius: 12px;
      border: 1px solid rgba(0, 225, 255, 0.3);
      text-transform: uppercase;
      letter-spacing: 0.5px;
    }
    .hud-btn {
      background: rgba(255, 255, 255, 0.08);
      border: 1px solid rgba(255, 255, 255, 0.15);
      color: #fff;
      border-radius: 20px;
      padding: 5px 12px;
      font-size: 11px;
      font-weight: bold;
      cursor: pointer;
      transition: all 0.2s;
    }
    .hud-btn:hover {
      background: rgba(0, 225, 255, 0.25);
      border-color: var(--accent-cyan);
      box-shadow: 0 0 10px rgba(0, 225, 255, 0.3);
    }
    .hud-zoom {
      font-size: 11px;
      font-family: monospace;
      color: var(--accent-cyan);
      min-width: 45px;
      text-align: center;
    }
  </style>
</head>
<body>
  <div class="hud-header">
    <div class="hud-title">
      <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#00e1ff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
        <path d="M12 19l7-7 3 3-7 7-3-3z"></path>
        <path d="M18 13l-1.5-7.5L2 2l3.5 14.5L13 18l5-5z"></path>
      </svg>
      <span>$titleEscaped</span>
      <span class="badge-mode">Web Reader</span>
    </div>
    <button class="hud-btn" onclick="zoomIn()">Zoom +</button>
    <button class="hud-btn" onclick="zoomOut()">Zoom -</button>
    <button class="hud-btn" onclick="resetView()">100%</button>
    <span class="hud-zoom" id="zoom-text">100%</span>
  </div>

  <div id="canvas-container">
    <svg id="svg-stage" xmlns="http://www.w3.org/2000/svg">
      <g id="viewport-group" transform="matrix(1 0 0 1 0 0)">
        $strokesSvg
        $cardsSvg
      </g>
    </svg>
  </div>

  <!-- DADOS ESTRUTURADOS DO CONNOTES -->
  <script id="connotes-data" type="application/json">
$embeddedJson
  </script>

  <!-- MOTOR OFFLINE DE PAN & ZOOM INTERATIVO (< 5 KB) -->
  <script>
    let panX = $panX;
    let panY = $panY;
    let scale = $zoomScale;
    let isDragging = false;
    let startX = 0, startY = 0;

    const group = document.getElementById('viewport-group');
    const zoomText = document.getElementById('zoom-text');
    const container = document.getElementById('canvas-container');

    function updateTransform() {
      group.setAttribute('transform', `matrix(\${scale} 0 0 \${scale} \${panX} \${panY})`);
      zoomText.textContent = Math.round(scale * 100) + '%';
    }

    container.addEventListener('mousedown', (e) => {
      if (e.target.closest('.hud-header')) return;
      isDragging = true;
      startX = e.clientX - panX;
      startY = e.clientY - panY;
    });

    window.addEventListener('mousemove', (e) => {
      if (!isDragging) return;
      panX = e.clientX - startX;
      panY = e.clientY - startY;
      updateTransform();
    });

    window.addEventListener('mouseup', () => { isDragging = false; });

    container.addEventListener('wheel', (e) => {
      e.preventDefault();
      const zoomFactor = e.deltaY < 0 ? 1.12 : 0.89;
      const mouseX = e.clientX;
      const mouseY = e.clientY;

      const newScale = Math.min(Math.max(scale * zoomFactor, 0.1), 8.0);
      panX = mouseX - (mouseX - panX) * (newScale / scale);
      panY = mouseY - (mouseY - panY) * (newScale / scale);
      scale = newScale;
      updateTransform();
    }, { passive: false });

    // Suporte a Touch em Celular / Tablet
    let lastTouchX = 0, lastTouchY = 0, touchDist = 0;
    container.addEventListener('touchstart', (e) => {
      if (e.touches.length === 1) {
        isDragging = true;
        startX = e.touches[0].clientX - panX;
        startY = e.touches[0].clientY - panY;
      } else if (e.touches.length === 2) {
        touchDist = Math.hypot(e.touches[0].clientX - e.touches[1].clientX, e.touches[0].clientY - e.touches[1].clientY);
      }
    });

    window.addEventListener('touchmove', (e) => {
      if (e.touches.length === 1 && isDragging) {
        panX = e.touches[0].clientX - startX;
        panY = e.touches[0].clientY - startY;
        updateTransform();
      } else if (e.touches.length === 2) {
        const newDist = Math.hypot(e.touches[0].clientX - e.touches[1].clientX, e.touches[0].clientY - e.touches[1].clientY);
        const factor = newDist / touchDist;
        scale = Math.min(Math.max(scale * factor, 0.1), 8.0);
        touchDist = newDist;
        updateTransform();
      }
    });

    window.addEventListener('touchend', () => { isDragging = false; });

    function zoomIn() { scale = Math.min(scale * 1.25, 8.0); updateTransform(); }
    function zoomOut() { scale = Math.max(scale * 0.8, 0.1); updateTransform(); }
    function resetView() { panX = 0; panY = 0; scale = 1.0; updateTransform(); }

    updateTransform();
  </script>
</body>
</html>''';
  }

  static String _generateSvgPaths(List<InkStroke> strokes) {
    final buffer = StringBuffer();

    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      var cached = stroke.cachedSvgElement;
      if (cached == null) {
        final colorHex = '#${stroke.color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
        final opacity = stroke.color.a;
        final width = stroke.strokeWidth;

        if (stroke.points.length == 1) {
          final p = stroke.points[0].point;
          cached = '<circle cx="${p.dx}" cy="${p.dy}" r="${width / 2}" fill="$colorHex" opacity="$opacity"/>';
        } else {
          final d = StringBuffer('M ${stroke.points[0].point.dx} ${stroke.points[0].point.dy}');
          for (int i = 1; i < stroke.points.length; i++) {
            final p = stroke.points[i].point;
            d.write(' L ${p.dx} ${p.dy}');
          }
          cached = '<path d="$d" stroke="$colorHex" stroke-width="$width" stroke-opacity="$opacity" fill="none" stroke-linecap="round" stroke-linejoin="round"/>';
        }
        stroke.cachedSvgElement = cached;
      }
      buffer.writeln(cached);
    }

    return buffer.toString();
  }

  static String _generateCardsSvg(List<CanvasCardModel> cards) {
    final buffer = StringBuffer();
    for (final card in cards) {
      if (card.cardType == CardType.media && card.mediaData != null && card.mediaData!.isNotEmpty) {
        final captionHtml = (card.caption != null && card.caption!.isNotEmpty)
            ? '<div style="position: absolute; bottom: 0; left: 0; right: 0; padding: 6px 10px; background: rgba(14, 16, 24, 0.85); backdrop-filter: blur(8px); -webkit-backdrop-filter: blur(8px); border-top: 1px solid rgba(0, 225, 255, 0.25); font-size: 11px; color: #f1f5f9;">${const HtmlEscape().convert(card.caption!)}</div>'
            : '';
        final objectFit = card.mediaFit == BoxFit.cover ? 'cover' : 'contain';
        // Evita duplicar blobs base64 > 64 KB no preview SVG (dados completos já estão em #connotes-data)
        final mediaBodyHtml = card.mediaData!.length > 65536
            ? '<div style="font-size: 12px; color: #94a3b8; text-align: center; padding: 12px;">Mídia incorporada</div>'
            : '<img src="${card.mediaData}" style="width: 100%; height: 100%; object-fit: $objectFit; display: block;" alt="Media STEM" />';

        buffer.writeln('''
      <foreignObject x="${card.x}" y="${card.y}" width="${card.width}" height="${card.height}">
        <div xmlns="http://www.w3.org/1999/xhtml" style="
          width: 100%;
          height: 100%;
          position: relative;
          background: rgba(14, 20, 32, 0.92);
          backdrop-filter: blur(16px);
          -webkit-backdrop-filter: blur(16px);
          border: 1px solid rgba(0, 225, 255, 0.35);
          border-radius: 14px;
          overflow: hidden;
          box-shadow: 0 10px 30px rgba(0,0,0,0.5);
          display: flex;
          align-items: center;
          justify-content: center;
        ">
          $mediaBodyHtml
          $captionHtml
        </div>
      </foreignObject>
        ''');
        continue;
      }

      final textEscaped = const HtmlEscape().convert(card.content);
      final titleEscaped = const HtmlEscape().convert(card.title.toUpperCase());
      buffer.writeln('''
      <foreignObject x="${card.x}" y="${card.y}" width="${card.width}" height="${card.height}">
        <div xmlns="http://www.w3.org/1999/xhtml" style="
          width: 100%;
          min-height: 100%;
          background: rgba(14, 20, 32, 0.88);
          backdrop-filter: blur(16px);
          -webkit-backdrop-filter: blur(16px);
          border: 1px solid rgba(0, 225, 255, 0.4);
          border-radius: 14px;
          padding: 14px;
          color: #f1f5f9;
          font-family: '${card.fontFamily}', -apple-system, sans-serif;
          font-size: ${card.fontSize}px;
          box-shadow: 0 10px 30px rgba(0,0,0,0.5);
          overflow: auto;
          white-space: pre-wrap;
          word-break: break-word;
        ">
          <div style="font-size: 11px; font-weight: bold; color: #00e1ff; margin-bottom: 8px; border-bottom: 1px solid rgba(255,255,255,0.1); padding-bottom: 4px;">
            $titleEscaped
          </div>
          <div>$textEscaped</div>
        </div>
      </foreignObject>
      ''');
    }
    return buffer.toString();
  }
}

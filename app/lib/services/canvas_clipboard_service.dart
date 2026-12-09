import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:pasteboard/pasteboard.dart';
import '../models/canvas_card_model.dart';
import '../widgets/ink_models.dart';
import '../widgets/note_models.dart';
import '../widgets/selection_models.dart';
import '../widgets/undo_commands.dart';
import 'media_compression_service.dart';
import '../dev_hub/dev_hub_server.dart';
import 'workspace_storage_service.dart';

/// Resultado de uma ação de colagem no Canvas.
class CanvasPasteResult {
  final List<CanvasCardModel> pastedCards;
  final List<InkStroke> pastedStrokes;
  final SelectionState newSelectionState;
  final String? singleSelectedCardId;

  const CanvasPasteResult({
    required this.pastedCards,
    required this.pastedStrokes,
    required this.newSelectionState,
    this.singleSelectedCardId,
  });
}

/// Serviço isolado responsável por todas as operações de cópia e colagem no Canvas
/// (mídia pura para Windows/OS, traços e cards estruturados).
class CanvasClipboardService {
  CanvasClipboardService._();
  static final CanvasClipboardService instance = CanvasClipboardService._();

  List<CanvasCardModel> _clipboardCards = [];
  List<InkStroke> _clipboardStrokes = [];
  int _counter = 0;

  bool get hasInternalClipboard => _clipboardCards.isNotEmpty || _clipboardStrokes.isNotEmpty;

  /// Copia bytes de imagem (PNG/JPG) diretamente para a área de transferência do sistema operacional.
  Future<bool> copyImageBytes(Uint8List bytes) async {
    if (bytes.isEmpty) return false;
    try {
      await Pasteboard.writeImage(bytes);
      try {
        final tempDir = Directory.systemTemp;
        final tempPng = File('${tempDir.path}\\connotes_clipboard_${DateTime.now().millisecondsSinceEpoch}.png');
        await tempPng.writeAsBytes(bytes);
        await Pasteboard.writeFiles([tempPng.path]);
      } catch (fileErr) {
        debugPrint('[CanvasClipboardService] Aviso ao registrar arquivo png no clipboard: $fileErr');
      }
      clearInternal();
      DevHubServer.instance.logAction('Copiar Imagem Bytes para Clipboard do Sistema (${bytes.lengthInBytes ~/ 1024} KB)');
      return true;
    } catch (e) {
      debugPrint('[CanvasClipboardService] Erro ao gravar bytes de imagem no clipboard: $e');
      return false;
    }
  }

  /// Converte código SVG (string) em PNG rasterizado com alta resolução e copia para o clipboard.
  Future<bool> copySvgAsPng(String svgContent) async {
    try {
      var cleanSvg = svgContent.trim();
      if (cleanSvg.startsWith('```svg')) {
        cleanSvg = cleanSvg.substring(6).trim();
      } else if (cleanSvg.startsWith('```')) {
        cleanSvg = cleanSvg.substring(3).trim();
      }
      if (cleanSvg.endsWith('```')) {
        cleanSvg = cleanSvg.substring(0, cleanSvg.length - 3).trim();
      }

      double width = 800;
      double height = 600;

      final viewBoxMatch = RegExp(r'''viewBox=["']\s*([\d.-]+)\s+([\d.-]+)\s+([\d.-]+)\s+([\d.-]+)\s*["']''', caseSensitive: false).firstMatch(cleanSvg);
      if (viewBoxMatch != null) {
        final w = double.tryParse(viewBoxMatch.group(3) ?? '');
        final h = double.tryParse(viewBoxMatch.group(4) ?? '');
        if (w != null && h != null && w > 0 && h > 0) {
          width = w;
          height = h;
        }
      } else {
        final widthMatch = RegExp(r'''<svg[^>]*\bwidth=["']\s*([\d.-]+)(?:px)?\s*["']''', caseSensitive: false).firstMatch(cleanSvg);
        final heightMatch = RegExp(r'''<svg[^>]*\bheight=["']\s*([\d.-]+)(?:px)?\s*["']''', caseSensitive: false).firstMatch(cleanSvg);
        if (widthMatch != null && heightMatch != null) {
          final w = double.tryParse(widthMatch.group(1) ?? '');
          final h = double.tryParse(heightMatch.group(1) ?? '');
          if (w != null && h != null && w > 0 && h > 0) {
            width = w;
            height = h;
          }
        }
      }

      // Escala para alta definição (2x ou min 1200px)
      final scale = math.max(1.0, math.min(3.0, 1600.0 / math.max(width, height)));
      final targetWidth = (width * scale).round();
      final targetHeight = (height * scale).round();

      final pictureInfo = await vg.loadPicture(SvgStringLoader(cleanSvg), null);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.scale(targetWidth / width, targetHeight / height);
      canvas.drawPicture(pictureInfo.picture);
      final renderedPic = recorder.endRecording();

      final image = await renderedPic.toImage(targetWidth, targetHeight);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      pictureInfo.picture.dispose();
      renderedPic.dispose();
      image.dispose();

      if (byteData != null) {
        final pngBytes = byteData.buffer.asUint8List();
        return await copyImageBytes(pngBytes);
      }
    } catch (e) {
      debugPrint('[CanvasClipboardService] Falha ao rasterizar SVG para PNG: $e');
    }
    return false;
  }

  /// Limpa o clipboard interno para que dados de texto/mídia externos tenham prioridade.
  void clearInternal() {
    _clipboardCards.clear();
    _clipboardStrokes.clear();
  }

  /// Executa o fluxo de cópia (Ctrl+C).
  /// Se um card de mídia estiver selecionado, extrai a imagem pura e grava no clipboard do OS.
  /// Caso contrário, armazena traços e cards no clipboard interno com bounding boxes preservados.
  Future<void> copy({
    required NoteDocument note,
    required SelectionState selectionState,
    required String? selectedCardId,
  }) async {
    _clipboardCards.clear();
    _clipboardStrokes.clear();

    final selectedCards = <CanvasCardModel>[];
    if (selectionState.selectedCardIds.isNotEmpty) {
      for (final cardId in selectionState.selectedCardIds) {
        final c = note.cards.cast<CanvasCardModel?>().firstWhere((card) => card?.id == cardId, orElse: () => null);
        if (c != null) selectedCards.add(c);
      }
    } else if (selectedCardId != null) {
      final c = note.cards.cast<CanvasCardModel?>().firstWhere((card) => card?.id == selectedCardId, orElse: () => null);
      if (c != null) selectedCards.add(c);
    }

    final selectedStrokes = <InkStroke>[];
    if (selectionState.selectedStrokeIds.isNotEmpty) {
      for (final strokeId in selectionState.selectedStrokeIds) {
        final s = note.getStroke(strokeId);
        if (s != null) selectedStrokes.add(s);
      }
    }

    // Se houver card de mídia selecionado, copia a imagem pura para a área de transferência do sistema
    CanvasCardModel? mediaCardToCopy;
    if (selectedCards.length == 1 && selectedCards.first.cardType == CardType.media) {
      mediaCardToCopy = selectedCards.first;
    } else if (selectedCardId != null) {
      final c = note.cards.cast<CanvasCardModel?>().firstWhere((card) => card?.id == selectedCardId, orElse: () => null);
      if (c != null && c.cardType == CardType.media) {
        mediaCardToCopy = c;
      }
    }

    if (mediaCardToCopy != null && mediaCardToCopy.mediaData != null && mediaCardToCopy.mediaData!.isNotEmpty) {
      try {
        final mediaData = mediaCardToCopy.mediaData!;
        final trimmed = mediaData.trim();
        if (trimmed.startsWith('<svg') || trimmed.contains('<svg') || trimmed.startsWith('```svg')) {
          final success = await copySvgAsPng(trimmed);
          if (success) {
            _clipboardCards.clear();
            _clipboardStrokes.clear();
            return;
          }
        }

        Uint8List? bytes;
        if (mediaData.startsWith('data:') && mediaData.contains(',')) {
          bytes = base64Decode(mediaData.split(',').last);
        } else {
          final file = File(mediaData);
          if (file.existsSync()) {
            bytes = await file.readAsBytes();
          } else {
            bytes = base64Decode(mediaData);
          }
        }

        if (bytes.isNotEmpty) {
          final success = await copyImageBytes(bytes);
          if (success) {
            _clipboardCards.clear();
            _clipboardStrokes.clear();
            return;
          }
        }
      } catch (e) {
        debugPrint('[CanvasClipboardService] Erro ao gravar imagem no clipboard: $e');
      }
    }

    _clipboardCards = List<CanvasCardModel>.from(selectedCards.where((c) => c.cardType != CardType.media));
    _clipboardStrokes = List<InkStroke>.from(selectedStrokes);

    DevHubServer.instance.logAction('Copiar (${_clipboardCards.length} cards, ${_clipboardStrokes.length} traços)');
  }

  /// Executa o fluxo de colagem (Ctrl+V).
  /// Prioriza traços/cards copiados internamente. Se vazio, consome imagem externa do clipboard do sistema.
  Future<CanvasPasteResult?> paste({
    required NoteDocument note,
    required Offset canvasMousePos,
    required double zoomScale,
    Size? viewportSize,
    required SelectionType selectionType,
    required AppUndoManager undoManager,
    required void Function(NoteDocument note, List<InkStroke> strokes) ingestStrokesAdaptively,
  }) async {
    // 1. Se houver conteúdo interno copiado no conNotes (prioridade absoluta)
    if (_clipboardCards.isNotEmpty || _clipboardStrokes.isNotEmpty) {
      double minX = double.infinity, minY = double.infinity;
      double maxX = -double.infinity, maxY = -double.infinity;

      for (final c in _clipboardCards) {
        if (c.x < minX) minX = c.x;
        if (c.y < minY) minY = c.y;
        if (c.x + c.width > maxX) maxX = c.x + c.width;
        if (c.y + c.height > maxY) maxY = c.y + c.height;
      }
      for (final s in _clipboardStrokes) {
        final b = s.boundingBox ?? SelectionGeometry.computeStrokeBounds(s);
        if (b.left < minX) minX = b.left;
        if (b.top < minY) minY = b.top;
        if (b.right > maxX) maxX = b.right;
        if (b.bottom > maxY) maxY = b.bottom;
      }

      final Rect originalBounds = (minX.isFinite && minY.isFinite)
          ? Rect.fromLTRB(minX, minY, maxX, maxY)
          : const Rect.fromLTWH(0, 0, 300, 200);

      final bool isSingleMediaCard = _clipboardCards.length == 1 &&
          _clipboardStrokes.isEmpty &&
          _clipboardCards.first.cardType == CardType.media;
      final Offset anchorPoint = isSingleMediaCard
          ? originalBounds.topLeft + const Offset(16.5, CanvasCardModel.mediaHeaderHeight / 2)
          : originalBounds.center;
      final offsetToMouse = canvasMousePos - anchorPoint;

      final nowMicro = DateTime.now().microsecondsSinceEpoch;
      final allNewCards = <CanvasCardModel>[];
      final allNewCardIds = <String>{};
      final allNewStrokes = <InkStroke>[];
      final allNewSelectedIds = <String>{};

      for (var i = 0; i < _clipboardCards.length; i++) {
        final c = _clipboardCards[i];
        final newId = 'card_${nowMicro}_${_counter++}_$i';
        final clone = c.copyWith(
          id: newId,
          x: c.x + offsetToMouse.dx,
          y: c.y + offsetToMouse.dy,
        );
        allNewCards.add(clone);
        allNewCardIds.add(newId);
      }

      for (var i = 0; i < _clipboardStrokes.length; i++) {
        final s = _clipboardStrokes[i];
        final newId = '${nowMicro}_${_counter++}_${s.id}';
        final clone = InkStroke(
          id: newId,
          points: s.points,
          transform: s.transform + offsetToMouse,
          color: s.color,
          strokeWidth: s.strokeWidth,
          toolType: s.toolType,
          enablePressure: s.enablePressure,
          boundingBox: s.boundingBox?.shift(offsetToMouse),
          cachedPath: s.cachedPath,
          cachedRawPoints: s.cachedRawPoints,
        );
        allNewStrokes.add(clone);
        allNewSelectedIds.add(newId);
      }

      final commands = <UndoCommand>[];
      for (final card in allNewCards) {
        commands.add(AddCardCommand(card));
      }
      if (allNewStrokes.isNotEmpty) {
        ingestStrokesAdaptively(note, allNewStrokes);
        commands.add(DuplicateStrokesCommand(allNewStrokes));
      }

      if (commands.length == 1) {
        undoManager.pushCommand(commands.first, execute: true, note: note);
      } else if (commands.length > 1) {
        undoManager.pushCommand(BatchCommand(commands), execute: true, note: note);
      }

      WorkspaceStorageService.instance.scheduleAutoSave(note);
      DevHubServer.instance.logAction('Colar (${allNewCards.length} cards, ${allNewStrokes.length} traços)');

      return CanvasPasteResult(
        pastedCards: allNewCards,
        pastedStrokes: allNewStrokes,
        singleSelectedCardId: allNewCardIds.length == 1 ? allNewCardIds.first : null,
        newSelectionState: SelectionState(
          type: selectionType,
          selectedStrokeIds: allNewSelectedIds,
          selectedCardIds: allNewCardIds,
          bounds: originalBounds.shift(offsetToMouse),
          dragOffset: Offset.zero,
        ),
      );
    }

    // 2. Se a clipboard interna estiver vazia, verifica arquivos ou caminhos no clipboard nativo do OS
    try {
      final files = await Pasteboard.files();
      if (files.isNotEmpty) {
        for (final filePath in files) {
          if (filePath.toLowerCase().endsWith('.pdf') && File(filePath).existsSync()) {
            final nowMicro = DateTime.now().microsecondsSinceEpoch;
            final newId = 'card_pdf_${nowMicro}_${_counter++}';
            final fileName = filePath.split(Platform.pathSeparator).last.replaceAll('.pdf', '');

            final newCard = CanvasCardModel(
              id: newId,
              cardType: CardType.pdf,
              title: fileName.isNotEmpty ? fileName : 'Documento PDF',
              pdfPath: filePath,
              pdfDisplayMode: PdfDisplayMode.continuous,
              x: canvasMousePos.dx - 340.0,
              y: canvasMousePos.dy - 480.0,
              width: 680.0,
              height: 960.0,
            );

            undoManager.pushCommand(
              AddCardCommand(newCard),
              execute: true,
              note: note,
            );

            WorkspaceStorageService.instance.scheduleAutoSave(note);
            DevHubServer.instance.logAction('Colar PDF do Clipboard do OS ($fileName)');

            return CanvasPasteResult(
              pastedCards: [newCard],
              pastedStrokes: [],
              singleSelectedCardId: newCard.id,
              newSelectionState: SelectionState.empty(),
            );
          }
        }
      }

      final clipboardText = await Pasteboard.text;
      if (clipboardText != null && clipboardText.trim().toLowerCase().endsWith('.pdf')) {
        final cleanPath = clipboardText.trim().replaceAll('"', '').replaceAll("'", '');
        if (File(cleanPath).existsSync()) {
          final nowMicro = DateTime.now().microsecondsSinceEpoch;
          final newId = 'card_pdf_${nowMicro}_${_counter++}';
          final fileName = cleanPath.split(Platform.pathSeparator).last.replaceAll('.pdf', '');

          final newCard = CanvasCardModel(
            id: newId,
            cardType: CardType.pdf,
            title: fileName.isNotEmpty ? fileName : 'Documento PDF',
            pdfPath: cleanPath,
            pdfDisplayMode: PdfDisplayMode.continuous,
            x: canvasMousePos.dx - 340.0,
            y: canvasMousePos.dy - 480.0,
            width: 680.0,
            height: 960.0,
          );

          undoManager.pushCommand(
            AddCardCommand(newCard),
            execute: true,
            note: note,
          );

          WorkspaceStorageService.instance.scheduleAutoSave(note);
          DevHubServer.instance.logAction('Colar Caminho de PDF do Clipboard ($fileName)');

          return CanvasPasteResult(
            pastedCards: [newCard],
            pastedStrokes: [],
            singleSelectedCardId: newCard.id,
            newSelectionState: SelectionState.empty(),
          );
        }
      }

      // 3. Se não for PDF, verifica se há imagem no clipboard nativo do OS
      final clipboardImage = await Pasteboard.image;
      if (clipboardImage != null && clipboardImage.isNotEmpty) {
        final compressed = await MediaCompressionService.compressImageBytes(clipboardImage);
        if (compressed != null) {
          final nowMicro = DateTime.now().microsecondsSinceEpoch;
          final newId = 'card_media_${nowMicro}_${_counter++}';

          final cardSize = CanvasCardModel.computeViewportMediaSize(
            aspectRatio: compressed.aspectRatio,
            zoomScale: zoomScale,
            viewportSize: viewportSize,
          );

          final newCard = CanvasCardModel(
            id: newId,
            cardType: CardType.media,
            title: 'Mídia',
            mediaData: compressed.dataUri,
            originalAspectRatio: compressed.aspectRatio,
            lockAspectRatio: true,
            x: canvasMousePos.dx - 16.5,
            y: canvasMousePos.dy - (CanvasCardModel.mediaHeaderHeight / 2),
            width: cardSize.width,
            height: cardSize.height,
          );

          undoManager.pushCommand(
            AddCardCommand(newCard),
            execute: true,
            note: note,
          );

          WorkspaceStorageService.instance.scheduleAutoSave(note);
          DevHubServer.instance.logAction('Colar Mídia do Clipboard do OS (${compressed.byteSize ~/ 1024} KB)');

          return CanvasPasteResult(
            pastedCards: [newCard],
            pastedStrokes: [],
            singleSelectedCardId: newCard.id,
            newSelectionState: SelectionState.empty(),
          );
        }
      }

      // 4. Se não for imagem nem arquivo, consome texto puro do clipboard do sistema (ex: texto copiado do PDF)
      final clipboardTextData = await Clipboard.getData(Clipboard.kTextPlain);
      final rawText = clipboardTextData?.text?.trim();
      if (rawText != null && rawText.isNotEmpty) {
        final nowMicro = DateTime.now().microsecondsSinceEpoch;
        final newId = 'card_text_${nowMicro}_${_counter++}';

        final lines = rawText.split('\n');
        final lineCount = lines.length;
        final maxLineLen = lines.fold<int>(0, (prev, line) => math.max(prev, line.length));

        final targetWidth = (maxLineLen * 9.5 + 56.0).clamp(320.0, 720.0);
        final targetHeight = (lineCount * 24.0 + 90.0).clamp(180.0, 600.0);

        final newCard = CanvasCardModel(
          id: newId,
          cardType: CardType.textLatex,
          title: 'Texto',
          content: rawText,
          x: canvasMousePos.dx - (targetWidth / 2),
          y: canvasMousePos.dy - (targetHeight / 2),
          width: targetWidth,
          height: targetHeight,
        );

        undoManager.pushCommand(
          AddCardCommand(newCard),
          execute: true,
          note: note,
        );

        WorkspaceStorageService.instance.scheduleAutoSave(note);
        DevHubServer.instance.logAction('Colar Texto do Clipboard (${rawText.length} chars)');

        return CanvasPasteResult(
          pastedCards: [newCard],
          pastedStrokes: [],
          singleSelectedCardId: newCard.id,
          newSelectionState: SelectionState.empty(),
        );
      }
    } catch (e) {
      debugPrint('[CanvasClipboardService] Erro ao obter dados da área de transferência: $e');
    }

    return null;
  }
}

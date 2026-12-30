import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../widgets/note_models.dart';
import '../widgets/canvas_dot_grid_painter.dart';
import 'cncanvas_file_service.dart';
import 'settings_service.dart';
import 'sync/family_sync_controller.dart';
/// Gerenciador Central de Armazenamento Local-First, Workspace e Autosave do conNotes
class WorkspaceStorageService extends ChangeNotifier {
  static final WorkspaceStorageService instance = WorkspaceStorageService._internal();

  WorkspaceStorageService._internal();

  final ChangeNotifier notesListNotifier = ChangeNotifier();

  void notifyNotesListChanged() {
    notesListNotifier.notifyListeners();
  }

  String _workspacePath = '';
  String get workspacePath => _workspacePath;

  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  List<NotebookFolder> _notebooks = [];
  List<NotebookFolder> get notebooks => _notebooks;

  List<NoteDocument> _rootNotes = [];
  List<NoteDocument> get rootNotes => _rootNotes;

  List<NoteDocument> _trashNotes = [];
  bool _trashLoaded = false;
  bool _isLoadingTrash = false;
  List<NoteDocument> get trashNotes {
    if (!_trashLoaded && !_isLoadingTrash && _workspacePath.isNotEmpty) {
      unawaited(_loadTrashNotes());
    }
    return _trashNotes;
  }

  /// Retorna todas as notas ativas do workspace (da raiz e de todos os cadernos)
  List<NoteDocument> get allNotes {
    final seenIds = <String>{};
    final list = <NoteDocument>[];
    void addUnique(Iterable<NoteDocument> notes) {
      for (final n in notes) {
        if (seenIds.add(n.id)) {
          list.add(n);
        }
      }
    }

    addUnique(_rootNotes);
    for (final nb in _notebooks) {
      addUnique(_flattenFolderNotes(nb));
    }
    return list;
  }

  List<NoteDocument> _flattenFolderNotes(NotebookFolder folder) {
    final list = <NoteDocument>[...folder.notes];
    for (final sub in folder.subFolders) {
      list.addAll(_flattenFolderNotes(sub));
    }
    return list;
  }

  StreamSubscription<FileSystemEvent>? _watcherSubscription;
  Timer? _autosaveDebounceTimer;
  Timer? _watcherDebounceTimer;
  final Set<String> _pendingSaveDocIds = {};
  final Map<String, NoteDocument> _pendingDocs = {};
  final Map<String, DateTime> _recentInternalWrites = {};
  final Map<String, ({DateTime lastModified, NoteDocument doc})> _mtimeCache = {};
  final Map<String, Map<String, dynamic>> _indexEntries = {};
  final Map<String, Future<NoteDocument>> _inflightHydrations = {};
  bool _indexLoaded = false;
  Timer? _indexSaveTimer;

  File _getIndexFile() => File('$_workspacePath/.workspace_index.json');

  Future<void> _loadWorkspaceIndex() async {
    if (_indexLoaded || _workspacePath.isEmpty) return;
    _indexLoaded = true;
    try {
      final file = _getIndexFile();
      if (!await file.exists()) return;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return;
      final decoded = jsonDecode(content);
      if (decoded is Map<String, dynamic> && decoded['entries'] is Map) {
        final entries = decoded['entries'] as Map;
        for (final e in entries.entries) {
          if (e.value is Map) {
            _indexEntries[e.key.toString()] = Map<String, dynamic>.from(e.value as Map);
          }
        }
      }
    } catch (e) {
      debugPrint('[WorkspaceStorageService] Falha ao ler .workspace_index.json: $e');
    }
  }

  void _scheduleIndexSave() {
    if (_workspacePath.isEmpty) return;
    _indexSaveTimer?.cancel();
    _indexSaveTimer = Timer(const Duration(milliseconds: 600), () async {
      try {
        final file = _getIndexFile();
        final payload = jsonEncode({
          'version': 1,
          'entries': _indexEntries,
        });
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(payload, flush: true);
        try {
          await tmp.rename(file.path);
        } on FileSystemException {
          await tmp.copy(file.path);
          try {
            await tmp.delete();
          } catch (_) {}
        }
      } catch (_) {}
    });
  }

  void _upsertIndexEntry(String filePath, NoteDocument doc, {int? mtimeMs, int? size}) {
    final normalized = filePath.replaceAll('\\', '/').toLowerCase();
    int effMtime = mtimeMs ?? 0;
    int effSize = size ?? 0;
    if (effMtime == 0 || effSize == 0) {
      try {
        final stat = File(filePath).statSync();
        effMtime = stat.modified.millisecondsSinceEpoch;
        effSize = stat.size;
      } catch (_) {}
    }
    _indexEntries[normalized] = {
      'id': doc.id,
      'title': doc.title,
      'tags': List<String>.from(doc.tags),
      'aiSummary': doc.aiSummary,
      'isFavorite': doc.isFavorite,
      'createdAt': doc.createdAt.toIso8601String(),
      'updatedAt': doc.updatedAt.toIso8601String(),
      'strokesCount': doc.displayStrokeCount,
      'cardsCount': doc.displayCardCount,
      'mtimeMs': effMtime,
      'size': effSize,
    };
    _scheduleIndexSave();
  }

  NoteDocument _createStubFromIndex(String filePath, Map<String, dynamic> meta) {
    return NoteDocument(
      id: (meta['id'] as String?) ?? 'note_${filePath.hashCode}',
      title: (meta['title'] as String?) ?? 'Sem título',
      noteType: NoteType.fromExtensionOrName((meta['noteType'] as String?) ?? filePath),
      filePath: filePath,
      isFavorite: meta['isFavorite'] as bool? ?? false,
      tags: (meta['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? <String>[],
      aiSummary: meta['aiSummary'] as String?,
      createdAt: meta['createdAt'] != null
          ? (DateTime.tryParse(meta['createdAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
      updatedAt: meta['updatedAt'] != null
          ? (DateTime.tryParse(meta['updatedAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
      isContentLoaded: false,
      indexedStrokeCount: (meta['strokesCount'] as num?)?.toInt() ?? 0,
      indexedCardCount: (meta['cardsCount'] as num?)?.toInt() ?? 0,
    );
  }

  /// Hidrata sob demanda (Lazy Hydration) uma nota carregada apenas do índice leve.
  /// Se já estiver hidratada (`isContentLoaded == true`), retorna imediatamente em 0ms.
  Future<NoteDocument> ensureNoteLoaded(NoteDocument doc) {
    if (doc.isContentLoaded) return Future.value(doc);
    final inflight = _inflightHydrations[doc.id];
    if (inflight != null) return inflight;

    final future = () async {
      final path = doc.filePath;
      if (path == null || path.isEmpty) {
        doc.isContentLoaded = true;
        return doc;
      }
      final file = File(path);
      if (!await file.exists()) {
        doc.isContentLoaded = true;
        return doc;
      }
      final stat = await file.stat();
      final fullDoc = await CncanvasFileService.loadFromCnCanvasFile(path);
      if (fullDoc != null) {
        doc.hydrateFrom(fullDoc);
        final normalized = path.replaceAll('\\', '/').toLowerCase();
        _mtimeCache[normalized] = (lastModified: stat.modified, doc: doc);
        _upsertIndexEntry(
          path,
          doc,
          mtimeMs: stat.modified.millisecondsSinceEpoch,
          size: stat.size,
        );
      } else {
        doc.isContentLoaded = true;
      }
      return doc;
    }();

    _inflightHydrations[doc.id] = future;
    future.whenComplete(() {
      if (identical(_inflightHydrations[doc.id], future)) {
        _inflightHydrations.remove(doc.id);
      }
    });
    return future;
  }

  void _recordInternalWrite(String path, [NoteDocument? doc]) {
    final normalized = path.replaceAll('\\', '/').toLowerCase();
    _recentInternalWrites[normalized] = DateTime.now();
    if (doc != null) {
      try {
        final stat = File(path).statSync();
        _mtimeCache[normalized] = (lastModified: stat.modified, doc: doc);
      } catch (_) {}
    }
  }

  Future<NoteDocument?> _loadCachedDoc(File file) async {
    try {
      final stat = await file.stat();
      final normalizedPath = file.path.replaceAll('\\', '/').toLowerCase();
      final cached = _mtimeCache[normalizedPath];
      if (cached != null && cached.lastModified.isAtSameMomentAs(stat.modified)) {
        return cached.doc;
      }
      final doc = await CncanvasFileService.loadFromCnCanvasFile(file.path);
      if (doc != null) {
        _mtimeCache[normalizedPath] = (lastModified: stat.modified, doc: doc);
      } else {
        _mtimeCache.remove(normalizedPath);
      }
      return doc;
    } catch (_) {
      return null;
    }
  }

  /// Retorna o caminho padrão de Documentos do usuário de forma assíncrona (compatível com Android e Desktop)
  static Future<String> getDefaultWorkspacePath() async {
    if (Platform.isWindows) {
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile != null && userProfile.isNotEmpty) {
        return '$userProfile\\Documents\\conNotes';
      }
    }
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final dir = await getApplicationDocumentsDirectory();
        return '${dir.path}/conNotes';
      } catch (_) {}
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return '$home/Documents/conNotes';
    }
    try {
      final dir = await getApplicationDocumentsDirectory();
      return '${dir.path}/conNotes';
    } catch (_) {
      return Directory.systemTemp.path;
    }
  }

  /// Retorna o caminho padrão de forma síncrona
  static String getDefaultWorkspacePathSync() {
    if (Platform.isWindows) {
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile != null && userProfile.isNotEmpty) {
        return '$userProfile\\Documents\\conNotes';
      }
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return '$home/Documents/conNotes';
    }
    return Directory.systemTemp.path;
  }

  /// Inicializa o Workspace no diretório configurado ou no padrão (sem travar a UI).
  Future<void> initialize({String? customPath}) async {
    _workspacePath = customPath ?? await getDefaultWorkspacePath();
    await _ensureDirectoryStructure();
    await scanWorkspace(includeTrash: false);
    _startFileSystemWatcher();
    _isInitialized = true;
    notifyListeners();
    notesListNotifier.notifyListeners();
    // Sincronização Mesh em segundo plano após a Home/Canvas já estarem disponíveis
    unawaited(FamilySyncController.instance.init(_workspacePath));
  }

  /// Garante a existência das pastas essenciais: Cadernos/ e .trash/
  Future<void> _ensureDirectoryStructure() async {
    final root = Directory(_workspacePath);
    if (!root.existsSync()) {
      await root.create(recursive: true);
    }

    final cadernosDir = Directory('$_workspacePath/Cadernos');
    if (!cadernosDir.existsSync()) {
      await cadernosDir.create(recursive: true);
    }

    final trashDir = Directory('$_workspacePath/.trash');
    if (!trashDir.existsSync()) {
      await trashDir.create(recursive: true);
    }
  }

  /// Inicia o monitor em tempo real do sistema de arquivos para sincronizar com o Windows Explorer
  void _startFileSystemWatcher() {
    _watcherSubscription?.cancel();
    try {
      final dir = Directory('$_workspacePath/Cadernos');
      if (dir.existsSync()) {
        _watcherSubscription = dir.watch(recursive: true).listen((event) {
          final p = event.path;
          // Ignorar arquivos temporários .tmp imediatamente antes de qualquer verificação
          if (p.endsWith('.tmp')) {
            return;
          }
          // Ignorar arquivos temporários ou de sistema
          if (p.contains(r'\.') || p.contains('/.')) {
            return;
          }
          // Apenas reagir se for arquivo de nota (.cncanvas/.cnsplit) ou alteração de pasta
          if (!_isSupportedNoteFile(p) && !FileSystemEntity.isDirectorySync(p)) {
            return;
          }

          // Ignorar eventos gerados por escritas internas recentes (janela de 2.5 segundos)
          final normalized = p.replaceAll('\\', '/').toLowerCase();
          final writeTime = _recentInternalWrites[normalized];
          if (writeTime != null) {
            if (DateTime.now().difference(writeTime).inMilliseconds < 2500) {
              return;
            } else {
              _recentInternalWrites.remove(normalized);
            }
          }

          // Debounce para evitar varreduras repetitivas em operações de escrita rápida
          _watcherDebounceTimer?.cancel();
          _watcherDebounceTimer = Timer(const Duration(milliseconds: 1200), () {
            scanWorkspace();
          });
        });
      }
    } catch (e) {
      debugPrint('[WorkspaceStorageService] FileSystemWatcher warning: $e');
    }
  }

  /// Carrega a Lixeira (.trash/) sob demanda fora da main thread.
  Future<void> _loadTrashNotes() async {
    if (_isLoadingTrash || _workspacePath.isEmpty) return;
    _isLoadingTrash = true;
    try {
      final trashDir = Directory('$_workspacePath/.trash');
      if (!trashDir.existsSync()) {
        _trashNotes = [];
        _trashLoaded = true;
        return;
      }
      final trashPaths = <String>[];
      for (final entity in trashDir.listSync()) {
        if (entity is File && _isSupportedNoteFile(entity.path)) {
          trashPaths.add(entity.path);
        }
      }
      final docsByPath = await _loadDocsBatch(trashPaths);
      _trashNotes = [
        for (final p in trashPaths)
          if (docsByPath[p] != null) docsByPath[p]!,
      ];
      _trashLoaded = true;
      notifyListeners();
      notesListNotifier.notifyListeners();
    } catch (e) {
      debugPrint('[WorkspaceStorageService] Error scanning .trash: $e');
    } finally {
      _isLoadingTrash = false;
    }
  }

  static bool _isSupportedNoteFile(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.cncanvas') || lower.endsWith('.cnsplit');
  }

  /// Fast-Path de abertura: carrega diretamente apenas 1 nota pelo caminho `.cncanvas` / `.cnsplit`
  /// fora da main thread (Isolate.run) e popula `_mtimeCache` para o scan em background reutilizá-la.
  Future<NoteDocument?> loadSingleNoteFastPath(String filePath) async {
    if (filePath.isEmpty) return null;
    final file = File(filePath);
    if (!await file.exists()) return null;
    final doc = await _loadCachedDoc(file);
    if (doc != null && !_rootNotes.any((n) => n.id == doc.id)) {
      _rootNotes = [doc, ..._rootNotes];
    }
    return doc;
  }

  /// Resolve um lote de arquivos `.cncanvas` usando cache mtime + 1 único Worker Isolate,
  /// hidratando `NoteDocument` em fatias (time-sliced) para nunca travar frames da UI.
  Future<Map<String, NoteDocument>> _loadDocsBatch(List<String> paths) async {
    final result = <String, NoteDocument>{};
    final uncachedPaths = <String>[];

    for (final path in paths) {
      final normalized = path.replaceAll('\\', '/').toLowerCase();
      final cached = _mtimeCache[normalized];
      if (cached != null) {
        try {
          final stat = await File(path).stat();
          if (cached.lastModified.isAtSameMomentAs(stat.modified)) {
            result[path] = cached.doc;
            continue;
          }
        } catch (_) {}
      }
      uncachedPaths.add(path);
    }

    if (uncachedPaths.isNotEmpty) {
      final loaded = await CncanvasFileService.loadBatchMapsFromFiles(uncachedPaths);
      int hydratedInSlice = 0;
      for (final entry in loaded.entries) {
        final doc = NoteDocument.fromCnCanvasMap(entry.value.jsonMap, filePath: entry.key);
        final normalized = entry.key.replaceAll('\\', '/').toLowerCase();
        _mtimeCache[normalized] = (lastModified: entry.value.lastModified, doc: doc);
        result[entry.key] = doc;
        hydratedInSlice++;
        if (hydratedInSlice >= 2) {
          hydratedInSlice = 0;
          await Future<void>.delayed(Duration.zero);
        }
      }
    }

    return result;
  }

  /// Varre a pasta do Workspace usando `.workspace_index.json` (O(1) em ~10ms, zero leitura de `.cncanvas` inalterados).
  /// Arquivos novos ou modificados externamente são hidratados em segundo plano via 1 único Isolate.run.
  Future<void> scanWorkspace({bool includeTrash = false}) async {
    if (_workspacePath.isEmpty) return;

    await _loadWorkspaceIndex();

    final cadernosDir = Directory('$_workspacePath/Cadernos');
    if (!cadernosDir.existsSync()) {
      await _ensureDirectoryStructure();
    }

    final rootNotePaths = <String>[];
    final folderSpecs = <({Directory dir, String name})>[];

    try {
      final entities = cadernosDir.listSync();
      for (final entity in entities) {
        if (entity is Directory) {
          final folderName = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
          if (folderName.startsWith('.')) continue;
          folderSpecs.add((dir: entity, name: folderName));
        } else if (entity is File && _isSupportedNoteFile(entity.path)) {
          rootNotePaths.add(entity.path);
        }
      }
    } catch (e) {
      debugPrint('[WorkspaceStorageService] Error scanning Cadernos: $e');
    }

    final allNotePaths = <String>[...rootNotePaths];
    final scannedNotebooks = <NotebookFolder>[];
    final folderNotePaths = <NotebookFolder, List<String>>{};

    NotebookFolder collectFolderTree(Directory dir, String name) {
      final subFolders = <NotebookFolder>[];
      final localPaths = <String>[];
      Color folderColor = const Color(0xFF00E1FF);
      String folderIcon = 'book';
      String displayName = name;
      bool isPinned = false;

      final metaFile = File('${dir.path}/.notebook_meta.json');
      if (metaFile.existsSync()) {
        try {
          final metaJson = jsonDecode(metaFile.readAsStringSync()) as Map<String, dynamic>;
          if (metaJson['name'] is String && (metaJson['name'] as String).trim().isNotEmpty) {
            displayName = (metaJson['name'] as String).trim();
          }
          if (metaJson['color'] != null) {
            folderColor = Color(metaJson['color'] as int);
          }
          if (metaJson['icon'] != null) {
            folderIcon = metaJson['icon'] as String;
          }
          if (metaJson['isPinned'] is bool) {
            isPinned = metaJson['isPinned'] as bool;
          }
        } catch (_) {}
      }

      try {
        for (final entity in dir.listSync()) {
          if (entity is Directory) {
            final subName = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
            if (subName.startsWith('.')) continue;
            subFolders.add(collectFolderTree(entity, subName));
          } else if (entity is File && _isSupportedNoteFile(entity.path)) {
            localPaths.add(entity.path);
            allNotePaths.add(entity.path);
          }
        }
      } catch (_) {}

      final folder = NotebookFolder(
        id: 'folder_${dir.path.hashCode}',
        name: displayName,
        folderPath: dir.path,
        color: folderColor,
        iconKey: folderIcon,
        isPinned: isPinned,
        notes: <NoteDocument>[],
        subFolders: subFolders,
      );
      folderNotePaths[folder] = localPaths;
      return folder;
    }

    for (final spec in folderSpecs) {
      scannedNotebooks.add(collectFolderTree(spec.dir, spec.name));
    }
    scannedNotebooks.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    // Fase 1 (Instantânea, ~5–15ms): resolve do `_mtimeCache` ou cria stubs leves do `.workspace_index.json`
    // sem abrir nem parsear NENHUM `.cncanvas` inalterado!
    final docsByPath = <String, NoteDocument>{};
    final unindexedPaths = <String>[];
    final validNormalizedPaths = <String>{};

    for (final path in allNotePaths) {
      final normalized = path.replaceAll('\\', '/').toLowerCase();
      validNormalizedPaths.add(normalized);
      FileStat? stat;
      try {
        stat = File(path).statSync();
      } catch (_) {
        continue;
      }

      final memCached = _mtimeCache[normalized];
      if (memCached != null && memCached.lastModified.isAtSameMomentAs(stat.modified)) {
        docsByPath[path] = memCached.doc;
        continue;
      }

      final idxMeta = _indexEntries[normalized];
      if (idxMeta != null &&
          (idxMeta['mtimeMs'] as num?)?.toInt() == stat.modified.millisecondsSinceEpoch &&
          (idxMeta['size'] as num?)?.toInt() == stat.size) {
        final stub = _createStubFromIndex(path, idxMeta);
        docsByPath[path] = stub;
        _mtimeCache[normalized] = (lastModified: stat.modified, doc: stub);
        continue;
      }

      unindexedPaths.add(path);
    }

    // Remove entradas órfãs do índice
    _indexEntries.removeWhere((k, _) => !validNormalizedPaths.contains(k));

    // Se houver arquivos novos/alterados externamente e o índice ainda estiver vazio, carrega em lote via Isolate
    // Caso contrário, publica imediatamente todos os stubs do índice e hidrata os novos em background!
    Future<void> hydrateUnindexed() async {
      if (unindexedPaths.isEmpty) return;
      final loaded = await _loadDocsBatch(unindexedPaths);
      for (final entry in loaded.entries) {
        docsByPath[entry.key] = entry.value;
        _upsertIndexEntry(entry.key, entry.value);
      }
      _rebuildWorkspaceLists(
        scannedNotebooks: scannedNotebooks,
        folderNotePaths: folderNotePaths,
        rootNotePaths: rootNotePaths,
        docsByPath: docsByPath,
      );
    }

    if (docsByPath.isEmpty && unindexedPaths.isNotEmpty) {
      // Primeiro boot antes do índice existir: hidrata em lote fora da main thread
      await hydrateUnindexed();
    } else {
      // Boot normal com índice: publica TODAS as notas e abas instantaneamente!
      _rebuildWorkspaceLists(
        scannedNotebooks: scannedNotebooks,
        folderNotePaths: folderNotePaths,
        rootNotePaths: rootNotePaths,
        docsByPath: docsByPath,
      );
      if (unindexedPaths.isNotEmpty) {
        unawaited(hydrateUnindexed());
      }
    }

    if (includeTrash) {
      _trashLoaded = false;
      await _loadTrashNotes();
    }
  }

  void _rebuildWorkspaceLists({
    required List<NotebookFolder> scannedNotebooks,
    required Map<NotebookFolder, List<String>> folderNotePaths,
    required List<String> rootNotePaths,
    required Map<String, NoteDocument> docsByPath,
  }) {
    for (final entry in folderNotePaths.entries) {
      entry.key.notes
        ..clear()
        ..addAll([
          for (final p in entry.value)
            if (docsByPath[p] != null) docsByPath[p]!,
        ]);
    }

    final scannedRootNotes = <NoteDocument>[
      for (final p in rootNotePaths)
        if (docsByPath[p] != null) docsByPath[p]!,
    ];

    _deduplicateScannedNotes(scannedNotebooks, scannedRootNotes);

    _notebooks = scannedNotebooks;
    _rootNotes = scannedRootNotes;
    notifyListeners();
    notesListNotifier.notifyListeners();
  }

  void _deduplicateScannedNotes(List<NotebookFolder> notebooks, List<NoteDocument> rootNotes) {
    final bestById = <String, NoteDocument>{};

    void collect(List<NoteDocument> list) {
      for (final doc in list) {
        final existing = bestById[doc.id];
        if (existing == null || doc.updatedAt.isAfter(existing.updatedAt)) {
          bestById[doc.id] = doc;
        }
      }
    }

    void collectFolder(NotebookFolder folder) {
      collect(folder.notes);
      for (final sub in folder.subFolders) {
        collectFolder(sub);
      }
    }

    collect(rootNotes);
    for (final nb in notebooks) {
      collectFolder(nb);
    }

    final claimedIds = <String>{};
    void filterList(List<NoteDocument> list) {
      list.retainWhere((doc) {
        if (identical(bestById[doc.id], doc) && claimedIds.add(doc.id)) {
          return true;
        }
        return false;
      });
    }

    void filterFolder(NotebookFolder folder) {
      filterList(folder.notes);
      for (final sub in folder.subFolders) {
        filterFolder(sub);
      }
    }

    filterList(rootNotes);
    for (final nb in notebooks) {
      filterFolder(nb);
    }
  }

  /// Sanitiza um nome de arquivo ou pasta contra Path Traversal (..), caracteres de controle de shell e nomes reservados do Windows
  static String sanitizeFileSystemName(String rawName) {
    var cleaned = rawName
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F&^%!;]'), '_')
        .trim();
    // Remove pontos e espaços finais (inválidos na API Win32)
    while (cleaned.endsWith('.') || cleaned.endsWith(' ')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    while (cleaned.startsWith('.')) {
      cleaned = cleaned.substring(1).trim();
    }
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      cleaned = 'Sem_Titulo';
    }
    final reservedWin = RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$', caseSensitive: false);
    if (reservedWin.hasMatch(cleaned)) {
      cleaned = '_$cleaned';
    }
    if (cleaned.length > 120) {
      cleaned = cleaned.substring(0, 120).trim();
    }
    return cleaned;
  }

  /// Resolve um caminho único no diretório alvo para evitar sobrescrita silenciosa de notas existentes
  static String _resolveUniqueFilePath(
    String dirPath,
    String baseNameWithoutExt, {
    String? ignoreCurrentPath,
    String extension = '.cncanvas',
  }) {
    final safeBase = sanitizeFileSystemName(baseNameWithoutExt);
    final normalizedIgnore = ignoreCurrentPath?.replaceAll('\\', '/').toLowerCase();

    var candidate = '$dirPath/$safeBase$extension';
    if (normalizedIgnore != null && candidate.replaceAll('\\', '/').toLowerCase() == normalizedIgnore) {
      return candidate;
    }
    int counter = 2;
    while (File(candidate).existsSync()) {
      final candidateNorm = candidate.replaceAll('\\', '/').toLowerCase();
      if (normalizedIgnore != null && candidateNorm == normalizedIgnore) {
        return candidate;
      }
      candidate = '$dirPath/$safeBase ($counter)$extension';
      counter++;
    }
    return candidate;
  }

  /// Agenda o salvamento contínuo (Autosave com debounce de 2500ms para não disputar a UI thread durante escrita)
  void queueAutosave(NoteDocument doc, {String? targetFolderName}) {
    doc.updatedAt = DateTime.now();
    if ((doc.filePath == null || doc.filePath!.isEmpty) && _workspacePath.isNotEmpty) {
      final safeFolder = targetFolderName != null && targetFolderName.isNotEmpty
          ? sanitizeFileSystemName(targetFolderName)
          : null;
      final folder = safeFolder != null
          ? '$_workspacePath/Cadernos/$safeFolder'
          : '$_workspacePath/Cadernos';
      doc.filePath = _resolveUniqueFilePath(folder, doc.title);
    }
    _pendingSaveDocIds.add(doc.id);
    _pendingDocs[doc.id] = doc;
    _autosaveDebounceTimer?.cancel();
    _autosaveDebounceTimer = Timer(const Duration(milliseconds: 2500), () async {
      await flushPendingSaves();
    });
  }

  /// Descarrega imediatamente todas as notas com autosave pendente diretamente no disco
  Future<void> flushPendingSaves() async {
    _autosaveDebounceTimer?.cancel();
    if (_pendingDocs.isNotEmpty) {
      final docsToSave = List<NoteDocument>.from(_pendingDocs.values);
      _pendingDocs.clear();
      _pendingSaveDocIds.clear();
      for (final doc in docsToSave) {
        await saveNoteNow(doc, broadcastSync: false);
      }
    }
  }

  /// Alias para queueAutosave
  void scheduleAutoSave(NoteDocument doc) => queueAutosave(doc);

  /// Registro em memória de títulos e caminhos atualizados para manter abas abertas sincronizadas
  final Map<String, ({String title, String? filePath})> _liveNoteMetadata = {};

  /// Busca uma nota pelo ID em toda a árvore (raiz, cadernos e subnotas recursivas)
  NoteDocument? findNoteById(String noteId) {
    NoteDocument? searchList(List<NoteDocument> list) {
      for (final n in list) {
        if (n.id == noteId) return n;
        if (n.children.isNotEmpty) {
          final found = searchList(n.children);
          if (found != null) return found;
        }
      }
      return null;
    }

    final inRoot = searchList(_rootNotes);
    if (inRoot != null) return inRoot;

    for (final nb in _notebooks) {
      final inNb = searchList(nb.notes);
      if (inNb != null) return inNb;
    }
    return null;
  }

  /// Retorna o título mais recente da nota para sincronização imediata com a NoteTabBar
  String? getLiveNoteTitle(String noteId) {
    final live = _liveNoteMetadata[noteId];
    if (live != null) return live.title;
    return findNoteById(noteId)?.title;
  }

  /// Salva imediatamente a nota no disco em formato .cncanvas
  Future<void> saveNote(NoteDocument doc, {bool broadcastSync = false}) => saveNoteNow(doc, broadcastSync: broadcastSync);

  /// Salva imediatamente a nota no disco em formato .cncanvas
  Future<void> saveNoteNow(NoteDocument doc, {String? targetFolderName, bool broadcastSync = false}) async {
    if (_workspacePath.isEmpty) return;

    // Proteção absoluta contra perda de dados: se a nota ainda for um stub leve do índice
    // (ex: usuário renomeou ou favoritou na Home antes de abrir), hidrata o conteúdo completo
    // preservando os metadados editados antes de gravar no disco!
    if (!doc.isContentLoaded) {
      final editedTitle = doc.title;
      final editedFavorite = doc.isFavorite;
      final editedTags = List<String>.from(doc.tags);
      final editedUpdatedAt = doc.updatedAt;
      final editedSummary = doc.aiSummary;
      await ensureNoteLoaded(doc);
      doc.title = editedTitle;
      doc.isFavorite = editedFavorite;
      doc.tags = editedTags;
      doc.updatedAt = editedUpdatedAt;
      if (editedSummary != null) doc.aiSummary = editedSummary;
    }

    // Sincroniza título e caminho caso a nota tenha sido renomeada ou movida pela Sidebar enquanto aberta
    final liveMeta = _liveNoteMetadata[doc.id];
    if (liveMeta != null) {
      doc.title = liveMeta.title;
      if (liveMeta.filePath != null && liveMeta.filePath!.isNotEmpty) {
        doc.filePath = liveMeta.filePath;
      }
    }

    String filePath = doc.filePath ?? '';
    if (filePath.isEmpty) {
      final safeFolder = targetFolderName != null && targetFolderName.isNotEmpty
          ? sanitizeFileSystemName(targetFolderName)
          : null;
      final folder = safeFolder != null
          ? '$_workspacePath/Cadernos/$safeFolder'
          : '$_workspacePath/Cadernos';
      
      final dir = Directory(folder);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      filePath = _resolveUniqueFilePath(folder, doc.title);
    }

    try {
      _recordInternalWrite(filePath, doc);
      await CncanvasFileService.saveToCnCanvasFile(doc, filePath);
      _recordInternalWrite(filePath, doc);
      _upsertIndexEntry(filePath, doc);
      _liveNoteMetadata[doc.id] = (title: doc.title, filePath: doc.filePath);
      if (broadcastSync) {
        FamilySyncController.instance.broadcastNoteUpserted(doc);
      }
    } catch (e) {
      debugPrint('[WorkspaceStorageService] Erro ao salvar nota ${doc.id}: $e');
    }
  }

  /// Cria um novo caderno físico no disco
  Future<NotebookFolder> createNotebook(String name, {Color color = const Color(0xFF00E1FF), String iconKey = 'book'}) async {
    final safeName = sanitizeFileSystemName(name);
    final folderPath = '$_workspacePath/Cadernos/$safeName';
    final dir = Directory(folderPath);
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }

    // Salvar metadados visuais no disco (.notebook_meta.json)
    final metaFile = File('$folderPath/.notebook_meta.json');
    try {
      metaFile.writeAsStringSync(jsonEncode({
        'name': name,
        'color': color.toARGB32(),
        'icon': iconKey,
      }));
    } catch (_) {}

    final folder = NotebookFolder(
      id: 'folder_${folderPath.hashCode}',
      name: name,
      folderPath: folderPath,
      color: color,
      iconKey: iconKey,
    );

    _notebooks.add(folder);
    FamilySyncController.instance.broadcastNotebookUpserted(folder);
    notifyListeners();
    notesListNotifier.notifyListeners();
    return folder;
  }

  /// Cria um subcaderno dentro de [parent].
  Future<NotebookFolder> createSubNotebook(
    NotebookFolder parent,
    String name, {
    Color? color,
    String iconKey = 'book',
  }) async {
    final safeName = sanitizeFileSystemName(name);
    final folderPath = '${parent.folderPath}/$safeName';
    final dir = Directory(folderPath);
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    final effectiveColor = color ?? parent.color;
    final sub = NotebookFolder(
      id: 'folder_${folderPath.hashCode}',
      name: name,
      folderPath: folderPath,
      color: effectiveColor,
      iconKey: iconKey,
    );
    _writeNotebookMeta(sub);
    parent.subFolders.add(sub);
    FamilySyncController.instance.broadcastNotebookUpserted(sub);
    notifyListeners();
    notesListNotifier.notifyListeners();
    return sub;
  }

  /// Atualiza metadados visuais (cor, ícone, fixado) de um caderno.
  Future<void> updateNotebookMeta(
    NotebookFolder notebook, {
    Color? color,
    String? iconKey,
    bool? isPinned,
  }) async {
    if (color != null) notebook.color = color;
    if (iconKey != null) notebook.iconKey = iconKey;
    if (isPinned != null) notebook.isPinned = isPinned;
    _writeNotebookMeta(notebook);
    _notebooks.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    FamilySyncController.instance.broadcastNotebookUpserted(notebook);
    notifyListeners();
    notesListNotifier.notifyListeners();
  }

  /// Renomeia um caderno (preservando notas e metadados).
  Future<void> renameNotebook(NotebookFolder notebook, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    notebook.name = trimmed;
    _writeNotebookMeta(notebook);
    FamilySyncController.instance.broadcastNotebookUpserted(notebook);
    notifyListeners();
    notesListNotifier.notifyListeners();
  }

  /// Exclui um caderno movendo todas as suas notas (e subcadernos) para a Lixeira.
  Future<void> deleteNotebookToTrash(NotebookFolder notebook) async {
    final allNotes = <NoteDocument>[];
    void collectNotes(NotebookFolder folder) {
      allNotes.addAll(folder.notes);
      for (final sub in folder.subFolders) {
        collectNotes(sub);
      }
    }

    collectNotes(notebook);
    if (allNotes.isNotEmpty) {
      await moveMultipleToTrash(allNotes);
    }

    final dir = Directory(notebook.folderPath);
    if (dir.existsSync()) {
      try {
        await dir.delete(recursive: true);
      } catch (e) {
        debugPrint('[WorkspaceStorage] Erro ao deletar pasta do caderno, movendo para .Lixeira: $e');
        try {
          final trashDir = Directory('$_workspacePath/.Lixeira');
          if (!trashDir.existsSync()) {
            await trashDir.create(recursive: true);
          }
          await dir.rename(
            '${trashDir.path}/.removed_notebook_${DateTime.now().millisecondsSinceEpoch}',
          );
        } catch (e2) {
          debugPrint('[WorkspaceStorage] Falha ao mover pasta do caderno para .Lixeira: $e2');
        }
      }
    }

    await _loadTrashNotes();

    bool removeFromList(List<NotebookFolder> list) {
      for (final f in list) {
        if (f.subFolders.any((s) => s.id == notebook.id)) {
          f.subFolders.removeWhere((s) => s.id == notebook.id);
          return true;
        }
        if (removeFromList(f.subFolders)) return true;
      }
      return false;
    }

    final deletedRelativeFolder = _extractRelativeNotebookFolderPath(notebook.folderPath);
    _notebooks.removeWhere((f) => f.id == notebook.id);
    removeFromList(_notebooks);
    if (deletedRelativeFolder != null && deletedRelativeFolder.isNotEmpty) {
      FamilySyncController.instance.broadcastNotebookDeleted(deletedRelativeFolder);
    }
    notifyListeners();
    notesListNotifier.notifyListeners();
  }

  /// Retorna o caminho relativo de um caderno dentro de `Cadernos/` (ex: `Matemática/Cálculo`)
  String? getRelativeNotebookFolder(String? filePath) {
    if (filePath == null || filePath.isEmpty) return null;
    return _extractRelativeCadernosFolder(filePath);
  }

  String? _extractRelativeNotebookFolderPath(String folderPath) {
    final normalizedFolder = folderPath.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    final cadernosRoot = '$_workspacePath/Cadernos'.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    final prefix = '$cadernosRoot/';
    if (!normalizedFolder.toLowerCase().startsWith(prefix.toLowerCase())) {
      return null;
    }
    final rel = normalizedFolder.substring(prefix.length);
    return rel.isEmpty ? null : rel;
  }

  /// Garante que um caderno (ou subcaderno) sincronizado exista fisicamente e na árvore em memória
  Future<NotebookFolder> ensureSyncedNotebookExists(
    String relativeFolder, {
    String? name,
    Color? color,
    String? iconKey,
    bool? isPinned,
  }) async {
    final rawSegments = relativeFolder
        .replaceAll('\\', '/')
        .split('/')
        .map((s) => sanitizeFileSystemName(s.trim()))
        .where((s) => s.isNotEmpty && s != '.' && s != '..')
        .toList();

    if (rawSegments.isEmpty) {
      throw ArgumentError('relativeFolder vazio');
    }

    List<NotebookFolder> currentList = _notebooks;
    String currentPath = '$_workspacePath/Cadernos';
    NotebookFolder? currentFolder;
    bool changed = false;

    for (int i = 0; i < rawSegments.length; i++) {
      final seg = rawSegments[i];
      currentPath = '$currentPath/$seg';
      final isLeaf = i == rawSegments.length - 1;

      final existingIdx = currentList.indexWhere(
        (f) => f.folderPath.replaceAll('\\', '/').toLowerCase() ==
            currentPath.replaceAll('\\', '/').toLowerCase(),
      );

      if (existingIdx >= 0) {
        currentFolder = currentList[existingIdx];
        if (isLeaf) {
          bool metaChanged = false;
          if (name != null && name.isNotEmpty && currentFolder.name != name) {
            currentFolder.name = name;
            metaChanged = true;
          }
          if (color != null && currentFolder.color.toARGB32() != color.toARGB32()) {
            currentFolder.color = color;
            metaChanged = true;
          }
          if (iconKey != null && iconKey.isNotEmpty && currentFolder.iconKey != iconKey) {
            currentFolder.iconKey = iconKey;
            metaChanged = true;
          }
          if (isPinned != null && currentFolder.isPinned != isPinned) {
            currentFolder.isPinned = isPinned;
            metaChanged = true;
          }
          if (metaChanged) {
            _writeNotebookMeta(currentFolder);
            changed = true;
          }
        }
      } else {
        final dir = Directory(currentPath);
        if (!dir.existsSync()) {
          await dir.create(recursive: true);
        }
        final folder = NotebookFolder(
          id: 'folder_${currentPath.hashCode}',
          name: (isLeaf && name != null && name.isNotEmpty) ? name : seg,
          folderPath: currentPath,
          color: (isLeaf && color != null) ? color : const Color(0xFF00E1FF),
          iconKey: (isLeaf && iconKey != null && iconKey.isNotEmpty) ? iconKey : 'book',
          isPinned: isLeaf ? (isPinned ?? false) : false,
        );
        _writeNotebookMeta(folder);
        currentList.add(folder);
        currentFolder = folder;
        changed = true;
      }
      currentList = currentFolder.subFolders;
    }

    if (changed) {
      _notebooks.sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      notifyListeners();
      notesListNotifier.notifyListeners();
    }
    return currentFolder!;
  }

  /// Remove um caderno removido remotamente caso exista e esteja vazio
  Future<void> removeSyncedNotebookIfEmpty(String relativeFolder) async {
    final normalizedRel = relativeFolder.replaceAll('\\', '/').replaceAll(RegExp(r'^/+|/+$'), '');
    if (normalizedRel.isEmpty) return;
    final targetPath = '$_workspacePath/Cadernos/$normalizedRel'.replaceAll('\\', '/').toLowerCase();

    bool removeRec(List<NotebookFolder> list) {
      for (int i = 0; i < list.length; i++) {
        final f = list[i];
        if (f.folderPath.replaceAll('\\', '/').toLowerCase() == targetPath) {
          if (f.notes.isEmpty && f.subFolders.isEmpty) {
            final dir = Directory(f.folderPath);
            if (dir.existsSync()) {
              try {
                dir.deleteSync(recursive: true);
              } catch (_) {}
            }
            list.removeAt(i);
            return true;
          }
          return false;
        }
        if (removeRec(f.subFolders)) return true;
      }
      return false;
    }

    if (removeRec(_notebooks)) {
      notifyListeners();
      notesListNotifier.notifyListeners();
    }
  }

  /// Insere (ou atualiza) uma nota recebida via sincronização no caderno correto e atualiza a UI imediatamente
  Future<void> upsertSyncedNote(NoteDocument doc, {String? relativeFolder}) async {
    if (_workspacePath.isEmpty) return;

    final existing = findNoteById(doc.id);
    if (existing != null) {
      await saveNoteNow(existing, broadcastSync: false);
      notifyListeners();
      notesListNotifier.notifyListeners();
      return;
    }

    NotebookFolder? targetNotebook;
    String folderPath = '$_workspacePath/Cadernos';
    if (relativeFolder != null && relativeFolder.trim().isNotEmpty) {
      targetNotebook = await ensureSyncedNotebookExists(relativeFolder.trim());
      folderPath = targetNotebook.folderPath;
    } else {
      final dir = Directory(folderPath);
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
    }

    final filePath = _resolveUniqueFilePath(
      folderPath,
      doc.title,
      extension: doc.noteType.extension,
    );
    final resolvedTitle = File(filePath).uri.pathSegments.last.replaceAll(doc.noteType.extension, '');
    doc.title = resolvedTitle;
    doc.filePath = filePath;

    _liveNoteMetadata[doc.id] = (title: resolvedTitle, filePath: filePath);
    _recordInternalWrite(filePath, doc);
    await CncanvasFileService.saveToCnCanvasFile(doc, filePath);
    _recordInternalWrite(filePath, doc);
    _upsertIndexEntry(filePath, doc);

    if (targetNotebook != null) {
      targetNotebook.notes.removeWhere((n) => n.id == doc.id);
      targetNotebook.notes.insert(0, doc);
    } else {
      _rootNotes.removeWhere((n) => n.id == doc.id);
      _rootNotes.insert(0, doc);
    }

    notifyListeners();
    notesListNotifier.notifyListeners();
  }

  void _writeNotebookMeta(NotebookFolder notebook) {
    final metaFile = File('${notebook.folderPath}/.notebook_meta.json');
    try {
      metaFile.writeAsStringSync(jsonEncode({
        'name': notebook.name,
        'color': notebook.color.toARGB32(),
        'icon': notebook.iconKey,
        'isPinned': notebook.isPinned,
      }));
    } catch (_) {}
  }

  /// Cria uma nova nota .cncanvas em um caderno específico ou na raiz (resolvendo título único como 'a (2)' se já existir)
  Future<NoteDocument> createNote({
    required String title,
    String? targetFolderName,
    NoteType noteType = NoteType.canvas,
  }) async {
    final safeFolder = targetFolderName != null && targetFolderName.isNotEmpty
        ? sanitizeFileSystemName(targetFolderName)
        : null;
    final folderPath = safeFolder != null
        ? '$_workspacePath/Cadernos/$safeFolder'
        : '$_workspacePath/Cadernos';

    final dir = Directory(folderPath);
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }

    final filePath = _resolveUniqueFilePath(
      folderPath,
      title,
      extension: noteType.extension,
    );
    // Extrai o título resolvido (ex: se 'a' já existia, o título vira 'a (2)')
    final resolvedTitle = File(filePath).uri.pathSegments.last.replaceAll(noteType.extension, '');

    final defaultBgName = SettingsService.instance.currentSettings.defaultBackgroundType;
    final defaultBg = CanvasBackgroundType.values.firstWhere(
      (e) => e.name == defaultBgName,
      orElse: () => CanvasBackgroundType.dotGrid,
    );

    final doc = NoteDocument(
      id: 'note_${DateTime.now().microsecondsSinceEpoch}',
      title: resolvedTitle,
      noteType: noteType,
      filePath: filePath,
      backgroundType: defaultBg,
    );

    _liveNoteMetadata[doc.id] = (title: resolvedTitle, filePath: filePath);
    _recordInternalWrite(filePath, doc);
    await CncanvasFileService.saveToCnCanvasFile(doc, filePath);
    _recordInternalWrite(filePath, doc);
    await scanWorkspace();
    FamilySyncController.instance.broadcastNoteUpserted(doc);
    notifyListeners();
    notesListNotifier.notifyListeners();
    return doc;
  }

  /// Garante que uma nota recebida via sincronização exista no Workspace local com o mesmo ID
  Future<NoteDocument> ensureSyncedNoteExists({
    required String id,
    required String title,
    String? relativeFolder,
  }) async {
    for (final note in allNotes) {
      if (note.id == id) return note;
    }

    NotebookFolder? targetNotebook;
    String folderPath = '$_workspacePath/Cadernos';
    if (relativeFolder != null && relativeFolder.trim().isNotEmpty) {
      targetNotebook = await ensureSyncedNotebookExists(relativeFolder.trim());
      folderPath = targetNotebook.folderPath;
    } else {
      final dir = Directory(folderPath);
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
    }

    final filePath = _resolveUniqueFilePath(folderPath, title);
    final resolvedTitle = File(filePath).uri.pathSegments.last.replaceAll('.cncanvas', '');

    final doc = NoteDocument(
      id: id,
      title: resolvedTitle,
      filePath: filePath,
    );

    _liveNoteMetadata[doc.id] = (title: resolvedTitle, filePath: filePath);
    _recordInternalWrite(filePath, doc);
    await CncanvasFileService.saveToCnCanvasFile(doc, filePath);
    _recordInternalWrite(filePath, doc);
    _upsertIndexEntry(filePath, doc);
    if (targetNotebook != null) {
      targetNotebook.notes.insert(0, doc);
    } else {
      _rootNotes.insert(0, doc);
    }
    notifyListeners();
    notesListNotifier.notifyListeners();
    return doc;
  }

  /// Renomeia atomicamente a nota e o arquivo .cncanvas no disco sem sobrescrever outras notas
  Future<void> renameNote(NoteDocument note, String newTitle) async {
    final cleanTitle = newTitle.trim();
    if (cleanTitle.isEmpty || cleanTitle == note.title) return;

    String resolvedTitle = cleanTitle;
    final currentPath = note.filePath;
    if (currentPath != null && File(currentPath).existsSync()) {
      final parentDir = File(currentPath).parent.path;
      final newPath = _resolveUniqueFilePath(
        parentDir,
        cleanTitle,
        ignoreCurrentPath: currentPath,
      );
      resolvedTitle = File(newPath).uri.pathSegments.last.replaceAll('.cncanvas', '');

      if (currentPath != newPath) {
        final file = File(currentPath);
        try {
          await file.rename(newPath);
        } catch (_) {
          await file.copy(newPath);
          await file.delete();
        }
        note.filePath = newPath;
      }
    }

    note.title = resolvedTitle;
    _liveNoteMetadata[note.id] = (title: resolvedTitle, filePath: note.filePath);
    _scheduleIndexSave();

    if (note.filePath != null) {
      _recordInternalWrite(note.filePath!, note);
      await CncanvasFileService.saveToCnCanvasFile(note, note.filePath!);
      _recordInternalWrite(note.filePath!, note);
    }
    await scanWorkspace();
    FamilySyncController.instance.broadcastNoteMetaUpdated(note);
    notifyListeners();
    notesListNotifier.notifyListeners();
  }

  /// Aninha uma nota arrastada como subnota (filha) de outra nota e remove o arquivo autônomo órfão após confirmação
  Future<void> nestNoteAsSubnote(NoteDocument childNote, NoteDocument parentNote, {bool broadcastSync = true}) async {
    if (childNote.id == parentNote.id) return;

    // Se childNote já pertencia a outro pai, desvincula do pai anterior
    final oldParent = findParentNote(childNote.id);
    if (oldParent != null && oldParent.id != parentNote.id) {
      oldParent.children.removeWhere((c) => c.id == childNote.id);
      if (oldParent.filePath != null && File(oldParent.filePath!).existsSync()) {
        try {
          _recordInternalWrite(oldParent.filePath!, oldParent);
          await CncanvasFileService.saveToCnCanvasFile(oldParent, oldParent.filePath!);
          _recordInternalWrite(oldParent.filePath!, oldParent);
        } catch (_) {}
      }
    }

    // Remove child de onde ela estiver na árvore
    _removeNoteFromList(_rootNotes, childNote.id);
    for (final nb in _notebooks) {
      _removeNoteFromList(nb.notes, childNote.id);
    }

    final oldStandalonePath = childNote.filePath;
    childNote.filePath = null;

    // Se já estiver como filha, evita duplicata
    if (!parentNote.children.any((n) => n.id == childNote.id)) {
      parentNote.children.add(childNote);
    }

    if (parentNote.filePath != null) {
      _recordInternalWrite(parentNote.filePath!, parentNote);
      await CncanvasFileService.saveToCnCanvasFile(parentNote, parentNote.filePath!);
      _recordInternalWrite(parentNote.filePath!, parentNote);
      // Remove o arquivo autônomo antigo somente após o pai ter sido salvo atomicamente no disco
      if (oldStandalonePath != null &&
          oldStandalonePath != parentNote.filePath &&
          File(oldStandalonePath).existsSync()) {
        try {
          await File(oldStandalonePath).delete();
        } catch (_) {}
      }
    }
    await scanWorkspace();
    if (broadcastSync) {
      FamilySyncController.instance.broadcastSubnoteNested(childNote.id, parentNote.id);
    }
    notifyListeners();
    notesListNotifier.notifyListeners();
  }

  /// Localiza a nota pai de uma subnota (se houver)
  NoteDocument? findParentNote(String childId) {
    NoteDocument? search(List<NoteDocument> list) {
      for (final doc in list) {
        if (doc.children.any((c) => c.id == childId)) {
          return doc;
        }
        final deeper = search(doc.children);
        if (deeper != null) return deeper;
      }
      return null;
    }

    final inRoot = search(_rootNotes);
    if (inRoot != null) return inRoot;

    for (final nb in _notebooks) {
      final inNb = search(nb.notes);
      if (inNb != null) return inNb;
    }
    return null;
  }

  /// Promove uma subnota para nota autônoma (independente), salvando-a em arquivo .cncanvas próprio
  /// e removendo-a atomicamente da lista de filhos da nota pai no disco, evitando qualquer duplicação.
  Future<NoteDocument?> promoteSubnote(NoteDocument subnote, {String? targetFolderName, bool broadcastSync = true}) async {
    final parent = findParentNote(subnote.id);
    if (parent != null) {
      parent.children.removeWhere((c) => c.id == subnote.id);
      if (parent.filePath != null && File(parent.filePath!).existsSync()) {
        try {
          _recordInternalWrite(parent.filePath!, parent);
          await CncanvasFileService.saveToCnCanvasFile(parent, parent.filePath!);
          _recordInternalWrite(parent.filePath!, parent);
        } catch (e) {
          debugPrint('[WorkspaceStorageService] Erro ao salvar nota pai após desaninhamento: $e');
        }
      }
    }

    final safeFolder = targetFolderName != null && targetFolderName.isNotEmpty
        ? sanitizeFileSystemName(targetFolderName)
        : null;
    final folder = safeFolder != null
        ? '$_workspacePath/Cadernos/$safeFolder'
        : '$_workspacePath/Cadernos';

    final dir = Directory(folder);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    final newFilePath = _resolveUniqueFilePath(folder, subnote.title, ignoreCurrentPath: subnote.filePath);
    subnote.filePath = newFilePath;
    _recordInternalWrite(newFilePath, subnote);
    await CncanvasFileService.saveToCnCanvasFile(subnote, newFilePath);
    _recordInternalWrite(newFilePath, subnote);
    _liveNoteMetadata[subnote.id] = (title: subnote.title, filePath: newFilePath);

    if (targetFolderName != null && targetFolderName.isNotEmpty) {
      final nb = _notebooks.where((n) => n.name == targetFolderName).firstOrNull ?? _notebooks.firstOrNull;
      if (nb != null) {
        nb.notes.removeWhere((n) => n.id == subnote.id);
        nb.notes.add(subnote);
      } else {
        _rootNotes.removeWhere((n) => n.id == subnote.id);
        _rootNotes.add(subnote);
      }
    } else {
      _rootNotes.removeWhere((n) => n.id == subnote.id);
      _rootNotes.add(subnote);
    }

    await scanWorkspace();
    if (broadcastSync) {
      FamilySyncController.instance.broadcastSubnotePromoted(subnote.id, safeFolder);
    }
    notifyListeners();
    notesListNotifier.notifyListeners();
    return subnote;
  }

  /// Reordena uma nota arrastada para antes ou depois de uma nota de destino
  Future<void> reorderNote(NoteDocument dragged, NoteDocument target, bool before, {String? targetFolderName}) async {
    if (dragged.id == target.id) return;

    // Se a nota arrastada era uma subnota, remove da nota pai e salva o pai
    final parent = findParentNote(dragged.id);
    if (parent != null) {
      parent.children.removeWhere((c) => c.id == dragged.id);
      if (parent.filePath != null && File(parent.filePath!).existsSync()) {
        try {
          _recordInternalWrite(parent.filePath!, parent);
          await CncanvasFileService.saveToCnCanvasFile(parent, parent.filePath!);
          _recordInternalWrite(parent.filePath!, parent);
        } catch (_) {}
      }

      if (dragged.filePath == null || !File(dragged.filePath!).existsSync()) {
        final safeFolder = targetFolderName != null && targetFolderName.isNotEmpty
            ? sanitizeFileSystemName(targetFolderName)
            : null;
        final folder = safeFolder != null
            ? '$_workspacePath/Cadernos/$safeFolder'
            : '$_workspacePath/Cadernos';
        final dir = Directory(folder);
        if (!dir.existsSync()) dir.createSync(recursive: true);
        final newPath = _resolveUniqueFilePath(folder, dragged.title);
        dragged.filePath = newPath;
        _recordInternalWrite(newPath, dragged);
        await CncanvasFileService.saveToCnCanvasFile(dragged, newPath);
        _recordInternalWrite(newPath, dragged);
        _liveNoteMetadata[dragged.id] = (title: dragged.title, filePath: newPath);
      }
    } else {
      // Primeiro move o arquivo se for para outro caderno
      await moveNoteToNotebook(dragged, targetFolderName);
    }

    // Ajusta a ordem na lista apropriada
    List<NoteDocument> list;
    if (targetFolderName != null && targetFolderName.isNotEmpty) {
      final nb = _notebooks.where((n) => n.name == targetFolderName).firstOrNull ?? _notebooks.firstOrNull;
      list = nb != null ? nb.notes : _rootNotes;
    } else {
      list = _rootNotes;
    }

    list.removeWhere((n) => n.id == dragged.id);
    final targetIdx = list.indexWhere((n) => n.id == target.id);
    if (targetIdx != -1) {
      final insertIdx = before ? targetIdx : (targetIdx + 1);
      list.insert(insertIdx.clamp(0, list.length), dragged);
    } else {
      list.add(dragged);
    }

    notifyListeners();
    notesListNotifier.notifyListeners();
  }

  bool _removeNoteFromList(List<NoteDocument> list, String noteId) {
    final idx = list.indexWhere((n) => n.id == noteId);
    if (idx != -1) {
      list.removeAt(idx);
      return true;
    }
    for (final item in list) {
      if (_removeNoteFromList(item.children, noteId)) return true;
    }
    return false;
  }

  /// Atualiza o título de uma nota sincronizada mantendo `_liveNoteMetadata`, arquivo físico e índice consistentes
  /// (evita que `saveNoteNow` reverta o título remoto para o título antigo).
  Future<void> updateSyncedNoteTitle(NoteDocument note, String newTitle) async {
    final cleanTitle = newTitle.trim();
    if (cleanTitle.isEmpty) return;

    String resolvedTitle = cleanTitle;
    final currentPath = note.filePath;
    if (currentPath != null && currentPath.isNotEmpty && File(currentPath).existsSync()) {
      final parentDir = File(currentPath).parent.path;
      final newPath = _resolveUniqueFilePath(
        parentDir,
        cleanTitle,
        ignoreCurrentPath: currentPath,
        extension: note.noteType.extension,
      );
      resolvedTitle = File(newPath).uri.pathSegments.last.replaceAll(note.noteType.extension, '');
      if (currentPath != newPath) {
        final file = File(currentPath);
        try {
          await file.rename(newPath);
        } catch (_) {
          await file.copy(newPath);
          if (file.existsSync()) {
            await file.delete();
          }
        }
        _mtimeCache.remove(currentPath.replaceAll('\\', '/').toLowerCase());
        note.filePath = newPath;
        _recordInternalWrite(newPath, note);
      }
    }

    note.title = resolvedTitle;
    _liveNoteMetadata[note.id] = (title: resolvedTitle, filePath: note.filePath);
    if (note.filePath != null && note.filePath!.isNotEmpty) {
      _upsertIndexEntry(note.filePath!, note);
    }
    _scheduleIndexSave();
    notifyListeners();
    notesListNotifier.notifyListeners();
  }

  /// Move uma nota entre cadernos (ou para a raiz de Cadernos/ se targetFolderName for null) sem sobrescrever existentes
  Future<void> moveNoteToNotebook(NoteDocument note, String? targetFolderName, {bool broadcastSync = true}) async {
    // Se a nota for uma subnota, promove-a para nota autônoma no caderno ou raiz de destino
    final parent = findParentNote(note.id);
    if (parent != null) {
      await promoteSubnote(note, targetFolderName: targetFolderName, broadcastSync: broadcastSync);
      return;
    }

    final currentPath = note.filePath;
    if (currentPath == null || !File(currentPath).existsSync()) return;

    final safeFolder = targetFolderName != null && targetFolderName.trim().isNotEmpty
        ? targetFolderName
            .replaceAll('\\', '/')
            .split('/')
            .map((s) => sanitizeFileSystemName(s.trim()))
            .where((s) => s.isNotEmpty && s != '.' && s != '..')
            .join('/')
        : null;
    final targetDir = (safeFolder != null && safeFolder.isNotEmpty)
        ? '$_workspacePath/Cadernos/$safeFolder'
        : '$_workspacePath/Cadernos';

    final targetDirPath = Directory(targetDir);
    if (!targetDirPath.existsSync()) {
      targetDirPath.createSync(recursive: true);
    }

    if (File(currentPath).parent.path.replaceAll('\\', '/') == targetDir.replaceAll('\\', '/')) {
      return;
    }

    final newPath = _resolveUniqueFilePath(
      targetDir,
      note.title,
      ignoreCurrentPath: currentPath,
    );
    if (currentPath != newPath) {
      _pendingDocs.remove(note.id);
      _pendingSaveDocIds.remove(note.id);
      _mtimeCache.remove(currentPath.replaceAll('\\', '/').toLowerCase());
      final file = File(currentPath);
      try {
        await file.rename(newPath);
      } catch (_) {
        await file.copy(newPath);
        if (file.existsSync()) {
          await file.delete();
        }
      }
      note.filePath = newPath;
      _liveNoteMetadata[note.id] = (title: note.title, filePath: newPath);
      _scheduleIndexSave();
      note.filePath = newPath;
      _liveNoteMetadata[note.id] = (title: note.title, filePath: newPath);
      _recordInternalWrite(newPath, note);
      await scanWorkspace();
      if (broadcastSync) {
        FamilySyncController.instance.broadcastNoteMoved(note, safeFolder);
      }
      notesListNotifier.notifyListeners();
    }
  }

  /// Abre a nota no navegador web padrão do sistema via HTML autônomo temporário (imune a Command Injection)
  Future<void> openInBrowser(NoteDocument note) async {
    if (note.filePath == null || !File(note.filePath!).existsSync()) {
      await saveNoteNow(note);
    }
    if (note.filePath != null) {
      final safeId = sanitizeFileSystemName(note.id);
      final tempHtmlPath = '${Directory.systemTemp.path}/connotes_web_$safeId.html';
      await CncanvasFileService.exportToHtml(note, tempHtmlPath);

      final absoluteHtmlPath = File(tempHtmlPath).absolute.path;
      if (Platform.isWindows) {
        await Process.run('rundll32.exe', ['url.dll,FileProtocolHandler', absoluteHtmlPath], runInShell: false);
      } else if (Platform.isMacOS) {
        await Process.run('open', [absoluteHtmlPath], runInShell: false);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [absoluteHtmlPath], runInShell: false);
      }
    }
  }

  /// Lixeira Etapa 1: Move a nota fisicamente para a pasta .trash/ sem colidir com arquivos de mesmo nome
  Future<void> moveToTrash(NoteDocument doc, {bool broadcastSync = true}) async {
    _pendingDocs.remove(doc.id);
    _pendingSaveDocIds.remove(doc.id);
    await _moveSingleToTrashFile(doc);
    if (broadcastSync) {
      FamilySyncController.instance.broadcastNoteDeleted(doc.id);
    }
    await scanWorkspace();
    await _loadTrashNotes();
    notesListNotifier.notifyListeners();
  }

  Future<void> moveMultipleToTrash(List<NoteDocument> docs, {bool broadcastSync = true}) async {
    if (docs.isEmpty) return;
    for (final doc in docs) {
      _pendingDocs.remove(doc.id);
      _pendingSaveDocIds.remove(doc.id);
      await _moveSingleToTrashFile(doc);
      if (broadcastSync) {
        FamilySyncController.instance.broadcastNoteDeleted(doc.id);
      }
    }
    await scanWorkspace();
    await _loadTrashNotes();
    notesListNotifier.notifyListeners();
  }

  File get _trashOriginsFile => File('$_workspacePath/.trash/.origins.json');

  Map<String, String> _readTrashOrigins() {
    try {
      final file = _trashOriginsFile;
      if (!file.existsSync()) return <String, String>{};
      final raw = file.readAsStringSync();
      if (raw.trim().isEmpty) return <String, String>{};
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map(
          (k, v) => MapEntry(k.toString(), v.toString()),
        );
      }
    } catch (e) {
      debugPrint('[WorkspaceStorageService] Error reading trash origins: $e');
    }
    return <String, String>{};
  }

  Future<void> _writeTrashOrigins(Map<String, String> origins) async {
    try {
      final trashDir = Directory('$_workspacePath/.trash');
      if (!trashDir.existsSync()) {
        if (origins.isEmpty) return;
        trashDir.createSync(recursive: true);
      }
      final file = _trashOriginsFile;
      if (origins.isEmpty) {
        if (file.existsSync()) await file.delete();
      } else {
        await file.writeAsString(jsonEncode(origins));
      }
    } catch (e) {
      debugPrint('[WorkspaceStorageService] Error writing trash origins: $e');
    }
  }

  String? _extractRelativeCadernosFolder(String filePath) {
    final normalizedFile = filePath.replaceAll('\\', '/');
    final cadernosRoot = '$_workspacePath/Cadernos'.replaceAll('\\', '/');
    final prefix = '$cadernosRoot/';
    if (!normalizedFile.toLowerCase().startsWith(prefix.toLowerCase())) {
      return null;
    }
    final relative = normalizedFile.substring(prefix.length);
    final lastSlash = relative.lastIndexOf('/');
    if (lastSlash <= 0) return null;
    return relative.substring(0, lastSlash);
  }

  String _fileBasename(String filePath) {
    final normalized = filePath.replaceAll('\\', '/');
    final lastSlash = normalized.lastIndexOf('/');
    return lastSlash >= 0 ? normalized.substring(lastSlash + 1) : normalized;
  }

  Future<void> _moveSingleToTrashFile(NoteDocument doc) async {
    if (doc.filePath != null && File(doc.filePath!).existsSync()) {
      final originalFolder = _extractRelativeCadernosFolder(doc.filePath!);
      final trashDir = Directory('$_workspacePath/.trash');
      if (!trashDir.existsSync()) {
        trashDir.createSync(recursive: true);
      }
      final trashPath = _resolveUniqueFilePath(
        trashDir.path,
        doc.title,
        ignoreCurrentPath: doc.filePath,
        extension: doc.noteType.extension,
      );
      final file = File(doc.filePath!);
      try {
        await file.rename(trashPath);
        doc.filePath = trashPath;
      } catch (_) {
        await file.copy(trashPath);
        await file.delete();
        doc.filePath = trashPath;
      }
      if (originalFolder != null && originalFolder.isNotEmpty) {
        final origins = _readTrashOrigins();
        origins[_fileBasename(trashPath)] = originalFolder;
        await _writeTrashOrigins(origins);
      }
    }
  }

  /// Lixeira Etapa 2: Restaura uma nota da .trash/ de volta para seu caderno original
  /// (ou para [targetFolderName], se informado) sem sobrescrever notas existentes
  Future<void> restoreFromTrash(NoteDocument doc, {String? targetFolderName, bool broadcastSync = true}) async {
    String? restoredFolder;
    if (doc.filePath != null && File(doc.filePath!).existsSync()) {
      final trashedKey = _fileBasename(doc.filePath!);
      final origins = _readTrashOrigins();
      final savedRelativeFolder = origins.remove(trashedKey);

      final String targetFolder;
      if (targetFolderName != null && targetFolderName.isNotEmpty) {
        final safeFolder = sanitizeFileSystemName(targetFolderName);
        restoredFolder = safeFolder;
        targetFolder = '$_workspacePath/Cadernos/$safeFolder';
      } else if (savedRelativeFolder != null && savedRelativeFolder.isNotEmpty) {
        restoredFolder = savedRelativeFolder;
        targetFolder = '$_workspacePath/Cadernos/$savedRelativeFolder';
      } else {
        targetFolder = '$_workspacePath/Cadernos';
      }

      final targetDir = Directory(targetFolder);
      if (!targetDir.existsSync()) {
        targetDir.createSync(recursive: true);
      }
      final targetPath = _resolveUniqueFilePath(
        targetFolder,
        doc.title,
        ignoreCurrentPath: doc.filePath,
        extension: doc.noteType.extension,
      );
      final file = File(doc.filePath!);
      try {
        await file.rename(targetPath);
        doc.filePath = targetPath;
      } catch (_) {
        await file.copy(targetPath);
        await file.delete();
        doc.filePath = targetPath;
      }
      await _writeTrashOrigins(origins);
    }
    await scanWorkspace();
    await _loadTrashNotes();
    if (broadcastSync) {
      FamilySyncController.instance.broadcastNoteRestored(doc, restoredFolder);
    }
    notesListNotifier.notifyListeners();
  }

  /// Lixeira Etapa 3: Esvazia definitivamente todos os arquivos de .trash/
  Future<void> emptyTrash() async {
    final trashDir = Directory('$_workspacePath/.trash');
    if (trashDir.existsSync()) {
      try {
        final entities = trashDir.listSync();
        for (final entity in entities) {
          if (entity is File) {
            await entity.delete();
          } else if (entity is Directory) {
            await entity.delete(recursive: true);
          }
        }
      } catch (e) {
        debugPrint('[WorkspaceStorageService] Error emptying trash: $e');
      }
    }
    await scanWorkspace();
    await _loadTrashNotes();
    notesListNotifier.notifyListeners();
  }

  /// Remove definitivamente uma ou mais notas específicas da pasta .trash/
  Future<void> deleteTrashNotesPermanently(List<NoteDocument> docs) async {
    final origins = _readTrashOrigins();
    var originsChanged = false;
    for (final doc in docs) {
      final path = doc.filePath;
      if (path == null) continue;
      if (origins.remove(_fileBasename(path)) != null) {
        originsChanged = true;
      }
      try {
        final file = File(path);
        if (file.existsSync()) {
          await file.delete();
        }
      } catch (e) {
        debugPrint('[WorkspaceStorageService] Error deleting trash note: $e');
      }
    }
    if (originsChanged) {
      await _writeTrashOrigins(origins);
    }
    await scanWorkspace();
    await _loadTrashNotes();
    notesListNotifier.notifyListeners();
  }

  /// Altera o diretório do Workspace com migração assistida de arquivos
  Future<void> changeWorkspaceDirectory(String newPath, {required bool migrateExistingFiles}) async {
    if (newPath == _workspacePath) return;

    final oldPath = _workspacePath;
    final newDir = Directory(newPath);
    if (!newDir.existsSync()) {
      await newDir.create(recursive: true);
    }

    if (migrateExistingFiles && oldPath.isNotEmpty && Directory(oldPath).existsSync()) {
      // Migração: copia todos os arquivos de Cadernos/ para o novo destino
      final oldCadernos = Directory('$oldPath/Cadernos');
      final newCadernos = Directory('$newPath/Cadernos');
      if (oldCadernos.existsSync()) {
        if (!newCadernos.existsSync()) newCadernos.createSync(recursive: true);
        await _copyDirectoryRecursively(oldCadernos, newCadernos);
      }
    }

    _workspacePath = newPath;
    await _ensureDirectoryStructure();
    _startFileSystemWatcher();
    await scanWorkspace();
    notifyListeners();
    notesListNotifier.notifyListeners();
  }

  static Future<void> _copyDirectoryRecursively(Directory source, Directory destination) async {
    if (!destination.existsSync()) {
      destination.createSync(recursive: true);
    }
    for (final entity in source.listSync(recursive: false)) {
      if (entity is Directory) {
        final newSubDir = Directory('${destination.path}/${entity.uri.pathSegments.where((s) => s.isNotEmpty).last}');
        await _copyDirectoryRecursively(entity, newSubDir);
      } else if (entity is File) {
        final newFilePath = '${destination.path}/${entity.uri.pathSegments.last}';
        await entity.copy(newFilePath);
      }
    }
  }

  @override
  void dispose() {
    _watcherSubscription?.cancel();
    _autosaveDebounceTimer?.cancel();
    _watcherDebounceTimer?.cancel();
    super.dispose();
  }
}

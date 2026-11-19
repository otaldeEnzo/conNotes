import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'workspace_storage_service.dart';

/// Modelo de Dados para a Sessão Persistente do conNotes
class AppSessionData {
  final String? lastActiveNoteId;
  final String? lastActiveNotePath;
  final String activeScreen; // 'canvas' ou 'home'
  final List<String> openTabNoteIds;
  final List<String> openTabNotePaths;
  final String? selectedTabNoteId;
  final String? activePenSlotId;
  final int? windowX;
  final int? windowY;
  final int? windowWidth;
  final int? windowHeight;
  final bool? windowMaximized;
  final DateTime lastUpdated;

  const AppSessionData({
    this.lastActiveNoteId,
    this.lastActiveNotePath,
    this.activeScreen = 'home',
    this.openTabNoteIds = const [],
    this.openTabNotePaths = const [],
    this.selectedTabNoteId,
    this.activePenSlotId,
    this.windowX,
    this.windowY,
    this.windowWidth,
    this.windowHeight,
    this.windowMaximized,
    required this.lastUpdated,
  });

  Map<String, dynamic> toJson() => {
    'lastActiveNoteId': lastActiveNoteId,
    'lastActiveNotePath': lastActiveNotePath,
    'activeScreen': activeScreen,
    'openTabNoteIds': openTabNoteIds,
    'openTabNotePaths': openTabNotePaths,
    'selectedTabNoteId': selectedTabNoteId,
    'activePenSlotId': activePenSlotId,
    if (windowX != null) 'windowX': windowX,
    if (windowY != null) 'windowY': windowY,
    if (windowWidth != null) 'windowWidth': windowWidth,
    if (windowHeight != null) 'windowHeight': windowHeight,
    if (windowMaximized != null) 'windowMaximized': windowMaximized,
    'lastUpdated': lastUpdated.toIso8601String(),
  };

  factory AppSessionData.fromJson(Map<String, dynamic> json) {
    return AppSessionData(
      lastActiveNoteId: json['lastActiveNoteId'] as String?,
      lastActiveNotePath: json['lastActiveNotePath'] as String?,
      activeScreen: json['activeScreen'] as String? ?? 'home',
      openTabNoteIds: (json['openTabNoteIds'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      openTabNotePaths: (json['openTabNotePaths'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      selectedTabNoteId: json['selectedTabNoteId'] as String?,
      activePenSlotId: json['activePenSlotId'] as String?,
      windowX: (json['windowX'] as num?)?.toInt(),
      windowY: (json['windowY'] as num?)?.toInt(),
      windowWidth: (json['windowWidth'] as num?)?.toInt(),
      windowHeight: (json['windowHeight'] as num?)?.toInt(),
      windowMaximized: json['windowMaximized'] as bool?,
      lastUpdated: json['lastUpdated'] != null
          ? (DateTime.tryParse(json['lastUpdated'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

/// Serviço Singleton responsável pela persistência de sessão contínua (abas, última nota, telas)
class AppSessionService extends ChangeNotifier {
  static final AppSessionService instance = AppSessionService._internal();
  AppSessionService._internal();

  static const String _sessionFileName = '.session.json';
  AppSessionData? _currentSession;
  AppSessionData? get currentSession => _currentSession;
  Future<void> _saveQueue = Future<void>.value();

  Future<File> _getSessionFile() async {
    try {
      final base = WorkspaceStorageService.instance.workspacePath.isNotEmpty
          ? WorkspaceStorageService.instance.workspacePath
          : await WorkspaceStorageService.getDefaultWorkspacePath();
      final dir = Directory(base);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final sep = Platform.isWindows ? '\\' : '/';
      return File('$base$sep$_sessionFileName');
    } catch (_) {
      try {
        final dir = await getApplicationDocumentsDirectory();
        return File('${dir.path}/$_sessionFileName');
      } catch (_) {
        return File(_sessionFileName);
      }
    }
  }

  /// Carrega os dados da última sessão do disco
  Future<AppSessionData?> loadSession() async {
    try {
      final file = await _getSessionFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final json = jsonDecode(content) as Map<String, dynamic>;
          _currentSession = AppSessionData.fromJson(json);
          notifyListeners();
          return _currentSession;
        }
      }
    } catch (e) {
      debugPrint('[AppSessionService] Erro ao carregar sessão: $e');
    }
    return null;
  }

  /// Salva as informações da sessão de forma não-bloqueante
  Future<void> saveSession({
    String? lastActiveNoteId,
    String? lastActiveNotePath,
    String? activeScreen,
    List<String>? openTabNoteIds,
    List<String>? openTabNotePaths,
    String? selectedTabNoteId,
    String? activePenSlotId,
    int? windowX,
    int? windowY,
    int? windowWidth,
    int? windowHeight,
    bool? windowMaximized,
  }) async {
    final updated = AppSessionData(
      lastActiveNoteId: lastActiveNoteId ?? _currentSession?.lastActiveNoteId,
      lastActiveNotePath: lastActiveNotePath ?? _currentSession?.lastActiveNotePath,
      activeScreen: activeScreen ?? _currentSession?.activeScreen ?? 'home',
      openTabNoteIds: openTabNoteIds ?? _currentSession?.openTabNoteIds ?? const [],
      openTabNotePaths: openTabNotePaths ?? _currentSession?.openTabNotePaths ?? const [],
      selectedTabNoteId: selectedTabNoteId ?? _currentSession?.selectedTabNoteId,
      activePenSlotId: activePenSlotId ?? _currentSession?.activePenSlotId,
      windowX: windowX ?? _currentSession?.windowX,
      windowY: windowY ?? _currentSession?.windowY,
      windowWidth: windowWidth ?? _currentSession?.windowWidth,
      windowHeight: windowHeight ?? _currentSession?.windowHeight,
      windowMaximized: windowMaximized ?? _currentSession?.windowMaximized,
      lastUpdated: DateTime.now(),
    );

    _currentSession = updated;
    notifyListeners();

    final content = const JsonEncoder.withIndent('  ').convert(updated.toJson());
    _saveQueue = _saveQueue.catchError((_) {}).then((_) async {
      try {
        final file = await _getSessionFile();
        final tmpFile = File('${file.path}.tmp');
        await tmpFile.writeAsString(content, flush: true);
        if (await tmpFile.exists()) {
          try {
            await tmpFile.rename(file.path);
          } on FileSystemException {
            await tmpFile.copy(file.path);
            try {
              await tmpFile.delete();
            } catch (_) {}
          }
        }
      } catch (e) {
        debugPrint('[AppSessionService] Erro ao salvar sessão: $e');
      }
    });
    return _saveQueue;
  }

  /// Persiste as dimensões e posição da janela do Windows
  Future<void> saveWindowBounds(Map<String, dynamic> bounds) async {
    await saveSession(
      windowX: (bounds['x'] as num?)?.toInt(),
      windowY: (bounds['y'] as num?)?.toInt(),
      windowWidth: (bounds['width'] as num?)?.toInt(),
      windowHeight: (bounds['height'] as num?)?.toInt(),
      windowMaximized: bounds['maximized'] as bool?,
    );
  }
}

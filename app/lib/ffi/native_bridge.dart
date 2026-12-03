import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math';
import 'dart:ui' show Offset;
import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import '../widgets/ink_models.dart';


// Definições de tipos C-ABI
typedef ConnotesCreateDocumentNative = ffi.Pointer<Utf8> Function();
typedef ConnotesCreateDocumentDart = ffi.Pointer<Utf8> Function();

typedef ConnotesDestroyDocumentNative = ffi.Void Function(ffi.Pointer<Utf8> docId);
typedef ConnotesDestroyDocumentDart = void Function(ffi.Pointer<Utf8> docId);

final class NativeStrokePoint extends ffi.Struct {
  @ffi.Float()
  external double x;

  @ffi.Float()
  external double y;

  @ffi.Float()
  external double pressure;

  @ffi.Uint64()
  external int timestamp;
}

typedef ConnotesAddStrokeNative = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8> docId,
  ffi.Pointer<NativeStrokePoint> points,
  ffi.Size count,
  ffi.Float r,
  ffi.Float g,
  ffi.Float b,
  ffi.Float a,
  ffi.Float strokeWidth,
);
typedef ConnotesAddStrokeDart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8> docId,
  ffi.Pointer<NativeStrokePoint> points,
  int count,
  double r,
  double g,
  double b,
  double a,
  double strokeWidth,
);

typedef ConnotesDuplicateStrokesNative = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8> docId,
  ffi.Pointer<Utf8> idsJson,
  ffi.Float dx,
  ffi.Float dy,
);
typedef ConnotesDuplicateStrokesDart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8> docId,
  ffi.Pointer<Utf8> idsJson,
  double dx,
  double dy,
);

typedef ConnotesUndoNative = ffi.Bool Function(ffi.Pointer<Utf8> docId);
typedef ConnotesUndoDart = bool Function(ffi.Pointer<Utf8> docId);

typedef ConnotesRedoNative = ffi.Bool Function(ffi.Pointer<Utf8> docId);
typedef ConnotesRedoDart = bool Function(ffi.Pointer<Utf8> docId);

typedef ConnotesFreeStringNative = ffi.Void Function(ffi.Pointer<Utf8> ptr);
typedef ConnotesFreeStringDart = void Function(ffi.Pointer<Utf8> ptr);

// connotes_sync: Typedefs C-ABI
typedef ConnotesSyncInitDeviceNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> deviceName);
typedef ConnotesSyncInitDeviceDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> deviceName);

typedef ConnotesSyncCreateFamilyNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> deviceName);
typedef ConnotesSyncCreateFamilyDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> deviceName);

typedef ConnotesSyncDerivePinKeyNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> pin, ffi.Pointer<Utf8> salt);
typedef ConnotesSyncDerivePinKeyDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> pin, ffi.Pointer<Utf8> salt);

typedef ConnotesSyncSealPacketNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> familyKeyHex, ffi.Pointer<Utf8> plaintext);
typedef ConnotesSyncSealPacketDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> familyKeyHex, ffi.Pointer<Utf8> plaintext);

typedef ConnotesSyncOpenPacketNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> familyKeyHex, ffi.Pointer<Utf8> sealedHex);
typedef ConnotesSyncOpenPacketDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> familyKeyHex, ffi.Pointer<Utf8> sealedHex);

typedef ConnotesSyncDeriveChannelNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> familyKeyHex, ffi.Pointer<Utf8> dateUtc);
typedef ConnotesSyncDeriveChannelDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> familyKeyHex, ffi.Pointer<Utf8> dateUtc);

typedef ConnotesSyncDeriveBeaconNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> familyKeyHex, ffi.Uint64 hourTimestamp);
typedef ConnotesSyncDeriveBeaconDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> familyKeyHex, int hourTimestamp);

typedef ConnotesSyncNostrSignEventNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> seedHex, ffi.Pointer<Utf8> eventIdHex);
typedef ConnotesSyncNostrSignEventDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> seedHex, ffi.Pointer<Utf8> eventIdHex);

typedef ConnotesSyncSliceBlobNative = ffi.Pointer<Utf8> Function(ffi.Pointer<ffi.Uint8> bytes, ffi.Size len);
typedef ConnotesSyncSliceBlobDart = ffi.Pointer<Utf8> Function(ffi.Pointer<ffi.Uint8> bytes, int len);

typedef ConnotesCasSolveNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> requestJson);
typedef ConnotesCasSolveDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> requestJson);

typedef ConnotesHwrRecognizeStrokesNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> requestJson);
typedef ConnotesHwrRecognizeStrokesDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8> requestJson);

final class StylusNativeStateFfi extends ffi.Struct {
  @ffi.Bool()
  external bool is_contact;
  
  @ffi.Bool()
  external bool is_barrel_primary_pressed;
  
  @ffi.Bool()
  external bool is_barrel_secondary_pressed;
  
  @ffi.Bool()
  external bool is_inverted_eraser;
  
  @ffi.Float()
  external double pressure;
  
  @ffi.Int32()
  external int tilt_x;
  
  @ffi.Int32()
  external int tilt_y;
  
  @ffi.Uint32()
  external int button_count;
}

typedef ConnotesGetStylusStateNative = ffi.Pointer<StylusNativeStateFfi> Function();
typedef ConnotesGetStylusStateDart = ffi.Pointer<StylusNativeStateFfi> Function();

typedef ConnotesQueryStylusCapsNative = ffi.Uint32 Function();
typedef ConnotesQueryStylusCapsDart = int Function();

typedef ConnotesHwrHasWindowsInkNative = ffi.Int32 Function();
typedef ConnotesHwrHasWindowsInkDart = int Function();

typedef ConnotesHwrInitZinniaModelNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Uint8> data,
  ffi.Size len,
);
typedef ConnotesHwrInitZinniaModelDart = int Function(
  ffi.Pointer<ffi.Uint8> data,
  int len,
);

typedef ConnotesHwrRecognizeTableCellNative = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8> requestJsonPtr,
);
typedef ConnotesHwrRecognizeTableCellDart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8> requestJsonPtr,
);

/// Ponte FFI de alta performance para comunicação direta com o motor nativo `connotes_core`.
class ConnotesNativeBridge {
  static ConnotesNativeBridge? _instance;
  static ConnotesNativeBridge get instance => _instance ??= ConnotesNativeBridge._();

  late final ffi.DynamicLibrary _dylib;
  late final ffi.DynamicLibrary _processLib;
  bool _isAvailable = false;
  bool get isAvailable => _isAvailable;
  bool get isSyncSymbolsAvailable => _syncInitDevice != null || !_isAvailable;
  bool get isCasSymbolsAvailable => _casSolve != null;

  late final ConnotesCreateDocumentDart _createDocument;
  late final ConnotesDestroyDocumentDart _destroyDocument;
  late final ConnotesAddStrokeDart _addStroke;
  late final ConnotesDuplicateStrokesDart _duplicateStrokes;
  late final ConnotesUndoDart _undo;
  late final ConnotesRedoDart _redo;
  late final ConnotesFreeStringDart _freeString;

  ConnotesGetStylusStateDart? _getStylusState;
  ConnotesQueryStylusCapsDart? _queryStylusCaps;

  ConnotesSyncInitDeviceDart? _syncInitDevice;
  ConnotesSyncCreateFamilyDart? _syncCreateFamily;
  ConnotesSyncDerivePinKeyDart? _syncDerivePinKey;
  ConnotesSyncSealPacketDart? _syncSealPacket;
  ConnotesSyncOpenPacketDart? _syncOpenPacket;
  ConnotesSyncDeriveChannelDart? _syncDeriveChannel;
  ConnotesSyncDeriveBeaconDart? _syncDeriveBeacon;
  ConnotesSyncSliceBlobDart? _syncSliceBlob;
  ConnotesSyncNostrSignEventDart? _syncNostrSignEvent;
  ConnotesCasSolveDart? _casSolve;
  ConnotesHwrRecognizeStrokesDart? _hwrRecognizeStrokes;
  ConnotesHwrHasWindowsInkDart? _hwrHasWindowsInk;
  ConnotesHwrInitZinniaModelDart? _hwrInitZinniaModel;
  ConnotesHwrRecognizeTableCellDart? _hwrRecognizeTableCell;

  ffi.Pointer<NativeStrokePoint> _scratchPointsPtr = ffi.nullptr;
  int _scratchPointsCapacity = 0;

  ffi.Pointer<NativeStrokePoint> _ensureScratchPointsCapacity(int count) {
    if (_scratchPointsCapacity < count) {
      if (_scratchPointsPtr != ffi.nullptr) {
        calloc.free(_scratchPointsPtr);
      }
      final nextCap = count < 256 ? 256 : count;
      _scratchPointsPtr = calloc<NativeStrokePoint>(nextCap);
      _scratchPointsCapacity = nextCap;
    }
    return _scratchPointsPtr;
  }

  ConnotesNativeBridge._() {
    _init();
  }

  void _init() {
    try {
      if (Platform.isWindows) {
        final exeDir = File(Platform.resolvedExecutable).parent.path;
        final onnxCandidates = <String>[
          '$exeDir\\onnxruntime.dll',
          if (kDebugMode) ...[
            '../connotes_core/target/release/onnxruntime.dll',
            '../connotes_core/target/debug/onnxruntime.dll',
            'connotes_core/target/release/onnxruntime.dll',
            'connotes_core/target/debug/onnxruntime.dll',
          ],
        ];
        for (final onnxCand in onnxCandidates) {
          if (File(onnxCand).existsSync()) {
            try {
              ffi.DynamicLibrary.open(File(onnxCand).absolute.path);
              break;
            } catch (_) {}
          }
        }

        final candidates = <String>[
          // Prioridade 1: Buscar diretamente a DLL compilada pelo cargo target/release
          '$exeDir\\..\\..\\..\\..\\..\\..\\connotes_core\\target\\release\\connotes_core.dll',
          '../connotes_core/target/release/connotes_core.dll',
          'connotes_core/target/release/connotes_core.dll',
          // Prioridade 2: Cargo debug
          '$exeDir\\..\\..\\..\\..\\..\\..\\connotes_core\\target\\debug\\connotes_core.dll',
          '../connotes_core/target/debug/connotes_core.dll',
          'connotes_core/target/debug/connotes_core.dll',
          // Prioridade 3: Pasta do próprio executável (onde o CMake copia)
          '$exeDir\\connotes_core.dll',
        ];
        ffi.DynamicLibrary? loadedLib;
        for (final cand in candidates) {
          final file = File(cand);
          if (file.existsSync()) {
            try {
              final lib = ffi.DynamicLibrary.open(file.absolute.path);
              // Prioriza DLL que ja contem simbolos do CAS + Sync
              bool hasLatestSymbols = false;
              try {
                lib.lookup<ffi.NativeFunction<ConnotesCasSolveNative>>('connotes_cas_solve');
                hasLatestSymbols = true;
              } catch (_) {
                try {
                  lib.lookup<ffi.NativeFunction<ConnotesSyncInitDeviceNative>>('connotes_sync_init_device');
                  loadedLib ??= lib;
                } catch (_) {
                  loadedLib ??= lib;
                }
              }
              if (hasLatestSymbols) {
                loadedLib = lib;
                debugPrint('[ConnotesNativeBridge] DLL completa (CAS + Sync) carregada de: ${file.absolute.path}');
                // Se a dll de exeDir estiver desatualizada, copia por cima para persistir
                final exeDll = File('$exeDir\\connotes_core.dll');
                if (exeDll.existsSync() && file.absolute.path.toLowerCase() != exeDll.absolute.path.toLowerCase()) {
                  try {
                    file.copySync(exeDll.path);
                    debugPrint('[ConnotesNativeBridge] DLL do executável atualizada automaticamente.');
                  } catch (_) {}
                }
                break;
              }
            } catch (_) {}
          }
        }
        _dylib = loadedLib ?? ffi.DynamicLibrary.open('$exeDir\\connotes_core.dll');
        _processLib = ffi.DynamicLibrary.process();
      } else if (Platform.isAndroid) {
        try {
          _dylib = ffi.DynamicLibrary.open('libconnotes_core.so');
          _processLib = ffi.DynamicLibrary.process();
        } catch (_) {
          debugPrint('[ConnotesNativeBridge] libconnotes_core.so não encontrado no Android. Operando em modo Dart puro.');
          _isAvailable = false;
          return;
        }
      } else if (Platform.isMacOS) {
        _dylib = ffi.DynamicLibrary.open('libconnotes_core.dylib');
        _processLib = ffi.DynamicLibrary.process();
      } else {
        _dylib = ffi.DynamicLibrary.process();
        _processLib = _dylib;
      }

      _createDocument = _dylib
          .lookup<ffi.NativeFunction<ConnotesCreateDocumentNative>>('connotes_create_document')
          .asFunction();

      _destroyDocument = _dylib
          .lookup<ffi.NativeFunction<ConnotesDestroyDocumentNative>>('connotes_destroy_document')
          .asFunction();

      _addStroke = _dylib
          .lookup<ffi.NativeFunction<ConnotesAddStrokeNative>>('connotes_add_stroke')
          .asFunction();

      _duplicateStrokes = _dylib
          .lookup<ffi.NativeFunction<ConnotesDuplicateStrokesNative>>('connotes_duplicate_strokes')
          .asFunction();

      _undo = _dylib
          .lookup<ffi.NativeFunction<ConnotesUndoNative>>('connotes_undo')
          .asFunction();

      _redo = _dylib
          .lookup<ffi.NativeFunction<ConnotesRedoNative>>('connotes_redo')
          .asFunction();

      _freeString = _dylib
          .lookup<ffi.NativeFunction<ConnotesFreeStringNative>>('connotes_free_string')
          .asFunction();

      try {
        if (Platform.isWindows) {
          _getStylusState = _processLib
              .lookup<ffi.NativeFunction<ConnotesGetStylusStateNative>>('getStylusRealtimeState')
              .asFunction();
          _queryStylusCaps = _processLib
              .lookup<ffi.NativeFunction<ConnotesQueryStylusCapsNative>>('connotes_query_stylus_caps')
              .asFunction();
        }
      } catch (e) {
        // Ignora caso não esteja rodando nativo no Windows ou se símbolos não exportados.
      }

      try {
        _syncInitDevice = _dylib
            .lookup<ffi.NativeFunction<ConnotesSyncInitDeviceNative>>('connotes_sync_init_device')
            .asFunction();
        _syncCreateFamily = _dylib
            .lookup<ffi.NativeFunction<ConnotesSyncCreateFamilyNative>>('connotes_sync_create_family')
            .asFunction();
        _syncDerivePinKey = _dylib
            .lookup<ffi.NativeFunction<ConnotesSyncDerivePinKeyNative>>('connotes_sync_derive_pin_key')
            .asFunction();
        _syncSealPacket = _dylib
            .lookup<ffi.NativeFunction<ConnotesSyncSealPacketNative>>('connotes_sync_seal_packet')
            .asFunction();
        _syncOpenPacket = _dylib
            .lookup<ffi.NativeFunction<ConnotesSyncOpenPacketNative>>('connotes_sync_open_packet')
            .asFunction();
        _syncDeriveChannel = _dylib
            .lookup<ffi.NativeFunction<ConnotesSyncDeriveChannelNative>>('connotes_sync_derive_channel')
            .asFunction();
        _syncDeriveBeacon = _dylib
            .lookup<ffi.NativeFunction<ConnotesSyncDeriveBeaconNative>>('connotes_sync_derive_beacon')
            .asFunction();
        _syncSliceBlob = _dylib
            .lookup<ffi.NativeFunction<ConnotesSyncSliceBlobNative>>('connotes_sync_slice_blob')
            .asFunction();
        _syncNostrSignEvent = _dylib
            .lookup<ffi.NativeFunction<ConnotesSyncNostrSignEventNative>>('connotes_sync_nostr_sign_event')
            .asFunction();
      } catch (e) {
        debugPrint('[ConnotesNativeBridge] Sync C-ABI symbols lookup: $e');
      }

      try {
        _casSolve = _dylib
            .lookup<ffi.NativeFunction<ConnotesCasSolveNative>>('connotes_cas_solve')
            .asFunction();
        _hwrRecognizeStrokes = _dylib
            .lookup<ffi.NativeFunction<ConnotesHwrRecognizeStrokesNative>>('connotes_hwr_recognize_strokes')
            .asFunction();
      } catch (e) {
        debugPrint('[ConnotesNativeBridge] CAS/HWR C-ABI symbols lookup: $e');
      }

      try {
        _hwrHasWindowsInk = _dylib
            .lookup<ffi.NativeFunction<ConnotesHwrHasWindowsInkNative>>('connotes_hwr_has_windows_ink')
            .asFunction();
        _hwrInitZinniaModel = _dylib
            .lookup<ffi.NativeFunction<ConnotesHwrInitZinniaModelNative>>('connotes_hwr_init_zinnia_model')
            .asFunction();
        _hwrRecognizeTableCell = _dylib
            .lookup<ffi.NativeFunction<ConnotesHwrRecognizeTableCellNative>>('connotes_hwr_recognize_table_cell')
            .asFunction();
      } catch (e) {
        debugPrint('[ConnotesNativeBridge] Table HWR symbols lookup: $e');
      }

      _isAvailable = true;
    } catch (e) {
      debugPrint('[ConnotesNativeBridge] Falha ao carregar motor Rust: $e');
      _isAvailable = false;
    }
  }

  String? createDocument() {
    if (!_isAvailable) return null;
    final ptr = _createDocument();
    if (ptr == ffi.nullptr) return null;
    try {
      return ptr.toDartString();
    } finally {
      _freeString(ptr);
    }
  }

  String? addStroke(String docId, List<dynamic> points, {required double r, required double g, required double b, required double a, required double strokeWidth}) {
    if (!_isAvailable || points.isEmpty) return null;
    final docIdPtr = docId.toNativeUtf8();
    final pointsPtr = _ensureScratchPointsCapacity(points.length);
    ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
    try {
      int validCount = 0;
      if (points is List<StrokePoint>) {
        for (int i = 0; i < points.length; i++) {
          final p = points[i];
          final dx = p.point.dx;
          final dy = p.point.dy;
          if (!dx.isFinite || !dy.isFinite) continue;
          final rawPressure = p.pressure;
          final slot = pointsPtr[validCount];
          slot.x = dx;
          slot.y = dy;
          slot.pressure = rawPressure.isFinite ? rawPressure.clamp(0.0, 1.0) : 0.5;
          slot.timestamp = 0;
          validCount++;
        }
      } else {
        for (int i = 0; i < points.length; i++) {
          final p = points[i];
          final dx = (p.point.dx as num).toDouble();
          final dy = (p.point.dy as num).toDouble();
          if (!dx.isFinite || !dy.isFinite) continue;
          final rawPressure = (p.pressure as num).toDouble();
          final slot = pointsPtr[validCount];
          slot.x = dx;
          slot.y = dy;
          slot.pressure = rawPressure.isFinite ? rawPressure.clamp(0.0, 1.0) : 0.5;
          slot.timestamp = 0;
          validCount++;
        }
      }

      if (validCount == 0) return null;
      resultPtr = _addStroke(docIdPtr, pointsPtr, validCount, r, g, b, a, strokeWidth);
      if (resultPtr == ffi.nullptr) return null;
      return resultPtr.toDartString();
    } finally {
      calloc.free(docIdPtr);
      if (resultPtr != ffi.nullptr) {
        _freeString(resultPtr);
      }
    }
  }

  void destroyDocument(String docId) {
    if (!_isAvailable) return;
    final docIdPtr = docId.toNativeUtf8();
    try {
      _destroyDocument(docIdPtr);
    } finally {
      calloc.free(docIdPtr);
    }
  }

  List<String> duplicateStrokes(String docId, List<String> ids, double dx, double dy) {
    if (!_isAvailable) return [];
    final docIdPtr = docId.toNativeUtf8();
    final idsJsonPtr = jsonEncode(ids).toNativeUtf8();
    ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
    try {
      resultPtr = _duplicateStrokes(docIdPtr, idsJsonPtr, dx, dy);
      if (resultPtr == ffi.nullptr) return [];
      final jsonStr = resultPtr.toDartString();
      final list = jsonDecode(jsonStr) as List<dynamic>;
      return list.cast<String>();
    } catch (_) {
      return [];
    } finally {
      calloc.free(docIdPtr);
      calloc.free(idsJsonPtr);
      if (resultPtr != ffi.nullptr) {
        _freeString(resultPtr);
      }
    }
  }

  bool undo(String docId) {
    if (!_isAvailable) return false;
    final docIdPtr = docId.toNativeUtf8();
    try {
      return _undo(docIdPtr);
    } finally {
      calloc.free(docIdPtr);
    }
  }

  bool redo(String docId) {
    if (!_isAvailable) return false;
    final docIdPtr = docId.toNativeUtf8();
    try {
      return _redo(docIdPtr);
    } finally {
      calloc.free(docIdPtr);
    }
  }

  /// Recupera o estado em tempo real da caneta via Win32.
  StylusNativeStateFfi? getStylusRealtimeState() {
    if (_getStylusState != null) {
      final ptr = _getStylusState!();
      if (ptr != ffi.nullptr) {
        return ptr.ref;
      }
    }
    return null;
  }

  /// Retorna as capacidades (ex: contagem de botões laterais detectados via HID).
  int getConnectedStylusCapabilities() {
    if (_queryStylusCaps != null) {
      return _queryStylusCaps!();
    }
    return 2; // Padrão
  }

  // ==========================================================================
  // connotes_sync: Métodos de Sincronização Descentralizada
  // ==========================================================================

  Map<String, dynamic>? syncInitDevice(String deviceName) {
    if (_syncInitDevice == null) {
      final rand = Random.secure();
      final idBytes = List<int>.generate(16, (_) => rand.nextInt(256));
      final idHex = idBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final pubBytes = List<int>.generate(32, (_) => rand.nextInt(256));
      final pubHex = pubBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      return {
        'device_id': idHex,
        'device_name': deviceName,
        'public_key_hex': pubHex,
      };
    }
    final namePtr = deviceName.toNativeUtf8();
    ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
    try {
      resultPtr = _syncInitDevice!(namePtr);
      if (resultPtr == ffi.nullptr) return null;
      return jsonDecode(resultPtr.toDartString()) as Map<String, dynamic>?;
    } catch (e) {
      debugPrint('[syncInitDevice] Erro: $e');
      return null;
    } finally {
      calloc.free(namePtr);
      if (resultPtr != ffi.nullptr) _freeString(resultPtr);
    }
  }

  Map<String, dynamic>? syncCreateFamily(String deviceName) {
    if (_syncCreateFamily == null) {
      final rand = Random.secure();
      final famKeyBytes = List<int>.generate(32, (_) => rand.nextInt(256));
      final famKeyHex = famKeyBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final devIdBytes = List<int>.generate(16, (_) => rand.nextInt(256));
      final devIdHex = devIdBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      return {
        'family_id': 'swarm_${devIdHex.substring(0, 8)}',
        'family_secret_key_hex': famKeyHex,
        'family_epoch': 1,
        'members': [
          {
            'device_id': devIdHex,
            'device_name': deviceName,
            'joined_at_epoch': 1,
            'device_type': Platform.isAndroid ? 'smartphone' : (Platform.isWindows ? 'desktop' : 'laptop'),
          }
        ],
      };
    }
    final namePtr = deviceName.toNativeUtf8();
    ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
    try {
      resultPtr = _syncCreateFamily!(namePtr);
      if (resultPtr == ffi.nullptr) return null;
      return jsonDecode(resultPtr.toDartString()) as Map<String, dynamic>?;
    } catch (e) {
      debugPrint('[syncCreateFamily] Erro: $e');
      return null;
    } finally {
      calloc.free(namePtr);
      if (resultPtr != ffi.nullptr) _freeString(resultPtr);
    }
  }

  String? syncDerivePinKey(String pin, String salt) {
    if (_syncDerivePinKey == null) {
      final hmac = Hmac(sha256, utf8.encode(salt));
      return hmac.convert(utf8.encode('pin-$pin')).toString();
    }
    final pinPtr = pin.toNativeUtf8();
    final saltPtr = salt.toNativeUtf8();
    ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
    try {
      resultPtr = _syncDerivePinKey!(pinPtr, saltPtr);
      if (resultPtr == ffi.nullptr) return null;
      return resultPtr.toDartString();
    } catch (e) {
      debugPrint('[syncDerivePinKey] Erro: $e');
      return null;
    } finally {
      calloc.free(pinPtr);
      calloc.free(saltPtr);
      if (resultPtr != ffi.nullptr) _freeString(resultPtr);
    }
  }

  static List<int> _hexDecode(String hex) {
    final clean = hex.replaceAll(' ', '');
    final bytes = <int>[];
    for (int i = 0; i < clean.length; i += 2) {
      if (i + 1 < clean.length) {
        bytes.add(int.parse(clean.substring(i, i + 2), radix: 16));
      }
    }
    return bytes;
  }

  String? syncSealPacket(String familyKeyHex, String plaintextJson) {
    if (_syncSealPacket != null) {
      final keyPtr = familyKeyHex.toNativeUtf8();
      final plaintextPtr = plaintextJson.toNativeUtf8();
      ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
      try {
        resultPtr = _syncSealPacket!(keyPtr, plaintextPtr);
        if (resultPtr != ffi.nullptr) {
          return resultPtr.toDartString();
        }
      } catch (e) {
        debugPrint('[syncSealPacket] Erro FFI: $e');
      } finally {
        calloc.free(keyPtr);
        calloc.free(plaintextPtr);
        if (resultPtr != ffi.nullptr) _freeString(resultPtr);
      }
    }

    try {
      // Fallback puro Dart: Cifra de fluxo derivada da chave da família + HMAC-SHA256 (Envelope CN1 autenticado e protegido)
      final keyBytes = _hexDecode(familyKeyHex);
      final derivedKey = keyBytes.isNotEmpty ? keyBytes : utf8.encode(familyKeyHex);
      final rawBytes = utf8.encode(plaintextJson);
      final rand = Random.secure();
      final nonce = List<int>.generate(12, (_) => rand.nextInt(256));

      // Deriva stream de cifras usando HMAC-SHA256 em blocos tipo counter
      final cipherBytes = <int>[];
      for (int i = 0; i < rawBytes.length; i += 32) {
        final counter = ByteData(4)..setUint32(0, i ~/ 32, Endian.big);
        final blockKey = Hmac(sha256, derivedKey).convert([...nonce, ...counter.buffer.asUint8List()]).bytes;
        final chunkSize = (i + 32 <= rawBytes.length) ? 32 : rawBytes.length - i;
        for (int j = 0; j < chunkSize; j++) {
          cipherBytes.add(rawBytes[i + j] ^ blockKey[j]);
        }
      }

      final payload = <int>[...nonce, ...cipherBytes];
      final base64Payload = base64Encode(payload);
      final hmac = Hmac(sha256, derivedKey);
      final sig = hmac.convert(utf8.encode(base64Payload)).toString();
      return 'CN1:$sig:$base64Payload';
    } catch (e) {
      debugPrint('[syncSealPacket] Erro: $e');
      return null;
    }
  }

  String? syncOpenPacket(String familyKeyHex, String sealedHex) {
    if (sealedHex.startsWith('CN1:')) {
      final parts = sealedHex.substring(4).split(':');
      if (parts.length != 2) return null;
      final sig = parts[0];
      final base64Payload = parts[1];
      final keyBytes = _hexDecode(familyKeyHex);
      final derivedKey = keyBytes.isNotEmpty ? keyBytes : utf8.encode(familyKeyHex);
      final hmac = Hmac(sha256, derivedKey);
      final expectedSig = hmac.convert(utf8.encode(base64Payload)).toString();
      if (sig != expectedSig) return null;
      try {
        final decodedBytes = base64Decode(base64Payload);
        if (decodedBytes.length >= 12) {
          // Tenta decifrar com a stream cipher
          final nonce = decodedBytes.sublist(0, 12);
          final cipherBytes = decodedBytes.sublist(12);
          final plainBytes = <int>[];
          for (int i = 0; i < cipherBytes.length; i += 32) {
            final counter = ByteData(4)..setUint32(0, i ~/ 32, Endian.big);
            final blockKey = Hmac(sha256, derivedKey).convert([...nonce, ...counter.buffer.asUint8List()]).bytes;
            final chunkSize = (i + 32 <= cipherBytes.length) ? 32 : cipherBytes.length - i;
            for (int j = 0; j < chunkSize; j++) {
              plainBytes.add(cipherBytes[i + j] ^ blockKey[j]);
            }
          }
          try {
            return utf8.decode(plainBytes);
          } catch (_) {}
        }
        return utf8.decode(decodedBytes);
      } catch (_) {
        return null;
      }
    }

    if (sealedHex.contains(':')) {
      final parts = sealedHex.split(':');
      if (parts.length == 2) {
        final sig = parts[0];
        final base64Payload = parts[1];
        final keyBytes = _hexDecode(familyKeyHex);
        final derivedKey = keyBytes.isNotEmpty ? keyBytes : utf8.encode(familyKeyHex);
        final hmac = Hmac(sha256, derivedKey);
        final expectedSig = hmac.convert(utf8.encode(base64Payload)).toString();
        if (sig == expectedSig) {
          try {
            final decodedBytes = base64Decode(base64Payload);
            if (decodedBytes.length >= 12) {
              final nonce = decodedBytes.sublist(0, 12);
              final cipherBytes = decodedBytes.sublist(12);
              final plainBytes = <int>[];
              for (int i = 0; i < cipherBytes.length; i += 32) {
                final counter = ByteData(4)..setUint32(0, i ~/ 32, Endian.big);
                final blockKey = Hmac(sha256, derivedKey).convert([...nonce, ...counter.buffer.asUint8List()]).bytes;
                final chunkSize = (i + 32 <= cipherBytes.length) ? 32 : cipherBytes.length - i;
                for (int j = 0; j < chunkSize; j++) {
                  plainBytes.add(cipherBytes[i + j] ^ blockKey[j]);
                }
              }
              try {
                return utf8.decode(plainBytes);
              } catch (_) {}
            }
            return utf8.decode(decodedBytes);
          } catch (_) {
            return null;
          }
        }
      }
    }

    if (_syncOpenPacket != null) {
      final keyPtr = familyKeyHex.toNativeUtf8();
      final sealedPtr = sealedHex.toNativeUtf8();
      ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
      try {
        resultPtr = _syncOpenPacket!(keyPtr, sealedPtr);
        if (resultPtr == ffi.nullptr) return null;
        return resultPtr.toDartString();
      } catch (e) {
        debugPrint('[syncOpenPacket] Erro FFI: $e');
        return null;
      } finally {
        calloc.free(keyPtr);
        calloc.free(sealedPtr);
        if (resultPtr != ffi.nullptr) _freeString(resultPtr);
      }
    }

    return null;
  }

  String? syncDeriveChannel(String familyKeyHex, String dateUtc) {
    final keyBytes = _hexDecode(familyKeyHex);
    final hmac = Hmac(sha256, keyBytes.isNotEmpty ? keyBytes : utf8.encode(familyKeyHex));
    final input = <int>[
      ...utf8.encode('connotes-nostr-v1:'),
      ...utf8.encode(dateUtc),
    ];
    return hmac.convert(input).toString();
  }

  String? syncDeriveBeacon(String familyKeyHex, int hourTimestamp) {
    final keyBytes = _hexDecode(familyKeyHex);
    final hmac = Hmac(sha256, keyBytes.isNotEmpty ? keyBytes : utf8.encode(familyKeyHex));
    final tsBytes = ByteData(8)..setUint64(0, hourTimestamp, Endian.big);
    final input = <int>[
      ...utf8.encode('connotes-lan-beacon-v1:'),
      ...tsBytes.buffer.asUint8List(),
    ];
    return hmac.convert(input).toString();
  }

  Map<String, dynamic>? syncSliceBlob(Uint8List bytes) {
    if (_syncSliceBlob == null || bytes.isEmpty) {
      final hash = sha256.convert(bytes).toString();
      return {
        'hash': hash,
        'size': bytes.length,
        'chunk_count': 1,
        'mime_type': 'application/octet-stream',
      };
    }
    ffi.Pointer<ffi.Uint8>? buffer;
    ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
    try {
      buffer = calloc<ffi.Uint8>(bytes.length);
      final byteList = buffer.asTypedList(bytes.length);
      byteList.setAll(0, bytes);

      resultPtr = _syncSliceBlob!(buffer, bytes.length);
      if (resultPtr == ffi.nullptr) return null;
      return jsonDecode(resultPtr.toDartString()) as Map<String, dynamic>?;
    } catch (e) {
      debugPrint('[syncSliceBlob] Erro: $e');
      return null;
    } finally {
      if (buffer != null) calloc.free(buffer);
      if (resultPtr != ffi.nullptr) _freeString(resultPtr);
    }
  }

  Map<String, String>? syncNostrSignEvent(String seedHex, String eventIdHex) {
    if (_syncNostrSignEvent == null) return null;
    final seedPtr = seedHex.toNativeUtf8();
    final evIdPtr = eventIdHex.toNativeUtf8();
    ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
    try {
      resultPtr = _syncNostrSignEvent!(seedPtr, evIdPtr);
      if (resultPtr == ffi.nullptr) return null;
      final json = jsonDecode(resultPtr.toDartString()) as Map<String, dynamic>;
      return {
        'pubkey': json['pubkey'] as String,
        'sig': json['sig'] as String,
      };
    } catch (_) {
      return null;
    } finally {
      calloc.free(seedPtr);
      calloc.free(evIdPtr);
      if (resultPtr != ffi.nullptr) _freeString(resultPtr);
    }
  }

  // ==========================================================================
  // connotes_cas & connotes_hwr: Motor CAS Local e HWR Portatil
  // ==========================================================================

  Map<String, dynamic>? casSolve(Map<String, dynamic> request) {
    if (_casSolve == null) return null;
    final reqPtr = jsonEncode(request).toNativeUtf8();
    ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
    try {
      resultPtr = _casSolve!(reqPtr);
      if (resultPtr == ffi.nullptr) return null;
      return jsonDecode(resultPtr.toDartString()) as Map<String, dynamic>?;
    } catch (e) {
      debugPrint('[casSolve] Erro FFI: $e');
      return null;
    } finally {
      calloc.free(reqPtr);
      if (resultPtr != ffi.nullptr) _freeString(resultPtr);
    }
  }

  Map<String, dynamic>? hwrRecognizeStrokes(Map<String, dynamic> request) {
    if (_hwrRecognizeStrokes == null) return null;
    final reqPtr = jsonEncode(request).toNativeUtf8();
    ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
    try {
      resultPtr = _hwrRecognizeStrokes!(reqPtr);
      if (resultPtr == ffi.nullptr) return null;
      return jsonDecode(resultPtr.toDartString()) as Map<String, dynamic>?;
    } catch (e) {
      debugPrint('[hwrRecognizeStrokes] Erro FFI: $e');
      return null;
    } finally {
      calloc.free(reqPtr);
      if (resultPtr != ffi.nullptr) _freeString(resultPtr);
    }
  }

  /// Retorna `true` se o Windows tem Handwriting Recognizer (WinRT) ativo.
  bool hasWindowsInk() {
    if (!_isAvailable || _hwrHasWindowsInk == null) return false;
    try {
      return _hwrHasWindowsInk!() == 1;
    } catch (_) {
      return false;
    }
  }

  /// Copia bytes de modelo `.model` do Zinnia para memória alinhada no Rust.
  bool initZinniaModel(Uint8List bytes) {
    if (!_isAvailable || _hwrInitZinniaModel == null || bytes.isEmpty) {
      return false;
    }
    final ptr = calloc<ffi.Uint8>(bytes.length);
    try {
      ptr.asTypedList(bytes.length).setAll(0, bytes);
      return _hwrInitZinniaModel!(ptr, bytes.length) == 1;
    } catch (e) {
      debugPrint('[initZinniaModel] Erro FFI: $e');
      return false;
    } finally {
      calloc.free(ptr);
    }
  }

  /// Reconhece traços manuscritos de uma célula de tabela via C-ABI.
  Map<String, dynamic>? recognizeTableCell({
    required List<List<Offset>> strokes,
    String? columnHint,
    required double cellWidth,
    required double cellHeight,
  }) {
    if (!_isAvailable || _hwrRecognizeTableCell == null || strokes.isEmpty) {
      return null;
    }
    final payload = <String, dynamic>{
      'strokes': strokes
          .map((s) => s.map((p) => <double>[p.dx, p.dy]).toList(growable: false))
          .toList(growable: false),
      if (columnHint != null) 'column_hint': columnHint,
      'cell_width': cellWidth,
      'cell_height': cellHeight,
    };
    final reqPtr = jsonEncode(payload).toNativeUtf8();
    ffi.Pointer<Utf8> resultPtr = ffi.nullptr;
    try {
      resultPtr = _hwrRecognizeTableCell!(reqPtr);
      if (resultPtr == ffi.nullptr) return null;
      return jsonDecode(resultPtr.toDartString()) as Map<String, dynamic>?;
    } catch (e) {
      debugPrint('[recognizeTableCell] Erro FFI: $e');
      return null;
    } finally {
      calloc.free(reqPtr);
      if (resultPtr != ffi.nullptr) _freeString(resultPtr);
    }
  }
}

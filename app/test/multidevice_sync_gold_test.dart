import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show PictureRecorder;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/ffi/native_bridge.dart';
import 'package:connotes_app/models/sync/sync_operation_model.dart';
import 'package:connotes_app/services/sync/blob_cas_service.dart';
import 'package:connotes_app/widgets/sync/qr_code_matrix_painter.dart';

void main() {
  group('SessionHandoffState JSON roundtrip (BUG-01)', () {
    test('serializes pan_y consistently and reads legacy panY', () {
      final state = SessionHandoffState(
        deviceId: 'dev-1',
        deviceName: 'Tablet',
        noteId: 'note-1',
        noteTitle: 'Cálculo I',
        panX: 120.5,
        panY: -45.25,
        zoom: 1.5,
        activePdfPage: 3,
        updatedAt: DateTime.utc(2026, 12, 25, 12, 0, 0),
      );
      final json = state.toJson();
      expect(json['pan_y'], equals(-45.25));
      expect(json.containsKey('panY'), isFalse);

      final restored = SessionHandoffState.fromJson(json);
      expect(restored.panX, equals(120.5));
      expect(restored.panY, equals(-45.25));
      expect(restored.zoom, equals(1.5));
      expect(restored.activePdfPage, equals(3));

      final legacy = SessionHandoffState.fromJson({
        ...json,
        'panY': 77.5,
      }..remove('pan_y'));
      expect(legacy.panY, equals(77.5));
    });
  });

  group('SyncHlcClock & deriveStableNodeId (BUG-03)', () {
    test('deriveStableNodeId is deterministic and non-zero', () {
      final a = deriveStableNodeId('device-abc-123');
      final b = deriveStableNodeId('device-abc-123');
      final c = deriveStableNodeId('device-xyz-789');
      expect(a, equals(b));
      expect(a, greaterThan(0));
      expect(a, isNot(equals(c)));
    });

    test('send() is strictly monotonic even when clock regresses', () {
      final clock = SyncHlcClock(nodeId: 42);
      final t1 = clock.send(nowMs: 2000);
      final t2 = clock.send(nowMs: 2000);
      final t3 = clock.send(nowMs: 1500);
      expect(t1.compareTo(t2), lessThan(0));
      expect(t2.compareTo(t3), lessThan(0));
      expect(t3.physicalMs, equals(2000));
    });

    test('recv() advances causally and clamps future drift to 5 minutes', () {
      final clock = SyncHlcClock(nodeId: 1);
      final remoteNormal = const SyncHlcModel(
        physicalMs: 5000,
        logicalCounter: 3,
        nodeId: 2,
      );
      final afterNormal = clock.recv(remoteNormal, nowMs: 3000);
      expect(afterNormal.physicalMs, equals(5000));
      expect(afterNormal.logicalCounter, equals(4));
      expect(remoteNormal.compareTo(afterNormal), lessThan(0));

      const nowMs = 1700000000000;
      const farFuture = SyncHlcModel(
        physicalMs: 9999999999999,
        logicalCounter: 1,
        nodeId: 2,
      );
      final afterClamp = clock.recv(farFuture, nowMs: nowMs);
      expect(afterClamp.physicalMs, equals(nowMs + SyncHlcClock.maxFutureDriftMs));
    });
  });

  group('ConnotesNativeBridge hardened CN1 & PBKDF2 (SEC-04)', () {
    test('CN1 seal/open roundtrip succeeds and rejects tampering or wrong key', () {
      final bridge = ConnotesNativeBridge.instance;
      const key = '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
      const wrongKey = 'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';
      const plaintext = '{"type":"strokeAdded","note_id":"n1"}';

      final sealed = bridge.syncSealPacketCn1(key, plaintext);
      expect(sealed, isNotNull);
      expect(sealed!.startsWith('CN1:'), isTrue);

      final opened = bridge.syncOpenPacket(key, sealed);
      expect(opened, equals(plaintext));

      // Wrong key rejected
      expect(bridge.syncOpenPacket(wrongKey, sealed), isNull);

      // Tampered payload rejected
      final parts = sealed.split(':');
      final tampered = '${parts[0]}:${parts[1]}:${parts[2].substring(0, parts[2].length - 2)}AA';
      expect(bridge.syncOpenPacket(key, tampered), isNull);

      // Untagged sig:base64 format rejected
      final fakeUntagged = '${parts[1]}:${parts[2]}';
      expect(bridge.syncOpenPacket(key, fakeUntagged), isNull);

      // Plaintext base64 wrapped with invalid key never leaks plaintext
      final rawB64 = base64Encode(utf8.encode(plaintext));
      expect(bridge.syncOpenPacket(key, 'CN1:00:$rawB64'), isNull);
    });

    test('constantTimeEquals behaves accurately', () {
      expect(ConnotesNativeBridge.constantTimeEquals('abc123', 'abc123'), isTrue);
      expect(ConnotesNativeBridge.constantTimeEquals('abc123', 'abc124'), isFalse);
      expect(ConnotesNativeBridge.constantTimeEquals('abc', 'abcd'), isFalse);
    });

    test('derivePinKeyPbkdf2 is deterministic and sensitive to pin & salt', () {
      final bridge = ConnotesNativeBridge.instance;
      final k1 = bridge.derivePinKeyPbkdf2('491823', 'aabbccdd', iterations: 1000);
      final k2 = bridge.derivePinKeyPbkdf2('491823', 'aabbccdd', iterations: 1000);
      final k3 = bridge.derivePinKeyPbkdf2('999999', 'aabbccdd', iterations: 1000);
      final k4 = bridge.derivePinKeyPbkdf2('491823', '11223344', iterations: 1000);
      expect(k1.length, equals(64));
      expect(k1, equals(k2));
      expect(k1, isNot(equals(k3)));
      expect(k1, isNot(equals(k4)));
    });
  });

  group('BlobCasService security & integrity (SEC-05)', () {
    test('rejects path traversal and invalid chunk bounds', () async {
      final tempDir = await Directory.systemTemp.createTemp('connotes_cas_test_');
      try {
        await BlobCasService.instance.init(tempDir.path);

        expect(BlobCasService.isValidBlobHash('../../evil'), isFalse);
        expect(BlobCasService.isValidBlobHash('not-a-hash'), isFalse);
        expect(BlobCasService.instance.getBlobFile('../../evil'), isNull);
        expect(BlobCasService.instance.hasBlob('../../evil'), isFalse);

        final badSaved = await BlobCasService.instance.saveChunkAndCheckComplete(
          blobHash: '../../evil',
          chunkIndex: 0,
          totalChunks: 1,
          chunkData: Uint8List.fromList([1, 2, 3]),
        );
        expect(badSaved, isFalse);

        final validHash = sha256.convert([1, 2, 3]).toString();
        final badChunkIdx = await BlobCasService.instance.saveChunkAndCheckComplete(
          blobHash: validHash,
          chunkIndex: 2,
          totalChunks: 1,
          chunkData: Uint8List.fromList([1, 2, 3]),
        );
        expect(badChunkIdx, isFalse);

        // Corrupted data rejected by sha256 integrity check
        final corrupted = await BlobCasService.instance.saveChunkAndCheckComplete(
          blobHash: validHash,
          chunkIndex: 0,
          totalChunks: 1,
          chunkData: Uint8List.fromList([9, 9, 9]),
          hashAlg: 'sha256',
        );
        expect(corrupted, isFalse);
        expect(BlobCasService.instance.hasBlob(validHash), isFalse);

        // Valid data accepted and stored
        final ok = await BlobCasService.instance.saveChunkAndCheckComplete(
          blobHash: validHash,
          chunkIndex: 0,
          totalChunks: 1,
          chunkData: Uint8List.fromList([1, 2, 3]),
          hashAlg: 'sha256',
        );
        expect(ok, isTrue);
        expect(BlobCasService.instance.hasBlob(validHash), isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('QrCodeMatrixPainter empty data safety (UX-01)', () {
    test('does not throw IntegerDivisionByZeroException on empty data', () {
      final painter = QrCodeMatrixPainter(
        data: '',
        foregroundColor: Colors.white,
      );
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      expect(() => painter.paint(canvas, const Size(120, 120)), returnsNormally);
      recorder.endRecording();
    });
  });
}

import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/models/sync/sync_operation_model.dart';
import 'package:connotes_app/services/sync/lan_transport_service.dart';
import 'package:connotes_app/services/sync/nostr_relay_transport_service.dart';
import 'package:connotes_app/services/sync/sync_note_chunk_service.dart';
import 'package:connotes_app/services/sync/sync_outbox_service.dart';
import 'package:connotes_app/services/sync/sync_progress_state.dart';
import 'package:connotes_app/services/sync/sync_transport_coordinator.dart';
import 'package:connotes_app/widgets/note_models.dart';

class _NoopNostrTransport extends NostrRelayTransportService {
  @override
  Future<void> start({
    required String familyKeyHex,
    required String Function(String familyKey, String dateUtc) channelDeriver,
  }) async {}

  @override
  Future<bool> publishEnvelope(String sealedHexPayload) async => false;

  @override
  Future<void> stop() async {}
}

void main() {
  const familyKeyHex = '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';

  group('SyncTransportCoordinator 2-node loopback', () {
    test('exchanges notebook, note, and auto-negotiates CN1 interoperability', () async {
      final lanA = LanTransportService();
      final lanB = LanTransportService();
      final coordA = SyncTransportCoordinator(lan: lanA, nostr: _NoopNostrTransport());
      final coordB = SyncTransportCoordinator(lan: lanB, nostr: _NoopNostrTransport());

      await coordA.start(
        familyKeyHex: familyKeyHex,
        deviceId: 'device_a_loopback',
        deviceName: 'PC Teste',
      );
      await coordB.start(
        familyKeyHex: familyKeyHex,
        deviceId: 'device_b_loopback',
        deviceName: 'Celular Teste',
      );

      // Node A opera em CN1 (como Android sem FFI); Node B começa no modo padrão
      coordA.preferInteroperableEnvelope = true;
      coordB.preferInteroperableEnvelope = false;

      lanA.registerDirectPeer(
        id: 'device_b_loopback',
        name: 'Celular Teste',
        formFactor: 'smartphone',
        ip: '127.0.0.1',
        tcpPort: lanB.tcpPort,
      );
      lanB.registerDirectPeer(
        id: 'device_a_loopback',
        name: 'PC Teste',
        formFactor: 'desktop',
        ip: '127.0.0.1',
        tcpPort: lanA.tcpPort,
      );

      final receivedByB = <SyncOperationModel>[];
      final receivedByA = <SyncOperationModel>[];
      final bGotNotebook = Completer<void>();
      final aGotNote = Completer<void>();

      coordB.addOperationListener((op) {
        receivedByB.add(op);
        if (op.type == 'notebookUpserted' && !bGotNotebook.isCompleted) {
          bGotNotebook.complete();
        }
      });
      coordA.addOperationListener((op) {
        receivedByA.add(op);
        if (op.type == 'noteUpserted' && !aGotNote.isCompleted) {
          aGotNote.complete();
        }
      });

      final clockA = SyncHlcClock(nodeId: deriveStableNodeId('device_a_loopback'));
      final sentNb = await coordA.broadcastOperation(SyncOperationModel(
        type: 'notebookUpserted',
        noteId: '__notebook__',
        payload: {'relative_folder': 'Fisica', 'name': 'Fisica'},
        hlc: clockA.send(),
      ));
      expect(sentNb, isTrue);

      await bGotNotebook.future.timeout(const Duration(seconds: 5));
      expect(receivedByB.single.type, 'notebookUpserted');
      // Node B deve ter ativado CN1 automaticamente ao receber o envelope CN1 de A
      expect(coordB.preferInteroperableEnvelope, isTrue);

      final clockB = SyncHlcClock(nodeId: deriveStableNodeId('device_b_loopback'));
      final sentNote = await coordB.broadcastOperation(SyncOperationModel(
        type: 'noteUpserted',
        noteId: 'note_loopback_1',
        payload: {
          'id': 'note_loopback_1',
          'title': 'Aula 1',
          'relative_folder': 'Fisica',
        },
        hlc: clockB.send(),
      ));
      expect(sentNote, isTrue);

      await aGotNote.future.timeout(const Duration(seconds: 5));
      expect(receivedByA.single.payload['relative_folder'], 'Fisica');

      await coordA.dispose();
      await coordB.dispose();
    });
  });

  group('SyncNoteChunkService', () {
    test('splits and reassembles oversized sealed payload and rejects tampering', () {
      final service = SyncNoteChunkService();
      final largePayload = 'CN1:${List.filled(70000, 'A').join()}';

      final chunks = service.splitSealedNote(
        noteId: 'big_note',
        sealedPayload: largePayload,
      );
      expect(chunks.length, greaterThan(2));

      String? result;
      for (final chunk in chunks) {
        result = service.addChunk(chunk);
      }
      expect(result, largePayload);

      // Chunk corrompido deve falhar na validação SHA-256
      final corruptedChunks = chunks.map((c) => Map<String, dynamic>.from(c)).toList();
      corruptedChunks[0]['chunk_data'] = 'TAMPERED';
      String? badResult;
      for (final chunk in corruptedChunks) {
        badResult = service.addChunk(chunk);
      }
      expect(badResult, isNull);
    });
  });

  group('SyncOutboxService', () {
    test('persists pending ops across restart and flushes when transport recovers', () async {
      final tempDir = await Directory.systemTemp.createTemp('connotes_outbox_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final clock = SyncHlcClock(nodeId: 42);
      final outbox = SyncOutboxService();
      await outbox.init(tempDir.path);

      await outbox.enqueue(SyncOperationModel(
        type: 'noteDeleted',
        noteId: 'note_del_1',
        payload: {'note_id': 'note_del_1', 'deleted_at_ms': 123456},
        hlc: clock.send(),
      ));
      expect(outbox.pendingCount, 1);

      // Recarrega do disco simulando reinício
      final reloaded = SyncOutboxService();
      await reloaded.init(tempDir.path);
      expect(reloaded.pendingCount, 1);

      // Força timestamp antigo para pular backoff no flush imediato
      reloaded.pendingEntries.first.lastAttemptMs = 0;
      final delivered = await reloaded.flush((op) async => op.type == 'noteDeleted');
      expect(delivered, 1);
      expect(reloaded.pendingCount, 0);
    });
  });

  group('SyncProgressState & anti-entropy hash', () {
    test('computes deterministic progress and content hash', () {
      const p = SyncProgressState(
        isSyncing: true,
        sentNotes: 10,
        totalNotes: 20,
        sentNotebooks: 2,
        totalNotebooks: 4,
      );
      expect(p.fraction, closeTo(0.5, 0.001));
      expect(p.summaryLabel, contains('10/20 notas'));

      final n1 = NoteDocument(id: 'n1', title: 'Calculo');
      final n2 = NoteDocument(id: 'n2', title: 'Calculo');
      final n3 = NoteDocument(id: 'n3', title: 'Algebra');
      expect(n1.computeSyncContentHash(), n2.computeSyncContentHash());
      expect(n1.computeSyncContentHash(), isNot(n3.computeSyncContentHash()));

      final baseHash = n1.computeSyncContentHash();
      n1.gridSpacing = 32.0;
      expect(n1.computeSyncContentHash(), isNot(baseHash));
      final gsHash = n1.computeSyncContentHash();
      n1.isFavorite = true;
      expect(n1.computeSyncContentHash(), isNot(gsHash));
      final favHash = n1.computeSyncContentHash();
      n1.tags = ['prova'];
      expect(n1.computeSyncContentHash(), isNot(favHash));
      final tagsHash = n1.computeSyncContentHash();
      n1.themeId = 'aurora';
      expect(n1.computeSyncContentHash(), isNot(tagsHash));
    });
  });
}

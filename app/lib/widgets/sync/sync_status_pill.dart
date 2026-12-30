import 'package:flutter/material.dart';
import '../../services/sync/family_sync_controller.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import 'device_pairing_modal.dart';

/// Pílula discreta para a barra de título ou topo do Home Hub exibindo o status real de conexão da Família
class SyncStatusPill extends StatelessWidget {
  const SyncStatusPill({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FamilySyncController.instance,
      builder: (context, _) {
        final syncCtrl = FamilySyncController.instance;
        final isEnabled = syncCtrl.isSyncEnabled;
        final membersCount = syncCtrl.familyMembers.length;
        final lanOnline = syncCtrl.onlineLanPeerIds.length;
        final relaysOnline = syncCtrl.transport.activeNostrRelays;
        final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

        if (!isEnabled) {
          return MoscaroLiquidButton(
            iconName: 'sync',
            label: 'Ativar Sync',
            iconSize: 13,
            fontSize: 11,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            borderRadius: 16,
            onPressed: () => DevicePairingModal.show(context),
          );
        }

        final bool hasAnyTransport = lanOnline > 0 || relaysOnline > 0;
        final progress = syncCtrl.syncProgress;
        final String label;
        if (progress.isSyncing && progress.totalNotes > 0) {
          label = 'Sync ${progress.sentNotes}/${progress.totalNotes}';
        } else if (progress.pendingOutboxCount > 0 && !hasAnyTransport) {
          label = '${progress.pendingOutboxCount} pendente(s)';
        } else if (lanOnline > 0) {
          label = '$lanOnline LAN • $membersCount membros';
        } else if (relaysOnline > 0) {
          label = '$relaysOnline relays • $membersCount membros';
        } else {
          label = membersCount <= 1 ? 'Família Ativa' : '$membersCount membros';
        }

        return MoscaroLiquidButton(
          iconName: 'sync',
          label: label,
          iconSize: 12,
          fontSize: 11,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          borderRadius: 16,
          tooltip: '${progress.summaryLabel} | $lanOnline LAN, $relaysOnline relays Nostr',
          foregroundColor: MoscaroTokens.textPrimary,
          accentColor: hasAnyTransport ? const Color(0xFF10B981) : accent,
          onPressed: () => DevicePairingModal.show(context),
        );
      },
    );
  }
}

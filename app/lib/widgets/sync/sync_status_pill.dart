import 'package:flutter/material.dart';
import '../../services/sync/family_sync_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../svg_icon.dart';
import 'device_pairing_modal.dart';

/// Pílula discreta para a barra de título ou topo do Home Hub exibindo o status de conexão da Família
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

        if (!isEnabled) {
          return InkWell(
            onTap: () => DevicePairingModal.show(context),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgIcon(name: 'sync', size: 13, color: Colors.white54),
                  SizedBox(width: 6),
                  Text(
                    'Ativar Sync',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ).moscaroV2(
              borderRadius: 16,
              backgroundColor: Colors.white.withValues(alpha: 0.04),
              borderColor: Colors.white.withValues(alpha: 0.08),
            ),
          );
        }

        return InkWell(
          onTap: () => DevicePairingModal.show(context),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Ponto de pulso de conexão
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF10B981),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981).withValues(alpha: 0.6),
                        blurRadius: 6,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 7),
                const SvgIcon(name: 'sync', size: 12, color: MoscaroTokens.auroraBlue),
                const SizedBox(width: 5),
                Text(
                  membersCount <= 1 ? 'Família Ativa' : '$membersCount membros',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ).moscaroV2(
            borderRadius: 16,
            backgroundColor: Colors.white.withValues(alpha: 0.06),
            borderColor: Colors.white.withValues(alpha: 0.12),
          ),
        );
      },
    );
  }
}

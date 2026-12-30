import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../ffi/native_bridge.dart';
import '../../models/sync/sync_device_model.dart';
import '../../services/sync/family_sync_controller.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../svg_icon.dart';
import 'device_pairing_modal.dart';

/// Painel de controle da Família de Dispositivos na aba de Configurações do conNotes
class SettingsSyncView extends StatefulWidget {
  const SettingsSyncView({super.key});

  @override
  State<SettingsSyncView> createState() => _SettingsSyncViewState();
}

class _SettingsSyncViewState extends State<SettingsSyncView> {
  bool _isCreatingFamily = false;
  bool _isSyncingNow = false;

  String _formatLastSync(DateTime? dt) {
    if (dt == null) return 'Ainda não sincronizado';
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 10) return 'Agora mesmo';
    if (diff.inSeconds < 60) return 'Há ${diff.inSeconds}s';
    if (diff.inMinutes < 60) return 'Há ${diff.inMinutes} min';
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return 'Hoje às $h:$m';
  }

  Future<void> _showRenameDialog(FamilySyncController syncCtrl) async {
    final controller = TextEditingController(text: syncCtrl.deviceName ?? '');
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Renomear Este Dispositivo'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ex: Notebook Enzo'),
        ),
        actions: [
          MoscaroLiquidButton(
            label: 'Cancelar',
            fontSize: 12,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          MoscaroLiquidButton(
            isPrimary: true,
            label: 'Salvar',
            fontSize: 12,
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          ),
        ],
      ),
    );
    controller.dispose();
    if (newName != null && newName.isNotEmpty) {
      await syncCtrl.renameCurrentDevice(newName);
    }
  }

  Future<void> _confirmRevoke(SyncDeviceModel member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Revogar "${member.name}"?'),
        content: const Text(
          'O acesso deste dispositivo será encerrado e a chave secreta da Família '
          'será rotacionada para uma nova época criptográfica.',
        ),
        actions: [
          MoscaroLiquidButton(
            label: 'Cancelar',
            fontSize: 12,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          MoscaroLiquidButton(
            isPrimary: true,
            accentColor: const Color(0xFFEF4444),
            label: 'Revogar e Rotacionar Chave',
            fontSize: 12,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await FamilySyncController.instance.revokeMember(member.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Acesso de "${member.name}" revogado e chave rotacionada (Época #${FamilySyncController.instance.familyEpoch}).',
        ),
        backgroundColor: const Color(0xFFEF4444),
      ),
    );
  }

  Future<void> _confirmLeaveFamily(FamilySyncController syncCtrl) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sair da Família?'),
        content: const Text(
          'Este dispositivo deixará de sincronizar com os outros aparelhos. '
          'Suas notas locais NÃO serão apagadas.',
        ),
        actions: [
          MoscaroLiquidButton(
            label: 'Cancelar',
            fontSize: 12,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          MoscaroLiquidButton(
            isPrimary: true,
            accentColor: const Color(0xFFEF4444),
            label: 'Sair da Família',
            fontSize: 12,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await syncCtrl.leaveFamily();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Este dispositivo saiu da Família. Suas notas locais permanecem intactas.'),
        backgroundColor: Color(0xFF6B7280),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FamilySyncController.instance,
      builder: (context, _) {
        final syncCtrl = FamilySyncController.instance;
        final members = syncCtrl.familyMembers;
        final isEnabled = syncCtrl.isSyncEnabled;
        final prefs = syncCtrl.preferences;
        final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Cabeçalho da Seção
              Row(
                children: [
                  SvgIcon(name: 'network', size: 24, color: accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Família & Sincronização Descentralizada',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: MoscaroTokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Sincronização P2P sem servidores em nuvem (Local-First)',
                          style: TextStyle(
                            fontSize: 12,
                            color: MoscaroTokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Card de Status da Família com telemetria real
              _buildFamilyStatusCard(syncCtrl, isEnabled),
              const SizedBox(height: 24),

              if (isEnabled) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Dispositivos na sua Família (${members.length})',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: MoscaroTokens.textPrimary,
                      ),
                    ),
                    MoscaroLiquidButton(
                      onPressed: () => DevicePairingModal.show(context),
                      iconName: 'add',
                      label: 'Adicionar Dispositivo',
                      iconSize: 14,
                      fontSize: 12,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (members.isEmpty)
                  _buildEmptyDevicesCard()
                else
                  ...members.map((m) => _buildDeviceTile(syncCtrl, m)),
                const SizedBox(height: 24),

                // Políticas de Sincronização persistidas
                Text(
                  'Políticas de Sincronização',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: MoscaroTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                _buildToggleCard(
                  title: 'Sincronizar Chaves de API de IA (Opt-in)',
                  subtitle: 'Compartilha suas chaves Gemini/OpenAI/Claude/Ollama entre seus dispositivos pareados.',
                  value: prefs.syncAiKeys,
                  onChanged: (v) async {
                    await syncCtrl.updatePreferences(prefs.copyWith(syncAiKeys: v));
                    if (v) syncCtrl.broadcastAiKeys();
                  },
                ),
                const SizedBox(height: 8),
                _buildToggleCard(
                  title: 'Sincronizar Slots de Caneta e Temas',
                  subtitle: 'Espelha paletas de cores, canetas marca-texto e temas entre todos os aparelhos.',
                  value: prefs.syncPenSlots,
                  onChanged: (v) => syncCtrl.updatePreferences(prefs.copyWith(syncPenSlots: v)),
                ),
                const SizedBox(height: 8),
                _buildToggleCard(
                  title: 'Sincronizar Histórico de Chat da IA',
                  subtitle: 'Mantém as perguntas e resumos de cada nota disponíveis em qualquer dispositivo.',
                  value: prefs.syncAiHistory,
                  onChanged: (v) => syncCtrl.updatePreferences(prefs.copyWith(syncAiHistory: v)),
                ),
                const SizedBox(height: 8),
                _buildToggleCard(
                  title: 'Baixar PDFs e Imagens Grandes na Rede Móvel (4G/5G)',
                  subtitle: 'Desative para economizar franquia de dados móveis no celular/tablet.',
                  value: prefs.downloadLargeBlobsMobile,
                  onChanged: (v) =>
                      syncCtrl.updatePreferences(prefs.copyWith(downloadLargeBlobsMobile: v)),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildFamilyStatusCard(FamilySyncController syncCtrl, bool isEnabled) {
    final lanCount = syncCtrl.onlineLanPeerIds.length;
    final relaysCount = syncCtrl.transport.activeNostrRelays;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isEnabled ? const Color(0xFF10B981) : const Color(0xFF6B7280),
                boxShadow: isEnabled
                    ? [
                        BoxShadow(
                          color: const Color(0xFF10B981).withValues(alpha: 0.5),
                          blurRadius: 8,
                          spreadRadius: 1,
                        )
                      ]
                    : null,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              isEnabled ? 'Enxame P2P Ativo e Seguro' : 'Família Não Inicializada',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: MoscaroTokens.textPrimary,
              ),
            ),
            const Spacer(),
            if (isEnabled)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: MoscaroTokens.textSecondary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Época #${syncCtrl.familyEpoch}',
                  style: TextStyle(fontSize: 11, color: MoscaroTokens.textSecondary),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          isEnabled
              ? 'Seus cadernos, traços e cards são cifrados ponta-a-ponta com ${syncCtrl.activeCryptoModeLabel}. '
                  'Apenas seus dispositivos pareados conseguem decifrar.'
              : 'Crie uma nova Família para conectar celular, tablet, notebook e PC no mesmo caderno sem precisar de nuvem.',
          style: TextStyle(fontSize: 12, color: MoscaroTokens.textSecondary, height: 1.4),
        ),
        if (isEnabled) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              Text(
                'LAN online: $lanCount',
                style: TextStyle(fontSize: 11, color: MoscaroTokens.textSecondary),
              ),
              Text(
                'Relays Nostr: $relaysCount',
                style: TextStyle(fontSize: 11, color: MoscaroTokens.textSecondary),
              ),
              Text(
                'Último sync: ${_formatLastSync(syncCtrl.lastSyncedAt)}',
                style: TextStyle(fontSize: 11, color: MoscaroTokens.textSecondary),
              ),
              if (syncCtrl.syncProgress.pendingOutboxCount > 0)
                Text(
                  'Fila offline: ${syncCtrl.syncProgress.pendingOutboxCount}',
                  style: const TextStyle(fontSize: 11, color: Color(0xFFF59E0B)),
                ),
            ],
          ),
          if (syncCtrl.syncProgress.isSyncing) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: syncCtrl.syncProgress.fraction,
                minHeight: 4,
                backgroundColor: MoscaroTokens.textSecondary.withValues(alpha: 0.15),
                valueColor: AlwaysStoppedAnimation<Color>(
                  MoscaroThemeController.instance.currentTheme.accentPrimary,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              syncCtrl.syncProgress.summaryLabel,
              style: TextStyle(fontSize: 11, color: MoscaroTokens.textSecondary),
            ),
          ] else if (syncCtrl.syncProgress.lastError != null &&
              syncCtrl.syncProgress.lastError!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              syncCtrl.syncProgress.lastError!,
              style: const TextStyle(fontSize: 11, color: Color(0xFFF59E0B)),
            ),
          ],
          if (lanCount == 0 && relaysCount == 0) ...[
            const SizedBox(height: 8),
            const Text(
              'Nenhum peer LAN ou relay Nostr conectado. Verifique o Wi-Fi e se a porta TCP/UDP 49182 está liberada no firewall.',
              style: TextStyle(fontSize: 11, color: Color(0xFFF59E0B)),
            ),
          ],
        ],
        const SizedBox(height: 14),
        if (!isEnabled)
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              MoscaroLiquidButton(
                isPrimary: true,
                iconName: _isCreatingFamily ? null : 'network',
                label: _isCreatingFamily ? 'Criando Família...' : 'Criar Nova Família',
                iconSize: 15,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                onPressed: _isCreatingFamily
                    ? null
                    : () async {
                        setState(() => _isCreatingFamily = true);
                        try {
                          final success = await syncCtrl.createNewFamily(
                            deviceName: 'Meu Dispositivo Principal',
                          );
                          if (!mounted) return;
                          if (!success) {
                            final isSymbolsLoaded = ConnotesNativeBridge.instance.isSyncSymbolsAvailable;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isSymbolsLoaded
                                      ? 'Erro ao gerar as chaves criptográficas da Família.'
                                      : 'A biblioteca connotes_core precisa ser compilada: execute "cd connotes_core && cargo build --release"',
                                ),
                                backgroundColor: const Color(0xFFEF4444),
                                duration: const Duration(seconds: 5),
                              ),
                            );
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Família criada com sucesso!'),
                                backgroundColor: Color(0xFF10B981),
                              ),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Erro inesperado: $e'),
                                backgroundColor: const Color(0xFFEF4444),
                              ),
                            );
                          }
                        } finally {
                          if (mounted) {
                            setState(() => _isCreatingFamily = false);
                          }
                        }
                      },
              ),
              MoscaroLiquidButton(
                onPressed: () => DevicePairingModal.show(context),
                iconName: 'shield_lock',
                label: 'Entrar em Família Existente',
                iconSize: 15,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              ),
            ],
          )
        else
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              MoscaroLiquidButton(
                isPrimary: true,
                iconName: _isSyncingNow ? null : 'sync',
                label: _isSyncingNow ? 'Sincronizando...' : 'Sincronizar Agora',
                iconSize: 14,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                onPressed: _isSyncingNow
                    ? null
                    : () async {
                        setState(() => _isSyncingNow = true);
                        try {
                          await syncCtrl.triggerManualSync();
                        } finally {
                          if (mounted) setState(() => _isSyncingNow = false);
                        }
                      },
              ),
              MoscaroLiquidButton(
                onPressed: () => DevicePairingModal.show(context),
                iconName: 'shield_lock',
                label: 'Parear Dispositivo (PIN)',
                iconSize: 14,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              ),
              MoscaroLiquidButton(
                onPressed: () {
                  final token = syncCtrl.exportFamilyToken();
                  if (token != null) {
                    Clipboard.setData(ClipboardData(text: token));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Chave da Família copiada! Você pode colá-la no outro dispositivo.'),
                        backgroundColor: Color(0xFF10B981),
                      ),
                    );
                  }
                },
                iconName: 'duplicate',
                label: 'Copiar Chave (CNF1)',
                iconSize: 14,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              ),
              MoscaroLiquidButton(
                onPressed: () => _confirmLeaveFamily(syncCtrl),
                iconName: 'trash',
                label: 'Sair da Família',
                iconSize: 14,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              ),
            ],
          ),
      ],
    ).moscaroV2(
      borderRadius: 14,
      padding: const EdgeInsets.all(18),
    );
  }

  Widget _buildEmptyDevicesCard() {
    return Center(
      child: Column(
        children: [
          SvgIcon(name: 'laptop', size: 32, color: MoscaroTokens.textSecondary.withValues(alpha: 0.6)),
          const SizedBox(height: 8),
          Text(
            'Nenhum outro dispositivo pareado ainda.',
            style: TextStyle(fontSize: 13, color: MoscaroTokens.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            'Clique em "Adicionar Dispositivo" para conectar seu celular ou tablet.',
            style: TextStyle(fontSize: 11, color: MoscaroTokens.textSecondary.withValues(alpha: 0.7)),
          ),
        ],
      ),
    ).moscaroV2(
      borderRadius: 12,
      padding: const EdgeInsets.all(24),
    );
  }

  Widget _buildDeviceTile(FamilySyncController syncCtrl, SyncDeviceModel member) {
    String iconName = 'desktop';
    if (member.formFactor == 'tablet') iconName = 'tablet';
    if (member.formFactor == 'smartphone') iconName = 'smartphone';
    if (member.formFactor == 'laptop') iconName = 'laptop';

    final isCurrent = member.isCurrentDevice;
    final isOnlineLan = !isCurrent && syncCtrl.onlineLanPeerIds.contains(member.id);
    final hasRelays = syncCtrl.transport.activeNostrRelays > 0;
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

    final String statusLabel;
    final Color statusColor;
    if (isCurrent) {
      statusLabel = 'Este dispositivo';
      statusColor = const Color(0xFF10B981);
    } else if (isOnlineLan) {
      statusLabel = 'Online via LAN (< 1ms)';
      statusColor = const Color(0xFF10B981);
    } else if (hasRelays) {
      statusLabel = 'Via Nostr Relay';
      statusColor = accent;
    } else {
      statusLabel = 'Offline';
      statusColor = MoscaroTokens.textSecondary.withValues(alpha: 0.5);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: MoscaroTokens.textSecondary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: SvgIcon(name: iconName, size: 20, color: MoscaroTokens.textPrimary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        member.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: MoscaroTokens.textPrimary,
                        ),
                      ),
                    ),
                    if (isCurrent) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'Local',
                          style: TextStyle(fontSize: 10, color: accent),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statusLabel,
                      style: TextStyle(fontSize: 11, color: MoscaroTokens.textSecondary),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (isCurrent)
            MoscaroLiquidButton(
              iconName: 'pen',
              iconSize: 14,
              tooltip: 'Renomear Dispositivo',
              padding: const EdgeInsets.all(8),
              borderRadius: 10,
              onPressed: () => _showRenameDialog(syncCtrl),
            )
          else
            MoscaroLiquidButton(
              iconName: 'trash',
              iconSize: 15,
              tooltip: 'Revogar Acesso deste Dispositivo',
              padding: const EdgeInsets.all(8),
              borderRadius: 10,
              onPressed: () => _confirmRevoke(member),
            ),
        ],
      ).moscaroV2(
        borderRadius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    );
  }

  Widget _buildToggleCard({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: MoscaroTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(fontSize: 11, color: MoscaroTokens.textSecondary),
              ),
            ],
          ),
        ),
        GlassSwitch(
          value: value,
          onChanged: onChanged,
          activeColor: accent,
          quality: MoscaroGlassQuality.current,
          useOwnLayer: true,
        ),
      ],
    ).moscaroV2(
      borderRadius: 10,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    );
  }
}

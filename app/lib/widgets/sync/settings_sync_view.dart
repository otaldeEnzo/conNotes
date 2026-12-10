import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../ffi/native_bridge.dart';
import '../../models/sync/sync_device_model.dart';
import '../../services/sync/family_sync_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../../theme/moscaro_theme_controller.dart';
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
  bool _syncPenSlots = true;
  bool _syncAiHistory = true;
  bool _downloadLargeBlobsMobile = false;
  bool _isCreatingFamily = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FamilySyncController.instance,
      builder: (context, _) {
        final syncCtrl = FamilySyncController.instance;
        final members = syncCtrl.familyMembers;
        final isEnabled = syncCtrl.isSyncEnabled;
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
                  Column(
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
                ],
              ),
              const SizedBox(height: 24),

              // Card de Status da Família
              _buildFamilyStatusCard(syncCtrl, isEnabled),
              const SizedBox(height: 24),

              // Lista de Dispositivos Conectados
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
                      iconName: 'qr_code',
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
                  ...members.map((m) => _buildDeviceTile(m)),
                const SizedBox(height: 24),

                // Políticas de Sincronização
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
                  title: 'Sincronizar Slots de Caneta e Temas',
                  subtitle: 'Espelha paletas de cores, canetas marca-texto e temas entre todos os aparelhos.',
                  value: _syncPenSlots,
                  onChanged: (v) => setState(() => _syncPenSlots = v),
                ),
                const SizedBox(height: 8),
                _buildToggleCard(
                  title: 'Sincronizar Histórico de Chat da IA',
                  subtitle: 'Mantém as perguntas e resumos de cada nota disponíveis em qualquer dispositivo.',
                  value: _syncAiHistory,
                  onChanged: (v) => setState(() => _syncAiHistory = v),
                ),
                const SizedBox(height: 8),
                _buildToggleCard(
                  title: 'Baixar PDFs e Imagens Grandes na Rede Móvel (4G/5G)',
                  subtitle: 'Desative para economizar franquia de dados móveis no celular/tablet.',
                  value: _downloadLargeBlobsMobile,
                  onChanged: (v) => setState(() => _downloadLargeBlobsMobile = v),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildFamilyStatusCard(FamilySyncController syncCtrl, bool isEnabled) {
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
        const SizedBox(height: 12),
        Text(
          isEnabled
              ? 'Seus cadernos, traços e cards são cifrados ponta-a-ponta com ChaCha20-Poly1305. '
                  'Apenas seus dispositivos pareados conseguem decifrar.'
              : 'Crie uma nova Família para conectar celular, tablet, notebook e PC no mesmo caderno sem precisar de nuvem.',
          style: TextStyle(fontSize: 12, color: MoscaroTokens.textSecondary, height: 1.4),
        ),
        if (!isEnabled) ...[
          const SizedBox(height: 14),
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
          ),
        ] else ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              MoscaroLiquidButton(
                onPressed: () => DevicePairingModal.show(context),
                iconName: 'qr_code',
                label: 'Parear Novo Dispositivo (PIN / QR)',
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
                        content: Text('Chave da Família copiada! Você pode colá-la no celular.'),
                        backgroundColor: Color(0xFF10B981),
                      ),
                    );
                  }
                },
                iconName: 'shield_lock',
                label: 'Copiar Chave da Família',
                iconSize: 14,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              ),
            ],
          ),
        ],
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

  Widget _buildDeviceTile(SyncDeviceModel member) {
    String iconName = 'desktop';
    if (member.formFactor == 'tablet') iconName = 'tablet';
    if (member.formFactor == 'smartphone') iconName = 'smartphone';
    if (member.formFactor == 'laptop') iconName = 'laptop';

    final isCurrent = member.isCurrentDevice;
    final isOnlineLan = member.transportType.contains(':');
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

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
                    Text(
                      member.name,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: MoscaroTokens.textPrimary,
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
                          'Este dispositivo',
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
                        color: isOnlineLan ? const Color(0xFF10B981) : MoscaroTokens.textSecondary.withValues(alpha: 0.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isOnlineLan ? 'Online via LAN (< 1ms)' : 'Online via Nostr Relay',
                      style: TextStyle(fontSize: 11, color: MoscaroTokens.textSecondary),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (!isCurrent)
            MoscaroLiquidButton(
              iconName: 'trash',
              iconSize: 15,
              tooltip: 'Revogar Acesso deste Dispositivo',
              padding: const EdgeInsets.all(8),
              borderRadius: 10,
              onPressed: () async {
                await FamilySyncController.instance.revokeMember(member.id);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Acesso de "${member.name}" revogado (Época #${FamilySyncController.instance.familyEpoch}).'),
                    backgroundColor: const Color(0xFFEF4444),
                  ),
                );
              },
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

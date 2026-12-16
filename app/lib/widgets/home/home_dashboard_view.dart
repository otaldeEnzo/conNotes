import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../widgets/note_models.dart';
import '../svg_icon.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../../theme/moscaro_theme_controller.dart';
import 'home_storage_card.dart';
import 'home_devices_card.dart';
import 'home_notes_grid.dart';
import '../sync/session_handoff_banner.dart';
import '../../services/workspace_storage_service.dart';
import '../../services/sync/family_sync_controller.dart';

/// Visao de Dashboard Bento Grid do Home Hub conNotes (Notas & Dispositivos).
/// Hierarquia Otimizada (Área Nobre):
/// 1. Biblioteca de Notas e Cadernos no topo imediato para acesso sem atrito.
/// 2. Barra / Painel de Telemetria e Rede Mesh retrátil no rodapé, liberando 100% da visualização inicial.
class HomeDashboardView extends StatefulWidget {
  final ValueChanged<NoteDocument> onOpenNote;
  final VoidCallback onCreateNote;
  final VoidCallback? onCreateSplitMediaNote;
  final VoidCallback onOptimizeCache;
  final String searchQuery;

  const HomeDashboardView({
    super.key,
    required this.onOpenNote,
    required this.onCreateNote,
    this.onCreateSplitMediaNote,
    required this.onOptimizeCache,
    this.searchQuery = '',
  });

  @override
  State<HomeDashboardView> createState() => _HomeDashboardViewState();
}

class _HomeDashboardViewState extends State<HomeDashboardView> {
  bool _isTelemetryExpanded = false;

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;
        final double horizontalPad = math.max(32.0, (constraints.maxWidth - 1360.0) / 2);

        return CustomScrollView(
          physics: const BouncingScrollPhysics(),
          cacheExtent: 500.0,
          slivers: [
            // 0. Banner de Continuidade Cross-Device ("Continuar de onde parei")
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontalPad, 24, horizontalPad, 12),
              sliver: SliverToBoxAdapter(
                child: SessionHandoffBanner(
                  onOpenNote: (noteId, panX, panY, zoom) {
                    final note = WorkspaceStorageService.instance.allNotes.firstWhere(
                      (n) => n.id == noteId,
                      orElse: () => NoteDocument(id: '', title: ''),
                    );
                    if (note.id.isNotEmpty) {
                      widget.onOpenNote(note);
                    }
                  },
                ),
              ),
            ),

            // 1. ÁREA NOBRE PRINCIPAL: Biblioteca de Notas e Cadernos (Virtualizada via Slivers)
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: horizontalPad),
              sliver: HomeNotesGrid(
                onNoteSelected: widget.onOpenNote,
                onCreateNotePressed: widget.onCreateNote,
                onCreateSplitMediaNotePressed: widget.onCreateSplitMediaNote,
                searchQuery: widget.searchQuery,
              ),
            ),

            // 2. STATUS & TELEMETRIA RETRÁTIL (Rodapé Compacto de Sistema)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontalPad, 36, horizontalPad, 24),
              sliver: SliverToBoxAdapter(
                child: Container(
                    decoration: BoxDecoration(
                      color: theme.glassColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _isTelemetryExpanded
                            ? accent.withValues(alpha: 0.4)
                            : (isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.08)),
                        width: 1.0,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Barra de Status Compacta (Sempre Visível)
                        InkWell(
                          onTap: () {
                            setState(() {
                              _isTelemetryExpanded = !_isTelemetryExpanded;
                            });
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                            child: LayoutBuilder(
                              builder: (context, barConstraints) {
                                final storageWidget = Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SvgIcon(
                                      name: 'database',
                                      size: 16,
                                      color: MoscaroTokens.auroraBlue,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Armazenamento: ',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: isLight ? const Color(0xFF0F172A) : Colors.white,
                                      ),
                                    ),
                                    Text(
                                      '1.4 GB / 8.0 GB em cache',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: isLight ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                                      ),
                                    ),
                                  ],
                                );

                                final meshWidget = Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SvgIcon(
                                      name: 'share',
                                      size: 16,
                                      color: theme.accentSecondary,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Rede Mesh: ',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: isLight ? const Color(0xFF0F172A) : Colors.white,
                                      ),
                                    ),
                                    ListenableBuilder(
                                      listenable: FamilySyncController.instance,
                                      builder: (context, _) {
                                        final sync = FamilySyncController.instance;
                                        final count = sync.isFamilyActive ? sync.familyMembers.length : 0;
                                        final label = sync.isFamilyActive
                                            ? '$count ${count == 1 ? "dispositivo ativo" : "dispositivos ativos"}'
                                            : 'Modo Local-First';
                                        return Text(
                                          label,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: isLight ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                );

                                final detailsButton = Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: isLight ? 0.12 : 0.18),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: accent.withValues(alpha: 0.35),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _isTelemetryExpanded ? 'Ocultar Detalhes' : 'Detalhes do Sistema',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: isLight ? const Color(0xFF0284C7) : accent,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      SvgIcon(
                                        name: _isTelemetryExpanded ? 'chevron_up' : 'chevron_down',
                                        size: 13,
                                        color: isLight ? const Color(0xFF0284C7) : accent,
                                      ),
                                    ],
                                  ),
                                );

                                if (barConstraints.maxWidth < 650) {
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 14,
                                        runSpacing: 8,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          storageWidget,
                                          meshWidget,
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: detailsButton,
                                      ),
                                    ],
                                  );
                                }

                                return Row(
                                  children: [
                                    storageWidget,
                                    const SizedBox(width: 18),
                                    Container(
                                      width: 1,
                                      height: 14,
                                      color: isLight ? Colors.black12 : Colors.white12,
                                    ),
                                    const SizedBox(width: 18),
                                    meshWidget,
                                    const Spacer(),
                                    detailsButton,
                                  ],
                                );
                              },
                            ),
                          ),
                        ),

                        // Painel Detalhado Expansível
                        AnimatedCrossFade(
                          duration: const Duration(milliseconds: 250),
                          crossFadeState: _isTelemetryExpanded
                              ? CrossFadeState.showSecond
                              : CrossFadeState.showFirst,
                          firstChild: const SizedBox(width: double.infinity, height: 0),
                          secondChild: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            child: isWide
                                ? Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        flex: 6,
                                        child: RepaintBoundary(
                                          child: HomeStorageCard(
                                            onOptimizeCache: widget.onOptimizeCache,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      const Expanded(
                                        flex: 4,
                                        child: RepaintBoundary(
                                          child: HomeDevicesCard(),
                                        ),
                                      ),
                                    ],
                                  )
                                : Column(
                                    children: [
                                      RepaintBoundary(
                                        child: HomeStorageCard(
                                          onOptimizeCache: widget.onOptimizeCache,
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      const RepaintBoundary(
                                        child: HomeDevicesCard(),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

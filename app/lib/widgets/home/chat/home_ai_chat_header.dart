import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../../models/ai_provider_models.dart';
import '../../../services/ai_service_bridge.dart';
import '../../../services/settings_service.dart';
import '../../../services/workspace_storage_service.dart';
import '../../../theme/moscaro_glass_preset.dart';
import '../../../theme/moscaro_theme_controller.dart';
import '../../../theme/moscaro_v2_extension.dart';
import '../../../theme/moscaro_v2_tokens.dart';
import '../../moscaro_liquid_button.dart';
import '../../svg_icon.dart';
import 'home_ai_model_menu.dart';

/// Cabeçalho em cápsula Liquid Glass do Chat IA Global.
class HomeAiChatHeader extends StatelessWidget {
  final AiModelDefinition activeModel;
  final ValueChanged<AiModelDefinition> onModelSelected;
  final bool includeAllNotes;
  final int pinnedNotesCount;
  final VoidCallback onOpenContextPicker;
  final VoidCallback onNewThread;
  final bool isWideLayout;
  final bool isThreadsRailOpen;
  final int threadCount;
  final VoidCallback onToggleThreadsRail;

  const HomeAiChatHeader({
    super.key,
    required this.activeModel,
    required this.onModelSelected,
    required this.includeAllNotes,
    required this.pinnedNotesCount,
    required this.onOpenContextPicker,
    required this.onNewThread,
    required this.isWideLayout,
    required this.isThreadsRailOpen,
    required this.threadCount,
    required this.onToggleThreadsRail,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final isLight = MoscaroTokens.isLight;
    final availableModels = AiServiceBridge.instance.getAvailableModels(
      SettingsService.instance.currentSettings,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
      child: GlassBackdropGroup(
        child: Row(
        children: [
          if (isWideLayout && threadCount > 0) ...[
            MoscaroLiquidButton(
              key: const ValueKey('ai_chat_toggle_threads'),
              onPressed: onToggleThreadsRail,
              iconName: 'sidebar',
              iconSize: 15,
              width: 34,
              height: 34,
              isCircle: true,
              isSelected: isThreadsRailOpen,
              tooltip: isThreadsRailOpen
                  ? 'Recolher conversas'
                  : 'Mostrar conversas ($threadCount)',
            ),
            const SizedBox(width: 10),
          ],
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: isLight ? 0.14 : 0.18),
              border: Border.all(
                color: accent.withValues(alpha: 0.45),
                width: 1.0,
              ),
            ),
            child: Center(
              child: SvgIcon(name: 'ai', size: 17, color: accent),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Assistente Global',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.25,
                    color: MoscaroTokens.textPrimary,
                  ),
                ),
                AnimatedBuilder(
                  animation: WorkspaceStorageService.instance,
                  builder: (context, _) {
                    final count =
                        WorkspaceStorageService.instance.allNotes.length;
                    return Text(
                      '$count notas indexadas localmente',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: MoscaroTokens.textSecondary,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GlassPopover(
            showArrow: true,
            arrowEdge: GlassPopoverArrowEdge.top,
            popoverWidth: 296,
            popoverHeight: 332,
            popoverBorderRadius: 20,
            settings: MoscaroGlassPreset.surface(),
            quality: MoscaroGlassQuality.current,
            triggerBuilder: (ctx, toggle) => MoscaroLiquidButton(
              key: const ValueKey('ai_chat_model_selector'),
              onPressed: toggle,
              iconName: 'ai',
              label: activeModel.displayName,
              height: 32,
              fontSize: 11.5,
              iconSize: 13.5,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tooltip: 'Selecionar modelo de IA',
            ),
            contentBuilder: (ctx, close) => HomeAiModelListContent(
              models: availableModels,
              activeModelId: activeModel.id,
              onSelected: (model) {
                close();
                onModelSelected(model);
              },
            ),
          ),
          const SizedBox(width: 6),
          MoscaroLiquidButton(
            key: const ValueKey('ai_chat_context_picker'),
            onPressed: onOpenContextPicker,
            iconName: includeAllNotes ? 'database' : 'book',
            label: includeAllNotes
                ? 'Todas'
                : 'Contexto · $pinnedNotesCount',
            height: 32,
            fontSize: 11.5,
            iconSize: 13,
            isSelected: !includeAllNotes,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            tooltip: includeAllNotes
                ? 'Escopo: todas as notas (clique para filtrar)'
                : 'Escopo restrito a $pinnedNotesCount notas',
          ),
          const SizedBox(width: 6),
          MoscaroLiquidButton(
            key: const ValueKey('ai_chat_new_thread'),
            onPressed: onNewThread,
            iconName: 'add',
            label: isWideLayout ? 'Nova Conversa' : null,
            height: 32,
            width: isWideLayout ? null : 32,
            isCircle: !isWideLayout,
            isPrimary: true,
            fontSize: 11.5,
            iconSize: 13.5,
            padding: isWideLayout
                ? const EdgeInsets.symmetric(horizontal: 13)
                : EdgeInsets.zero,
            tooltip: 'Iniciar nova conversa',
          ),
        ],
      ),
      ),
    );
  }
}

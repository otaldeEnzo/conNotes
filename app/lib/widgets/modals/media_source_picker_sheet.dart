import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../svg_icon.dart';

enum MediaSourceType { camera, gallery, files }

/// Modal e Bottom Sheet Unificado Moscaro v2 para Escolha de Mídia (Câmera Nativa, Galeria e Arquivos).
/// Segue a regra estrita de Iconografia (SVG apenas, Zero Emojis) e Glassmorphism líquido.
class MediaSourcePickerSheet extends StatelessWidget {
  final String title;

  const MediaSourcePickerSheet({
    super.key,
    this.title = 'Origem da Imagem',
  });

  /// Exibe o seletor de mídia de forma adaptativa (Bottom Sheet em celular ou Modal Glass em desktop/tablet)
  /// e retorna o caminho absoluto do arquivo capturado ou selecionado.
  static const double defaultMaxImageDimension = 2048.0;
  static const int defaultImageQuality = 85;

  /// Exibe o seletor de mídia de forma adaptativa e segura contra '!_debugLocked'.
  /// Fecha o modal imediatamente após o toque e executa a captura fora da pilha de rotas.
  static Future<String?> show(BuildContext context, {String title = 'Origem da Imagem'}) async {
    // No Desktop (Windows/macOS/Linux), vai direto para o seletor de arquivos nativo sem abrir o modal mobile
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      return await acquireMediaFile(MediaSourceType.files);
    }

    final isCompact = MediaQuery.of(context).size.width < 600;

    // 1. O modal retorna apenas a opção escolhida (MediaSourceType) ou null se cancelado
    final MediaSourceType? chosenSource;
    if (isCompact) {
      chosenSource = await showModalBottomSheet<MediaSourceType>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (ctx) => MediaSourcePickerSheet(title: title),
      );
    } else {
      chosenSource = await showDialog<MediaSourceType>(
        context: context,
        barrierDismissible: true,
        barrierColor: Colors.black.withValues(alpha: 0.55),
        builder: (ctx) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: MediaSourcePickerSheet(title: title),
          ),
        ),
      );
    }

    // Se o usuário cancelou ou tocou fora, retorna nulo sem abrir câmera
    if (chosenSource == null) return null;

    // 2. A rota do modal já foi desempilhada! Executa a captura/seleção
    // com total imunidade à asserção '!_debugLocked' do Navigator.
    return await acquireMediaFile(chosenSource);
  }

  /// Desempilha o modal de forma segura utilizando post-frame callback.
  void selectSource(BuildContext context, MediaSourceType type) {
    if (!context.mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(type);
      }
    });
  }

  /// Adquire o caminho do arquivo de imagem com downscale nativo de alta performance (2048px / 85%).
  static Future<String?> acquireMediaFile(MediaSourceType type) async {
    try {
      final isDesktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;

      if (isDesktop && type == MediaSourceType.camera) {
        // Câmera nativa em desktop usa o seletor de arquivos de imagem como fallback limpo
        final result = await FilePickerPlatform.instance.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['png', 'jpg', 'jpeg', 'webp', 'svg'],
        );
        if (result != null && result.isNotEmpty && result.first.path != null) {
          return result.first.path;
        }
        return null;
      }

      switch (type) {
        case MediaSourceType.camera:
          final picker = ImagePicker();
          final XFile? photo = await picker.pickImage(
            source: ImageSource.camera,
            maxWidth: defaultMaxImageDimension,
            maxHeight: defaultMaxImageDimension,
            imageQuality: defaultImageQuality,
          );
          return photo?.path;

        case MediaSourceType.gallery:
          final picker = ImagePicker();
          final XFile? image = await picker.pickImage(
            source: ImageSource.gallery,
            maxWidth: defaultMaxImageDimension,
            maxHeight: defaultMaxImageDimension,
            imageQuality: defaultImageQuality,
          );
          return image?.path;

        case MediaSourceType.files:
          final result = await FilePickerPlatform.instance.pickFiles(
            type: FileType.custom,
            allowedExtensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'svg', 'pdf'],
          );
          if (result != null && result.isNotEmpty && result.first.path != null) {
            return result.first.path;
          }
          return null;
      }
    } catch (e) {
      debugPrint('[MediaSourcePickerSheet] Falha na aquisição de mídia ($type): $e');
      try {
        final result = await FilePickerPlatform.instance.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'svg', 'pdf'],
        );
        if (result != null && result.isNotEmpty && result.first.path != null) {
          return result.first.path;
        }
      } catch (_) {}
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final accent = theme.accentPrimary;
        final isLight = MoscaroTokens.isLight;

        final padding = MediaQuery.paddingOf(context);
        final viewInsets = MediaQuery.viewInsetsOf(context);
        final screenSize = MediaQuery.sizeOf(context);
        final maxSheetHeight = math.min(screenSize.height * 0.85, 480.0);

        return Material(
          type: MaterialType.transparency,
          child: Container(
            margin: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 24,
              bottom: 24 + padding.bottom + viewInsets.bottom,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxSheetHeight),
              child: MoscaroSleekScrollbar(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                // Indicador de Puxar (Bottom Sheet Grabber)
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: isLight
                          ? Colors.black.withValues(alpha: 0.15)
                          : Colors.white.withValues(alpha: 0.20),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                // Título
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: MoscaroTokens.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 18),

                // 1. Opção Câmera
                _MediaOptionTile(
                  iconName: 'camera',
                  title: 'Câmera',
                  subtitle: 'Tirar foto instantânea com app nativo',
                  accentColor: accent,
                  onTap: () => selectSource(context, MediaSourceType.camera),
                ),
                const SizedBox(height: 8),

                // 2. Opção Galeria de Fotos
                _MediaOptionTile(
                  iconName: 'image',
                  title: 'Galeria de Fotos',
                  subtitle: 'Escolher da biblioteca do dispositivo',
                  accentColor: accent,
                  onTap: () => selectSource(context, MediaSourceType.gallery),
                ),
                const SizedBox(height: 8),

                // 3. Opção Arquivos do Sistema
                _MediaOptionTile(
                  iconName: 'file-text',
                  title: 'Arquivos do Dispositivo',
                  subtitle: 'Navegar por pastas (PNG, SVG, PDF)',
                  accentColor: accent,
                  onTap: () => selectSource(context, MediaSourceType.files),
                ),
                const SizedBox(height: 12),

                // Botão Cancelar
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: MoscaroTokens.textSecondary,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Cancelar', style: TextStyle(fontWeight: FontWeight.w500)),
                ),
              ],
            ),
          ),
        ),
      ),
    ).moscaroV2(
            borderRadius: 22,
            blurSigma: MoscaroTokens.blurSigma,
            enableBlur: theme.enableModalsBlur,
            backgroundColor: MoscaroTokens.glassTint,
            borderColor: isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow,
          ),
        );
      },
    );
  }
}

class _MediaOptionTile extends StatefulWidget {
  final String iconName;
  final String title;
  final String subtitle;
  final Color accentColor;
  final VoidCallback onTap;

  const _MediaOptionTile({
    required this.iconName,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.onTap,
  });

  @override
  State<_MediaOptionTile> createState() => _MediaOptionTileState();
}

class _MediaOptionTileState extends State<_MediaOptionTile> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: _isHovered
                ? widget.accentColor.withValues(alpha: 0.12)
                : (isLight
                    ? Colors.black.withValues(alpha: 0.03)
                    : Colors.white.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _isHovered
                  ? widget.accentColor.withValues(alpha: 0.40)
                  : (isLight
                      ? Colors.black.withValues(alpha: 0.06)
                      : Colors.white.withValues(alpha: 0.08)),
              width: 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: widget.accentColor.withValues(alpha: _isHovered ? 0.22 : 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: SvgIcon(
                    name: widget.iconName,
                    size: 18,
                    color: widget.accentColor,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: TextStyle(
                        color: MoscaroTokens.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      style: TextStyle(
                        color: MoscaroTokens.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

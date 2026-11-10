import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/sync/family_pairing_service.dart';
import '../../services/sync/family_sync_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../svg_icon.dart';
import 'qr_code_matrix_painter.dart';

/// Modal translúcido `.moscaroV2()` com abas para pareamento via Código de 6 Dígitos, QR Code e Chave Direta
class DevicePairingModal extends StatefulWidget {
  const DevicePairingModal({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (_) => const Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: DevicePairingModal(),
      ),
    );
  }

  @override
  State<DevicePairingModal> createState() => _DevicePairingModalState();
}

class _DevicePairingModalState extends State<DevicePairingModal> {
  int _activeTab = 0; // 0: Exibir Código, 1: Digitar Código
  late String _generatedPin;
  int _secondsRemaining = 300;
  Timer? _countdownTimer;
  StreamSubscription<String>? _pairedSub;

  final List<TextEditingController> _pinControllers =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());
  final TextEditingController _tokenInputController = TextEditingController();

  bool _isConnecting = false;
  bool _isConnectingWithToken = false;
  bool _showTokenInput = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final hasFamily = FamilySyncController.instance.familyId != null;
    _activeTab = hasFamily ? 0 : 1;

    final rand = Random.secure();
    _generatedPin = (100000 + rand.nextInt(900000)).toString();

    // Se este dispositivo já é fundador/membro, inicia anúncio P2P imediato
    if (hasFamily) {
      final token = FamilySyncController.instance.exportFamilyToken();
      if (token != null) {
        FamilyPairingService.instance.startBroadcastingPairingOffer(
          pin: _generatedPin,
          familyToken: token,
        );
      }
    }

        _pairedSub = FamilyPairingService.instance.onDevicePaired.listen((deviceName) {
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Dispositivo "$deviceName" conectado à Família com sucesso!'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      });
    });

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_secondsRemaining > 0 && mounted) {
        setState(() => _secondsRemaining--);
      } else if (_secondsRemaining == 0) {
        FamilyPairingService.instance.stopBroadcasting();
      }
    });
  }

  @override
  void dispose() {
    _pairedSub?.cancel();
    FamilyPairingService.instance.stopBroadcasting();
    _countdownTimer?.cancel();
    for (final c in _pinControllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    _tokenInputController.dispose();
    super.dispose();
  }

  String get _formattedTime {
    final m = (_secondsRemaining ~/ 60).toString().padLeft(2, '0');
    final s = (_secondsRemaining % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String get _formattedPin {
    if (_generatedPin.length == 6) {
      return '${_generatedPin.substring(0, 3)} • ${_generatedPin.substring(3)}';
    }
    return _generatedPin;
  }

  Future<void> _handleConnectPin() async {
    final enteredPin = _pinControllers.map((c) => c.text.trim()).join();
    if (enteredPin.length != 6) {
      setState(() => _errorMessage = 'Digite os 6 dígitos completos.');
      return;
    }

    setState(() {
      _isConnecting = true;
      _errorMessage = null;
    });

    try {
      final success = await FamilyPairingService.instance.connectWithPin(
        pin: enteredPin,
        timeout: const Duration(seconds: 12),
      );

      if (!mounted) return;

            if (success) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Dispositivo pareado com sucesso na Família!'),
              backgroundColor: Color(0xFF10B981),
            ),
          );
        });
      } else {

        setState(() {
          _isConnecting = false;
          _errorMessage =
              'Não foi possível encontrar o dispositivo na rede. Verifique se ambos estão no mesmo Wi-Fi com o app aberto ou cole a Chave da Família abaixo.';
          _showTokenInput = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isConnecting = false;
          _errorMessage = 'Falha ao conectar: $e';
        });
      }
    }
  }

  Future<void> _handleConnectWithToken() async {
    final token = _tokenInputController.text.trim();
    if (token.isEmpty) {
      setState(() => _errorMessage = 'Cole a Chave da Família (iniciada por CNF1:).');
      return;
    }

    setState(() {
      _isConnectingWithToken = true;
      _errorMessage = null;
    });

    final success = await FamilySyncController.instance.importFamilyToken(token);
    if (!mounted) return;

        if (success) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Dispositivo conectado com sucesso à Família!'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      });
    } else {

      setState(() {
        _isConnectingWithToken = false;
        _errorMessage = 'Chave da Família inválida ou expirada.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final maxModalWidth = screenSize.width * 0.92 < 440.0 ? screenSize.width * 0.92 : 440.0;
    final maxModalHeight = screenSize.height - 40.0 < 250.0 ? 250.0 : screenSize.height - 40.0;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: maxModalWidth,
        maxHeight: maxModalHeight,
      ),
      child: Container(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Cabeçalho
              Row(
                children: [
                  SvgIcon(name: 'network', size: 22, color: MoscaroTokens.auroraBlue),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Adicionar Dispositivo à Família',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const SvgIcon(name: 'close', size: 16, color: Colors.white70),
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Fechar',
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Abas
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildTabButton(
                        index: 0,
                        title: 'Exibir Código / QR',
                        icon: 'qr_code',
                      ),
                    ),
                    Expanded(
                      child: _buildTabButton(
                        index: 1,
                        title: 'Digitar Código',
                        icon: 'shield_lock',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Conteúdo da Aba
              if (_activeTab == 0) _buildShowPinTab() else _buildEnterPinTab(),
            ],
          ),
        ),
      ).moscaroV2(
        borderRadius: 18,
        backgroundColor: const Color(0xFF0F1117).withValues(alpha: 0.95),
        borderColor: Colors.white.withValues(alpha: 0.12),
      ),
    );
  }

  Widget _buildTabButton({required int index, required String title, required String icon}) {
    final isSelected = _activeTab == index;
    return GestureDetector(
      onTap: () => setState(() => _activeTab = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SvgIcon(
              name: icon,
              size: 14,
              color: isSelected ? Colors.white : Colors.white60,
            ),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                color: isSelected ? Colors.white : Colors.white60,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShowPinTab() {
    final hasFamily = FamilySyncController.instance.familyId != null;
    if (!hasFamily) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            SvgIcon(name: 'network', size: 36, color: Colors.white38),
            SizedBox(height: 14),
            Text(
              'Nenhuma Família criada neste dispositivo',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
            ),
            SizedBox(height: 8),
            Text(
              'Crie uma Família nas configurações deste aparelho para compartilhar o código com seus outros dispositivos.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.white70, height: 1.4),
            ),
          ],
        ),
      );
    }

    final token = FamilySyncController.instance.exportFamilyToken() ?? '';

    return Column(
      children: [
        // QR Code vetorial central
        Container(
          width: 170,
          height: 170,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: CustomPaint(
            painter: QrCodeMatrixPainter(
              data: token.isNotEmpty ? token : 'connotes-pair:$_generatedPin',
              foregroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 18),

        // Código de 6 dígitos
        Text(
          _formattedPin,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w700,
            letterSpacing: 4,
            fontFamily: 'monospace',
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 6),

        // Contador regressivo
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SvgIcon(name: 'sync', size: 12, color: Colors.white54),
            const SizedBox(width: 6),
            Text(
              'Anunciando na rede • Expira em $_formattedTime',
              style: const TextStyle(fontSize: 12, color: Colors.white54),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Botão para copiar chave da família
        OutlinedButton.icon(
          onPressed: () {
            if (token.isNotEmpty) {
              Clipboard.setData(ClipboardData(text: token));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Chave da Família copiada! Você também pode colá-la no celular.'),
                  backgroundColor: Color(0xFF10B981),
                  duration: Duration(seconds: 3),
                ),
              );
            }
          },
          icon: const SvgIcon(name: 'shield_lock', size: 13, color: Colors.white),
          label: const Text(
            'Copiar Chave da Família',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
          ),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          ),
        ),
        const SizedBox(height: 10),

        const Text(
          'Digite este código de 6 dígitos no seu celular ou aponte a câmera para conectar instantaneamente.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Colors.white70, height: 1.4),
        ),
      ],
    );
  }

  Widget _buildEnterPinTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Digite o código de 6 dígitos exibido no outro dispositivo:',
          style: TextStyle(fontSize: 12, color: Colors.white70, height: 1.4),
        ),
        const SizedBox(height: 16),

        // 6 Caixas de PIN
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(6, (i) {
            return SizedBox(
              width: 48,
              height: 52,
              child: TextField(
                controller: _pinControllers[i],
                focusNode: _focusNodes[i],
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 1,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
                decoration: InputDecoration(
                  counterText: '',
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.05),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: MoscaroTokens.auroraBlue, width: 1.5),
                  ),
                ),
                onChanged: (val) {
                  if (val.isNotEmpty && i < 5) {
                    _focusNodes[i + 1].requestFocus();
                  } else if (val.isEmpty && i > 0) {
                    _focusNodes[i - 1].requestFocus();
                  }
                  if (_pinControllers.every((c) => c.text.trim().isNotEmpty)) {
                    _handleConnectPin();
                  }
                },
              ),
            );
          }),
        ),
        if (_errorMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            _errorMessage!,
            style: const TextStyle(fontSize: 12, color: Color(0xFFEF4444)),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 18),

        // Botão Conectar via PIN
        ElevatedButton(
          onPressed: _isConnecting ? null : _handleConnectPin,
          style: ElevatedButton.styleFrom(
            backgroundColor: MoscaroTokens.auroraBlue,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: _isConnecting
              ? const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    ),
                    SizedBox(width: 10),
                    Text(
                      'Buscando dispositivo na rede...',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ],
                )
              : const Text(
                  'Conectar com Código',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
        ),

        const SizedBox(height: 16),

        // Alternativa: Colar Chave da Família (100% Offline / Sem depender de Wi-Fi)
        GestureDetector(
          onTap: () => setState(() => _showTokenInput = !_showTokenInput),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _showTokenInput ? 'Ocultar Chave Manual' : 'Ou colar Chave da Família (Opção Direta)',
                style: TextStyle(
                  fontSize: 12,
                  color: MoscaroTokens.auroraBlue,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                _showTokenInput ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                size: 16,
                color: MoscaroTokens.auroraBlue,
              ),
            ],
          ),
        ),

        if (_showTokenInput) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _tokenInputController,
            style: const TextStyle(fontSize: 12, color: Colors.white, fontFamily: 'monospace'),
            decoration: InputDecoration(
              hintText: 'Cole a chave CNF1:... aqui',
              hintStyle: const TextStyle(fontSize: 12, color: Colors.white38),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.05),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              suffixIcon: IconButton(
                icon: const Icon(Icons.paste, size: 16, color: Colors.white70),
                onPressed: () async {
                  final data = await Clipboard.getData('text/plain');
                  if (data?.text != null) {
                    _tokenInputController.text = data!.text!.trim();
                  }
                },
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: MoscaroTokens.auroraBlue),
              ),
            ),
          ),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: _isConnectingWithToken ? null : _handleConnectWithToken,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: _isConnectingWithToken
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text(
                    'Entrar na Família com Chave',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
          ),
        ],
      ],
    );
  }
}

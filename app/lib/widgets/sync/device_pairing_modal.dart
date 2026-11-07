import 'dart:async';
import 'package:flutter/material.dart';
import '../../services/sync/family_sync_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../svg_icon.dart';
import 'qr_code_matrix_painter.dart';

/// Modal translúcido `.moscaroV2()` com abas para pareamento via Código de 6 Dígitos e QR Code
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
  final String _generatedPin = '482915';
  int _secondsRemaining = 300;
  Timer? _countdownTimer;

  final List<TextEditingController> _pinControllers =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());

  bool _isConnecting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_secondsRemaining > 0 && mounted) {
        setState(() => _secondsRemaining--);
      }
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    for (final c in _pinControllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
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
      // Simula negociação PAKE
      await Future.delayed(const Duration(milliseconds: 600));
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Dispositivo pareado com sucesso na Família!'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isConnecting = false;
          _errorMessage = 'Falha ao parear: código incorreto ou expirado.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabeçalho
            Row(
              children: [
                const SvgIcon(name: 'network', size: 22, color: MoscaroTokens.accentBlue),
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
                  icon: const Icon(Icons.close, size: 18, color: Colors.white70),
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
              data: 'connotes-pair:$_generatedPin:${FamilySyncController.instance.familyId ?? "swarm"}',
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
              'Expira em $_formattedTime',
              style: const TextStyle(fontSize: 12, color: Colors.white54),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          'Aponte a câmera do celular/tablet ou digite este código de 6 dígitos no outro dispositivo para conectá-los.',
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
          'Digite o código de 6 dígitos exibido no seu outro dispositivo para autorizar o acesso:',
          style: TextStyle(fontSize: 12, color: Colors.white70, height: 1.4),
        ),
        const SizedBox(height: 20),

        // 6 Caixas de PIN
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(6, (i) {
            return SizedBox(
              width: 50,
              height: 54,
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
                    borderSide: const BorderSide(color: MoscaroTokens.accentBlue, width: 1.5),
                  ),
                ),
                onChanged: (val) {
                  if (val.isNotEmpty && i < 5) {
                    _focusNodes[i + 1].requestFocus();
                  } else if (val.isEmpty && i > 0) {
                    _focusNodes[i - 1].requestFocus();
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
        const SizedBox(height: 24),

        // Botão Conectar
        ElevatedButton(
          onPressed: _isConnecting ? null : _handleConnectPin,
          style: ElevatedButton.styleFrom(
            backgroundColor: MoscaroTokens.accentBlue,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: _isConnecting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text(
                  'Conectar e Parear Dispositivo',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
        ),
      ],
    );
  }
}

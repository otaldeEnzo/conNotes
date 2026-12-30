import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/sync/family_pairing_service.dart';
import '../../services/sync/family_sync_controller.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../svg_icon.dart';

/// Modal translúcido `.moscaroV2()` para pareamento via Código PIN de 6 dígitos ou Chave Direta (CNF1)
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
  StreamSubscription<String>? _lockedSub;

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

    _startNewPinOffer(shouldBroadcast: hasFamily);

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

    _lockedSub = FamilyPairingService.instance.onPairingLocked.listen((reason) {
      if (!mounted) return;
      setState(() {
        _secondsRemaining = 0;
        _errorMessage = reason;
      });
    });
  }

  void _startNewPinOffer({required bool shouldBroadcast}) {
    final rand = Random.secure();
    _generatedPin = (100000 + rand.nextInt(900000)).toString();
    _secondsRemaining = 300;
    _errorMessage = null;

    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_secondsRemaining > 0 && mounted) {
        setState(() => _secondsRemaining--);
      } else if (_secondsRemaining == 0) {
        FamilyPairingService.instance.stopBroadcasting();
      }
    });

    if (shouldBroadcast) {
      final token = FamilySyncController.instance.exportFamilyToken();
      if (token != null) {
        FamilyPairingService.instance.startBroadcastingPairingOffer(
          pin: _generatedPin,
          familyToken: token,
        );
      }
    }
  }

  @override
  void dispose() {
    _pairedSub?.cancel();
    _lockedSub?.cancel();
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
      return '${_generatedPin.substring(0, 3)} - ${_generatedPin.substring(3)}';
    }
    return _generatedPin;
  }

  void _applyPastedPin(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return;
    final len = digits.length.clamp(0, 6);
    for (int i = 0; i < 6; i++) {
      _pinControllers[i].text = i < len ? digits[i] : '';
    }
    if (len < 6) {
      _focusNodes[len].requestFocus();
    } else {
      _focusNodes[5].unfocus();
      _handleConnectPin();
    }
    setState(() {});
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
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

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
                  SvgIcon(name: 'network', size: 22, color: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Adicionar Dispositivo à Família',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: MoscaroTokens.textPrimary,
                      ),
                    ),
                  ),
                  MoscaroLiquidButton(
                    iconName: 'close',
                    iconSize: 15,
                    tooltip: 'Fechar',
                    padding: const EdgeInsets.all(6),
                    borderRadius: 10,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Abas
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: MoscaroTokens.textSecondary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildTabButton(
                        index: 0,
                        title: 'Exibir Código',
                        icon: 'shield_lock',
                      ),
                    ),
                    Expanded(
                      child: _buildTabButton(
                        index: 1,
                        title: 'Digitar Código',
                        icon: 'network',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              if (_activeTab == 0) _buildShowPinTab(accent) else _buildEnterPinTab(accent),
            ],
          ),
        ),
      ).moscaroV2(
        borderRadius: 18,
      ),
    );
  }

  Widget _buildTabButton({required int index, required String title, required String icon}) {
    final isSelected = _activeTab == index;
    return GestureDetector(
      onTap: () => setState(() {
        _activeTab = index;
        _errorMessage = null;
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? MoscaroTokens.textPrimary.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SvgIcon(
              name: icon,
              size: 14,
              color: isSelected ? MoscaroTokens.textPrimary : MoscaroTokens.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                color: isSelected ? MoscaroTokens.textPrimary : MoscaroTokens.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShowPinTab(Color accent) {
    final hasFamily = FamilySyncController.instance.familyId != null;
    if (!hasFamily) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            SvgIcon(name: 'network', size: 36, color: MoscaroTokens.textSecondary),
            const SizedBox(height: 14),
            Text(
              'Nenhuma Família criada neste dispositivo',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: MoscaroTokens.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Crie uma Família nas configurações deste aparelho para compartilhar o código com seus outros dispositivos.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: MoscaroTokens.textSecondary, height: 1.4),
            ),
          ],
        ),
      );
    }

    final token = FamilySyncController.instance.exportFamilyToken() ?? '';
    final isExpired = _secondsRemaining <= 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Cartão de PIN de 6 dígitos de alto contraste
        Container(
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isExpired
                  ? const Color(0xFFEF4444).withValues(alpha: 0.4)
                  : accent.withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            children: [
              Text(
                'CÓDIGO DE PAREAMENTO',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.5,
                  color: MoscaroTokens.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _formattedPin,
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 4,
                  fontFamily: 'monospace',
                  color: isExpired ? MoscaroTokens.textSecondary : MoscaroTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SvgIcon(
                    name: 'sync',
                    size: 12,
                    color: isExpired ? const Color(0xFFEF4444) : MoscaroTokens.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isExpired
                        ? 'Código expirado ou bloqueado'
                        : 'Anunciando na rede cifrada • Expira em $_formattedTime',
                    style: TextStyle(
                      fontSize: 11,
                      color: isExpired ? const Color(0xFFEF4444) : MoscaroTokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_errorMessage != null) ...[
          const SizedBox(height: 10),
          Text(
            _errorMessage!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Color(0xFFEF4444)),
          ),
        ],
        const SizedBox(height: 16),

        Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 10,
          children: [
            MoscaroLiquidButton(
              iconName: 'duplicate',
              label: 'Copiar Código',
              iconSize: 14,
              fontSize: 12,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              onPressed: isExpired
                  ? null
                  : () {
                      Clipboard.setData(ClipboardData(text: _generatedPin));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Código de 6 dígitos copiado!'),
                          backgroundColor: Color(0xFF10B981),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
            ),
            MoscaroLiquidButton(
              isPrimary: isExpired,
              iconName: 'sync',
              label: 'Gerar Novo Código',
              iconSize: 14,
              fontSize: 12,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              onPressed: () {
                setState(() => _startNewPinOffer(shouldBroadcast: true));
              },
            ),
            MoscaroLiquidButton(
              iconName: 'shield_lock',
              label: 'Copiar Chave da Família (CNF1)',
              iconSize: 14,
              fontSize: 12,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              onPressed: () {
                if (token.isNotEmpty) {
                  Clipboard.setData(ClipboardData(text: token));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Chave da Família copiada para pareamento direto/offline.'),
                      backgroundColor: Color(0xFF10B981),
                      duration: Duration(seconds: 3),
                    ),
                  );
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 12),

        Text(
          'Digite este código de 6 dígitos no outro dispositivo na mesma rede Wi-Fi. '
          'Se preferir parear em redes diferentes ou offline, copie e cole a Chave da Família (CNF1).',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: MoscaroTokens.textSecondary, height: 1.4),
        ),
      ],
    );
  }

  Widget _buildEnterPinTab(Color accent) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Digite ou cole o código de 6 dígitos exibido no outro dispositivo:',
          style: TextStyle(fontSize: 12, color: MoscaroTokens.textSecondary, height: 1.4),
        ),
        const SizedBox(height: 16),

        // 6 Caixas de PIN com suporte a colar código completo e Backspace fluido
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(6, (i) {
            return SizedBox(
              width: 48,
              height: 52,
              child: KeyboardListener(
                focusNode: FocusNode(skipTraversal: true),
                onKeyEvent: (event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.backspace &&
                      _pinControllers[i].text.isEmpty &&
                      i > 0) {
                    _focusNodes[i - 1].requestFocus();
                    _pinControllers[i - 1].clear();
                  }
                },
                child: TextField(
                  controller: _pinControllers[i],
                  focusNode: _focusNodes[i],
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: MoscaroTokens.textPrimary,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    filled: true,
                    fillColor: MoscaroTokens.textSecondary.withValues(alpha: 0.08),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: MoscaroTokens.textSecondary.withValues(alpha: 0.2)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: accent, width: 1.5),
                    ),
                  ),
                  onChanged: (val) {
                    if (val.length > 1) {
                      _applyPastedPin(val);
                      return;
                    }
                    if (val.isNotEmpty && !RegExp(r'^[0-9]$').hasMatch(val)) {
                      _pinControllers[i].clear();
                      return;
                    }
                    if (val.isNotEmpty && i < 5) {
                      _focusNodes[i + 1].requestFocus();
                    } else if (val.isEmpty && i > 0) {
                      _focusNodes[i - 1].requestFocus();
                    }
                    if (_pinControllers.every((c) => c.text.trim().length == 1)) {
                      _handleConnectPin();
                    }
                  },
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: MoscaroLiquidButton(
            iconName: 'duplicate',
            label: 'Colar Código',
            iconSize: 12,
            fontSize: 11,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            onPressed: () async {
              final data = await Clipboard.getData('text/plain');
              if (data?.text != null) {
                _applyPastedPin(data!.text!);
              }
            },
          ),
        ),
        if (_errorMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            _errorMessage!,
            style: const TextStyle(fontSize: 12, color: Color(0xFFEF4444)),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 16),

        MoscaroLiquidButton(
          isPrimary: true,
          iconName: _isConnecting ? null : 'network',
          label: _isConnecting ? 'Buscando dispositivo na rede...' : 'Conectar com Código',
          iconSize: 15,
          fontSize: 13,
          padding: const EdgeInsets.symmetric(vertical: 12),
          onPressed: _isConnecting ? null : _handleConnectPin,
        ),
        const SizedBox(height: 14),

        Center(
          child: MoscaroLiquidButton(
            iconName: 'shield_lock',
            label: _showTokenInput
                ? 'Ocultar Chave Manual'
                : 'Colar Chave da Família (Opção Direta)',
            iconSize: 13,
            fontSize: 12,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            onPressed: () => setState(() => _showTokenInput = !_showTokenInput),
          ),
        ),

        if (_showTokenInput) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _tokenInputController,
            style: TextStyle(
              fontSize: 12,
              color: MoscaroTokens.textPrimary,
              fontFamily: 'monospace',
            ),
            decoration: InputDecoration(
              hintText: 'Cole a chave CNF1:... aqui',
              hintStyle: TextStyle(fontSize: 12, color: MoscaroTokens.textSecondary),
              filled: true,
              fillColor: MoscaroTokens.textSecondary.withValues(alpha: 0.08),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: MoscaroTokens.textSecondary.withValues(alpha: 0.2)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: accent),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              MoscaroLiquidButton(
                iconName: 'duplicate',
                label: 'Colar',
                iconSize: 13,
                fontSize: 12,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                onPressed: () async {
                  final data = await Clipboard.getData('text/plain');
                  if (data?.text != null) {
                    _tokenInputController.text = data!.text!.trim();
                  }
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: MoscaroLiquidButton(
                  isPrimary: true,
                  iconName: _isConnectingWithToken ? null : 'shield_lock',
                  label: _isConnectingWithToken
                      ? 'Validando Chave...'
                      : 'Entrar na Família com Chave',
                  iconSize: 13,
                  fontSize: 12,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  onPressed: _isConnectingWithToken ? null : _handleConnectWithToken,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

import 'dart:async';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/auth_service.dart';
import '../services/room_service.dart';
import '../services/score_service.dart';
import 'leaderboard_screen.dart';
import 'lobby_screen.dart';
import 'race_screen.dart';

enum RaceState {
  idle,
  countdown,
  waitingForLightsOut,
  go,
  falseStart,
  finished,
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _authService = AuthService();
  final _scoreService = ScoreService();
  final _roomService = RoomService();
  final _stopwatch = Stopwatch();
  final _random = Random();

  RaceState _state = RaceState.idle;
  int _litLights = 0;
  int? _lastTimeMs;
  bool _isNewRecord = false;

  Timer? _sequenceTimer;
  Timer? _lightsOutTimer;

  @override
  void dispose() {
    _cancelTimers();
    super.dispose();
  }

  void _cancelTimers() {
    _sequenceTimer?.cancel();
    _lightsOutTimer?.cancel();
  }

  void _startSequence() {
    _cancelTimers();
    _stopwatch.reset();

    setState(() {
      _state = RaceState.countdown;
      _litLights = 0;
      _lastTimeMs = null;
      _isNewRecord = false;
    });

    _sequenceTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      setState(() {
        _litLights++;
      });

      if (_litLights >= 5) {
        timer.cancel();
        _scheduleLightsOut();
      }
    });
  }

  void _scheduleLightsOut() {
    setState(() {
      _state = RaceState.waitingForLightsOut;
    });

    final randomDelayMs = 1000 + _random.nextInt(2500);

    _lightsOutTimer = Timer(Duration(milliseconds: randomDelayMs), () {
      if (!mounted) return;

      _stopwatch
        ..reset()
        ..start();

      setState(() {
        _litLights = 0;
        _state = RaceState.go;
      });
    });
  }

  Future<void> _saveScore(int reactionMs) async {
    try {
      final isRecord = await _scoreService.recordReactionTime(reactionMs);
      if (mounted && isRecord) {
        setState(() => _isNewRecord = true);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo guardar el tiempo en la nube.'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  void _handleScreenTap() {
    switch (_state) {
      case RaceState.idle:
      case RaceState.falseStart:
      case RaceState.finished:
        _startSequence();
        break;

      case RaceState.countdown:
      case RaceState.waitingForLightsOut:
        _cancelTimers();
        _stopwatch.stop();
        setState(() {
          _state = RaceState.falseStart;
          _litLights = 0;
        });
        break;

      case RaceState.go:
        _stopwatch.stop();
        final reactionMs = _stopwatch.elapsedMilliseconds;
        setState(() {
          _lastTimeMs = reactionMs;
          _state = RaceState.finished;
        });
        _saveScore(reactionMs);
        break;
    }
  }

  String _getReactionFeedback(int ms) {
    if (ms < 200) return '¡Reflejos de Pole Position!';
    if (ms < 260) return '¡Nivel piloto de Fórmula 1!';
    if (ms < 350) return 'Buena salida, puedes mejorar.';
    return 'Te quedaste en la parrilla.';
  }

  Color _getStatusColor() {
    switch (_state) {
      case RaceState.go:
        return Colors.greenAccent;
      case RaceState.falseStart:
        return Colors.amber;
      case RaceState.finished:
        return Colors.white;
      default:
        return Colors.grey;
    }
  }

  String _getStatusTitle() {
    switch (_state) {
      case RaceState.idle:
        return 'LISTO EN LA PARRILLA';
      case RaceState.countdown:
      case RaceState.waitingForLightsOut:
        return 'ESPERA A QUE SE APAGUEN...';
      case RaceState.go:
        return '¡LIGHTS OUT! ¡TOCA YA!';
      case RaceState.falseStart:
        return 'SALIDA EN FALSO';
      case RaceState.finished:
        return '$_lastTimeMs ms';
    }
  }

  String _getStatusSubtitle() {
    switch (_state) {
      case RaceState.idle:
        return 'Toca cualquier parte de la pantalla para iniciar';
      case RaceState.countdown:
      case RaceState.waitingForLightsOut:
        return 'No toques antes de tiempo o serás penalizado';
      case RaceState.go:
        return '¡Acelera!';
      case RaceState.falseStart:
        return 'Tocaste antes de apagarse las luces. Toca para reintentar.';
      case RaceState.finished:
        final prefix = _isNewRecord ? '¡NUEVO RÉCORD PERSONAL! ' : '';
        return '$prefix${_getReactionFeedback(_lastTimeMs!)} Toca para intentar de nuevo.';
    }
  }

  void _openGarageSheet() {
    final colors = [
      const Color(0xFFE10600), // Rojo F1
      const Color(0xFFFF8000), // Papaya
      const Color(0xFF00D2BE), // Turquesa
      const Color(0xFF1E41FF), // Azul Racing
      const Color(0xFF006F62), // Verde Británico
      const Color(0xFFFF69B4), // Rosa
    ];

    Color selectedColor = colors[0];
    final numberController = TextEditingController(text: '11');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'GARAJE  •  ELIGE TU MONOPLAZA',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 14,
                    children: colors.map((c) {
                      final isSelected = c == selectedColor;
                      return GestureDetector(
                        onTap: () => setModalState(() => selectedColor = c),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: isSelected
                                ? Border.all(color: Colors.white, width: 3)
                                : null,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: numberController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Número de piloto (1 - 99)',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.tag),
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: selectedColor,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        final parsed =
                            int.tryParse(numberController.text) ?? 11;
                        final driverNum = parsed.clamp(1, 99);
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => RaceScreen(
                              carColor: selectedColor,
                              driverNumber: driverNum,
                            ),
                          ),
                        );
                      },
                      child: const Text(
                        'PRÁCTICA SOLO',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Color(0xFFE10600)),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          onPressed: () async {
                            final parsed =
                                int.tryParse(numberController.text) ?? 11;
                            final driverNum = parsed.clamp(1, 99);
                            try {
                              final code = await _roomService.createRoom(
                                carColorValue: selectedColor.toARGB32(),
                                driverNumber: driverNum,
                              );
                              if (!context.mounted) return;
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => LobbyScreen(
                                    roomCode: code,
                                    carColor: selectedColor,
                                    driverNumber: driverNum,
                                  ),
                                ),
                              );
                            } catch (e) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(e.toString())),
                              );
                            }
                          },
                          child: const Text(
                            'CREAR SALA',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(color: Colors.grey.shade600),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          onPressed: () {
                            final parsed =
                                int.tryParse(numberController.text) ?? 11;
                            final driverNum = parsed.clamp(1, 99);
                            Navigator.pop(context);
                            _showJoinRoomDialog(selectedColor, driverNum);
                          },
                          child: const Text(
                            'UNIRSE',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showJoinRoomDialog(Color carColor, int driverNumber) {
    final codeController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text(
          'UNIRSE A SALA GP',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        content: TextField(
          controller: codeController,
          textCapitalization: TextCapitalization.characters,
          maxLength: 4,
          decoration: const InputDecoration(
            labelText: 'Código de 4 letras',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE10600),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final code = codeController.text.trim().toUpperCase();
              if (code.length != 4) return;
              try {
                await _roomService.joinRoom(
                  code: code,
                  carColorValue: carColor.toARGB32(),
                  driverNumber: driverNumber,
                );
                if (!context.mounted) return;
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LobbyScreen(
                      roomCode: code,
                      carColor: carColor,
                      driverNumber: driverNumber,
                    ),
                  ),
                );
              } catch (e) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(e.toString().replaceFirst('Exception: ', '')),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              }
            },
            child: const Text('ENTRAR'),
          ),
        ],
      ),
    );
  }

  Widget _buildLightPod(bool isLit) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade800, width: 1.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSingleLed(isLit),
          const SizedBox(height: 10),
          _buildSingleLed(isLit),
        ],
      ),
    );
  }

  Widget _buildSingleLed(bool isLit) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isLit ? const Color(0xFFE10600) : const Color(0xFF2C2C2C),
        boxShadow: isLit
            ? const [
          BoxShadow(
            color: Color.fromRGBO(225, 6, 0, 0.75),
            blurRadius: 18,
            spreadRadius: 3,
          ),
        ]
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final username = _authService.currentUser?.displayName ?? 'Piloto';

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'LIGHTS OUT',
          style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.flag, color: Colors.white),
            tooltip: 'Modo GP',
            onPressed: _openGarageSheet,
          ),
          IconButton(
            icon: const Icon(Icons.emoji_events, color: Color(0xFFFFD700)),
            tooltip: 'Top 10 Global',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const LeaderboardScreen()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Cerrar sesión',
            onPressed: () => _authService.signOut(),
          ),
        ],
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _handleScreenTap(),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.sports_motorsports,
                          color: Color(0xFFE10600),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          username,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    StreamBuilder<DocumentSnapshot>(
                      stream: _scoreService.getUserProfileStream(),
                      builder: (context, snapshot) {
                        final data =
                        snapshot.data?.data() as Map<String, dynamic>?;
                        final bestTimeMs = data?['bestTimeMs'] as int?;
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E1E1E),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.grey.shade800),
                          ),
                          child: Text(
                            bestTimeMs != null
                                ? 'Récord: $bestTimeMs ms'
                                : 'Récord: -- ms',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Colors.white70,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                Column(
                  children: [
                    Container(
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade800,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: List.generate(
                        5,
                            (index) => _buildLightPod(index < _litLights),
                      ),
                    ),
                  ],
                ),
                Column(
                  children: [
                    Text(
                      _getStatusTitle(),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: _state == RaceState.finished ? 48 : 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                        color: _getStatusColor(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _getStatusSubtitle(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
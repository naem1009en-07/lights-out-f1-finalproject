import 'dart:async';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/room_service.dart';

enum _GpPhase {
  countdown,
  waitingLightsOut,
  waitingLaunchTap,
  falseStartPenalty,
  racing,
  finished,
}

class _TrackItem {
  int lane;
  double y;
  bool isDrs;

  _TrackItem({required this.lane, required this.y, required this.isDrs});
}

class _TrackPainter extends CustomPainter {
  final double roadOffset;

  _TrackPainter({required this.roadOffset});

  @override
  void paint(Canvas canvas, Size size) {
    final laneWidth = size.width / 3;

    final redPaint = Paint()..color = const Color(0xFFE10600);
    final whitePaint = Paint()..color = Colors.white;
    const curbHeight = 24.0;

    for (double y = -curbHeight * 2;
    y < size.height + curbHeight * 2;
    y += curbHeight) {
      final index = ((y / curbHeight).floor()) % 2;
      final paint = index == 0 ? redPaint : whitePaint;
      final drawY = y + (roadOffset % (curbHeight * 2));
      canvas.drawRect(Rect.fromLTWH(0, drawY, 8, curbHeight), paint);
      canvas.drawRect(
          Rect.fromLTWH(size.width - 8, drawY, 8, curbHeight), paint);
    }

    final dashPaint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 4;

    const dashPeriod = 48.0;
    const dashLength = 24.0;
    final offset = roadOffset % dashPeriod;

    for (int divider = 1; divider <= 2; divider++) {
      final x = laneWidth * divider;
      for (double y = -dashPeriod;
      y < size.height + dashPeriod;
      y += dashPeriod) {
        canvas.drawLine(
          Offset(x, y + offset),
          Offset(x, y + offset + dashLength),
          dashPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrackPainter oldDelegate) {
    return oldDelegate.roadOffset != roadOffset;
  }
}

class RaceScreen extends StatefulWidget {
  final Color carColor;
  final int driverNumber;
  final String? roomCode;

  const RaceScreen({
    super.key,
    required this.carColor,
    required this.driverNumber,
    this.roomCode,
  });

  @override
  State<RaceScreen> createState() => _RaceScreenState();
}

class _RaceScreenState extends State<RaceScreen> {
  final _random = Random();
  final _roomService = RoomService();
  final _currentUid = FirebaseAuth.instance.currentUser?.uid;
  final _raceStopwatch = Stopwatch();
  final _reactionStopwatch = Stopwatch();
  final List<_TrackItem> _items = [];

  Timer? _gameTimer;
  Timer? _lightsTimer;
  Timer? _lightsOutTimer;
  Timer? _penaltyTimer;
  Timer? _syncTimer;

  _GpPhase _phase = _GpPhase.countdown;
  int _litLights = 0;
  int? _launchReactionMs;
  bool _hadFalseStart = false;
  String _launchBanner = '';

  int _playerLane = 1;
  double _progress = 0.0;
  double _roadOffset = 0.0;

  int _drsTicks = 0;
  int _penaltyTicks = 0;
  int _spawnCounter = 0;

  bool get _isMultiplayer => widget.roomCode != null;

  @override
  void initState() {
    super.initState();
    _startGridSequence();
  }

  @override
  void dispose() {
    _cancelAllTimers();
    _raceStopwatch.stop();
    _reactionStopwatch.stop();
    super.dispose();
  }

  void _cancelAllTimers() {
    _gameTimer?.cancel();
    _lightsTimer?.cancel();
    _lightsOutTimer?.cancel();
    _penaltyTimer?.cancel();
    _syncTimer?.cancel();
  }

  void _startGridSequence() {
    _cancelAllTimers();
    _items.clear();
    _raceStopwatch.reset();
    _reactionStopwatch.reset();

    setState(() {
      _phase = _GpPhase.countdown;
      _litLights = 0;
      _launchReactionMs = null;
      _hadFalseStart = false;
      _launchBanner = '';
      _playerLane = 1;
      _progress = 0.0;
      _roadOffset = 0.0;
      _drsTicks = 0;
      _penaltyTicks = 0;
      _spawnCounter = 0;
    });

    _lightsTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      HapticFeedback.lightImpact();
      setState(() => _litLights++);

      if (_litLights >= 5) {
        timer.cancel();
        _scheduleLightsOut();
      }
    });
  }

  void _scheduleLightsOut() {
    setState(() => _phase = _GpPhase.waitingLightsOut);

    final delayMs = 1000 + _random.nextInt(2000);
    _lightsOutTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      _reactionStopwatch
        ..reset()
        ..start();
      HapticFeedback.mediumImpact();
      setState(() {
        _litLights = 0;
        _phase = _GpPhase.waitingLaunchTap;
      });
    });
  }

  void _handleLaunchTap() {
    if (_phase == _GpPhase.countdown || _phase == _GpPhase.waitingLightsOut) {
      _cancelAllTimers();
      HapticFeedback.heavyImpact();
      setState(() {
        _litLights = 0;
        _hadFalseStart = true;
        _phase = _GpPhase.falseStartPenalty;
        _launchBanner = 'SALIDA EN FALSO (+2.0s)';
      });

      _penaltyTimer = Timer(const Duration(seconds: 2), () {
        if (!mounted) return;
        _startRaceLoop(turboLaunch: false);
      });
      return;
    }

    if (_phase == _GpPhase.waitingLaunchTap) {
      _reactionStopwatch.stop();
      final ms = _reactionStopwatch.elapsedMilliseconds;
      final isTurbo = ms < 250;

      setState(() {
        _launchReactionMs = ms;
        _launchBanner = isTurbo
            ? '⚡ LARGADA PERFECTA ($ms ms)'
            : 'BUENA SALIDA ($ms ms)';
      });

      _startRaceLoop(turboLaunch: isTurbo);
    }
  }

  void _startRaceLoop({required bool turboLaunch}) {
    _raceStopwatch
      ..reset()
      ..start();

    setState(() {
      _phase = _GpPhase.racing;
      if (turboLaunch) {
        _drsTicks = 75;
        HapticFeedback.lightImpact();
      }
    });

    // Sincronización de telemetría cada 500 ms en multijugador
    if (_isMultiplayer) {
      _syncTimer?.cancel();
      _syncTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (_phase == _GpPhase.racing) {
          _roomService.updatePlayerProgress(widget.roomCode!, _progress);
        }
      });
    }

    _gameTimer = Timer.periodic(const Duration(milliseconds: 30), (_) {
      if (!mounted || _phase != _GpPhase.racing) return;
      _updateGame();
    });
  }

  void _updateGame() {
    double progressStep = 0.0015;
    double itemSpeed = 0.018;

    if (_penaltyTicks > 0) {
      _penaltyTicks--;
      progressStep = 0.0005;
      itemSpeed = 0.009;
    } else if (_drsTicks > 0) {
      _drsTicks--;
      progressStep = 0.0024;
      itemSpeed = 0.026;
    }

    setState(() {
      _progress += progressStep;
      _roadOffset = (_roadOffset + itemSpeed * 120) % 96;

      _spawnCounter++;
      if (_spawnCounter >= 22) {
        _spawnCounter = 0;
        final lane = _random.nextInt(3);
        final isDrs = _random.nextDouble() < 0.25;
        _items.add(_TrackItem(lane: lane, y: -0.1, isDrs: isDrs));
      }

      final toRemove = <_TrackItem>[];
      for (final item in _items) {
        item.y += itemSpeed;

        if (item.lane == _playerLane && item.y >= 0.70 && item.y <= 0.87) {
          toRemove.add(item);
          if (item.isDrs) {
            _drsTicks = 60;
            _penaltyTicks = 0;
            HapticFeedback.lightImpact();
          } else {
            _penaltyTicks = 45;
            _drsTicks = 0;
            HapticFeedback.heavyImpact();
          }
        } else if (item.y > 1.1) {
          toRemove.add(item);
        }
      }
      _items.removeWhere((item) => toRemove.contains(item));

      if (_progress >= 1.0) {
        _progress = 1.0;
        _phase = _GpPhase.finished;
        _gameTimer?.cancel();
        _syncTimer?.cancel();
        _raceStopwatch.stop();
        _onRaceFinished();
      }
    });
  }

  void _onRaceFinished() {
    final totalMs =
        _raceStopwatch.elapsedMilliseconds + (_hadFalseStart ? 2000 : 0);

    if (_isMultiplayer) {
      _roomService.finishPlayerRace(widget.roomCode!, totalMs);
      _showMultiplayerPodiumDialog(totalMs);
    } else {
      _showSoloFinishDialog(totalMs);
    }
  }

  List<QueryDocumentSnapshot> _sortPlayers(List<QueryDocumentSnapshot> docs) {
    final sorted = List<QueryDocumentSnapshot>.from(docs);
    sorted.sort((a, b) {
      final da = a.data() as Map<String, dynamic>;
      final db = b.data() as Map<String, dynamic>;
      final fa = (da['finished'] as bool?) ?? false;
      final fb = (db['finished'] as bool?) ?? false;

      if (fa && fb) {
        final ta = (da['totalTimeMs'] as int?) ?? 999999;
        final tb = (db['totalTimeMs'] as int?) ?? 999999;
        return ta.compareTo(tb);
      }
      if (fa) return -1;
      if (fb) return 1;

      final pa = ((da['progress'] as num?) ?? 0).toDouble();
      final pb = ((db['progress'] as num?) ?? 0).toDouble();
      return pb.compareTo(pa);
    });
    return sorted;
  }

  void _moveLeft() {
    if (_phase != _GpPhase.racing || _playerLane <= 0) return;
    setState(() => _playerLane--);
    HapticFeedback.selectionClick();
  }

  void _moveRight() {
    if (_phase != _GpPhase.racing || _playerLane >= 2) return;
    setState(() => _playerLane++);
    HapticFeedback.selectionClick();
  }

  int _getCurrentKmh() {
    if (_phase != _GpPhase.racing) return 0;
    if (_penaltyTicks > 0) return 115;
    if (_drsTicks > 0) return 332;
    return 264;
  }

  String _formatTime(int ms) => '${(ms / 1000).toStringAsFixed(2)}s';

  void _showSoloFinishDialog(int totalMs) {
    final launchText = _hadFalseStart
        ? 'Salida en falso (+2.00s)'
        : 'Largada: $_launchReactionMs ms';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text(
          '🏁 ¡BANDERA A CUADROS!',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Auto #${widget.driverNumber}',
              style: TextStyle(
                color: widget.carColor,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _formatTime(totalMs),
              style: const TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.w900,
                color: Colors.greenAccent,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              launchText,
              style: TextStyle(
                color: _hadFalseStart ? Colors.amber : Colors.white70,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              Navigator.pop(context);
            },
            child: const Text('SALIR'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE10600),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(context);
              _startGridSequence();
            },
            child: const Text('CORRER DE NUEVO'),
          ),
        ],
      ),
    );
  }

  void _showMultiplayerPodiumDialog(int totalMs) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text(
          '🏆 PODIO GP • ${widget.roomCode}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: StreamBuilder<QuerySnapshot>(
            stream: _roomService.getPlayersStream(widget.roomCode!),
            builder: (context, snapshot) {
              if (!snapshot.hasData) {
                return const SizedBox(
                  height: 80,
                  child: Center(child: CircularProgressIndicator()),
                );
              }

              final sorted = _sortPlayers(snapshot.data!.docs);
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Tu tiempo: ${_formatTime(totalMs)}',
                    style: const TextStyle(
                      color: Colors.greenAccent,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ...List.generate(sorted.length, (index) {
                    final doc = sorted[index];
                    final p = doc.data() as Map<String, dynamic>;
                    final name = (p['username'] as String?) ?? 'Piloto';
                    final numCar = (p['driverNumber'] as int?) ?? 1;
                    final colorVal = (p['carColor'] as int?) ?? 0xFFE10600;
                    final finished = (p['finished'] as bool?) ?? false;
                    final tMs = p['totalTimeMs'] as int?;
                    final prog = (((p['progress'] as num?) ?? 0) * 100).toInt();
                    final isMe = doc.id == _currentUid;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isMe
                            ? const Color.fromRGBO(225, 6, 0, 0.2)
                            : const Color(0xFF282828),
                        borderRadius: BorderRadius.circular(10),
                        border: isMe
                            ? Border.all(color: const Color(0xFFE10600))
                            : null,
                      ),
                      child: Row(
                        children: [
                          Text(
                            'P${index + 1}',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              color: index == 0
                                  ? const Color(0xFFFFD700)
                                  : Colors.white70,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: Color(colorVal),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '#$numCar $name',
                              overflow: TextOverflow.ellipsis,
                              style:
                              const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                          Text(
                            finished && tMs != null
                                ? _formatTime(tMs)
                                : '$prog%',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              color: finished
                                  ? Colors.greenAccent
                                  : Colors.amber,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              );
            },
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE10600),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(context);
              Navigator.pop(context);
            },
            child: const Text('SALIR AL MENÚ'),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveTower() {
    if (!_isMultiplayer) return const SizedBox.shrink();

    return Container(
      height: 40,
      color: const Color(0xFF141414),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: StreamBuilder<QuerySnapshot>(
        stream: _roomService.getPlayersStream(widget.roomCode!),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const SizedBox.shrink();
          final sorted = _sortPlayers(snapshot.data!.docs);

          return ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: sorted.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final doc = sorted[index];
              final p = doc.data() as Map<String, dynamic>;
              final numCar = (p['driverNumber'] as int?) ?? 1;
              final colorVal = (p['carColor'] as int?) ?? 0xFFE10600;
              final prog = (((p['progress'] as num?) ?? 0) * 100).toInt();
              final isMe = doc.id == _currentUid;

              return Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isMe
                        ? const Color.fromRGBO(225, 6, 0, 0.25)
                        : const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isMe
                          ? const Color(0xFFE10600)
                          : Colors.grey.shade800,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'P${index + 1}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: Color(colorVal),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '#$numCar • $prog%',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white70,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildGridLightsOverlay() {
    String statusText;
    Color statusColor;

    switch (_phase) {
      case _GpPhase.countdown:
      case _GpPhase.waitingLightsOut:
        statusText = 'ESPERA LAS LUCES...';
        statusColor = Colors.white70;
        break;
      case _GpPhase.waitingLaunchTap:
        statusText = '¡LIGHTS OUT! ¡TOCA YA!';
        statusColor = Colors.greenAccent;
        break;
      case _GpPhase.falseStartPenalty:
        statusText = 'SALIDA EN FALSO\nPENALIZACIÓN 2s...';
        statusColor = Colors.amber;
        break;
      default:
        return const SizedBox.shrink();
    }

    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        decoration: BoxDecoration(
          color: const Color.fromRGBO(18, 18, 18, 0.92),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.grey.shade800, width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: List.generate(5, (index) {
                final isLit = index < _litLights;
                return Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isLit
                        ? const Color(0xFFE10600)
                        : const Color(0xFF2C2C2C),
                    boxShadow: isLit
                        ? const [
                      BoxShadow(
                        color: Color.fromRGBO(225, 6, 0, 0.8),
                        blurRadius: 16,
                        spreadRadius: 2,
                      ),
                    ]
                        : null,
                  ),
                );
              }),
            ),
            const SizedBox(height: 18),
            Text(
              statusText,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.4,
                color: statusColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildF1Car(Color color, int number, {bool isPlayer = true}) {
    return SizedBox(
      width: 54,
      height: 86,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 14,
            left: 2,
            right: 2,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [_buildTire(), _buildTire()],
            ),
          ),
          Positioned(
            bottom: 12,
            left: 2,
            right: 2,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [_buildTire(), _buildTire()],
            ),
          ),
          Positioned(
            top: 4,
            child: Container(
              width: 44,
              height: 8,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          Container(
            width: 28,
            height: 74,
            decoration: BoxDecoration(
              color: color,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(14),
                bottom: Radius.circular(6),
              ),
              boxShadow: isPlayer && _drsTicks > 0
                  ? const [
                BoxShadow(
                  color: Colors.greenAccent,
                  blurRadius: 16,
                  spreadRadius: 2,
                ),
              ]
                  : null,
            ),
          ),
          Positioned(
            top: 34,
            child: Container(
              width: 14,
              height: 18,
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(7),
              ),
            ),
          ),
          if (isPlayer)
            Positioned(
              top: 14,
              child: Text(
                '$number',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  shadows: [Shadow(color: Colors.black, blurRadius: 3)],
                ),
              ),
            ),
          Positioned(
            bottom: 2,
            child: Container(
              width: 42,
              height: 9,
              decoration: BoxDecoration(
                color: Colors.grey.shade900,
                border: Border.all(color: color, width: 1.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTire() {
    return Container(
      width: 10,
      height: 18,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: Colors.grey.shade700, width: 0.8),
      ),
    );
  }

  Widget _buildDrsPad() {
    return Container(
      width: 58,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color.fromRGBO(0, 230, 118, 0.22),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.greenAccent, width: 2),
      ),
      child: const Text(
        'DRS',
        style: TextStyle(
          color: Colors.greenAccent,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.5,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kmh = _getCurrentKmh();
    final isPenalty = _penaltyTicks > 0;
    final isDrs = _drsTicks > 0;
    final isPreRace = _phase == _GpPhase.countdown ||
        _phase == _GpPhase.waitingLightsOut ||
        _phase == _GpPhase.waitingLaunchTap ||
        _phase == _GpPhase.falseStartPenalty;

    return Scaffold(
      backgroundColor: const Color(0xFF141414),
      appBar: AppBar(
        title: Text(
          _isMultiplayer
              ? 'GP ${widget.roomCode}  •  #${widget.driverNumber}'
              : 'MODO GP  •  #${widget.driverNumber}',
          style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5),
        ),
        centerTitle: true,
      ),
      body: Column(
        children: [
          // Torre de posiciones en vivo (solo en multijugador)
          _buildLiveTower(),

          // HUD de telemetría superior
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: const Color(0xFF1E1E1E),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '$kmh km/h',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: isPenalty
                            ? Colors.redAccent
                            : isDrs
                            ? Colors.greenAccent
                            : Colors.white,
                      ),
                    ),
                    Text(
                      isDrs
                          ? '⚡ DRS ACTIVO'
                          : isPenalty
                          ? '💥 IMPACTO'
                          : _phase == _GpPhase.racing
                          ? _formatTime(
                          _raceStopwatch.elapsedMilliseconds)
                          : _launchBanner.isNotEmpty
                          ? _launchBanner
                          : 'EN PARRILLA',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: isDrs
                            ? Colors.greenAccent
                            : isPenalty
                            ? Colors.amber
                            : Colors.white70,
                      ),
                    ),
                    Text(
                      '${(_progress * 100).toInt()}%',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: _progress,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(4),
                  backgroundColor: Colors.grey.shade800,
                  valueColor: AlwaysStoppedAnimation<Color>(widget.carColor),
                ),
              ],
            ),
          ),

          // Pista optimizada
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final trackWidth = constraints.maxWidth;
                final trackHeight = constraints.maxHeight;
                final laneWidth = trackWidth / 3;

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) {
                    if (isPreRace) {
                      _handleLaunchTap();
                    } else if (_phase == _GpPhase.racing) {
                      if (details.localPosition.dx < trackWidth / 2) {
                        _moveLeft();
                      } else {
                        _moveRight();
                      }
                    }
                  },
                  child: Container(
                    color: isPenalty
                        ? const Color.fromRGBO(225, 6, 0, 0.25)
                        : const Color(0xFF222222),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _TrackPainter(roadOffset: _roadOffset),
                          ),
                        ),
                        for (final item in _items)
                          Positioned(
                            left: item.lane * laneWidth + (laneWidth - 58) / 2,
                            top: item.y * trackHeight,
                            child: item.isDrs
                                ? _buildDrsPad()
                                : _buildF1Car(
                              Colors.grey.shade500,
                              0,
                              isPlayer: false,
                            ),
                          ),
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 100),
                          curve: Curves.easeOut,
                          left: _playerLane * laneWidth + (laneWidth - 54) / 2,
                          top: trackHeight * 0.76,
                          child: _buildF1Car(
                            widget.carColor,
                            widget.driverNumber,
                          ),
                        ),
                        if (isPreRace) _buildGridLightsOverlay(),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Guía de controles
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 10),
            color: const Color(0xFF1E1E1E),
            child: Text(
              isPreRace
                  ? 'Toca la pantalla al apagarse las 5 luces'
                  : '◀ Toca izquierda  |  Toca derecha ▶',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
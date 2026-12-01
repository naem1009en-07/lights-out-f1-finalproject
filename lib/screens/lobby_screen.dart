import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/room_service.dart';
import 'race_screen.dart';

class LobbyScreen extends StatefulWidget {
  final String roomCode;
  final Color carColor;
  final int driverNumber;

  const LobbyScreen({
    super.key,
    required this.roomCode,
    required this.carColor,
    required this.driverNumber,
  });

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  final _roomService = RoomService();
  final _currentUid = FirebaseAuth.instance.currentUser?.uid;

  StreamSubscription<DocumentSnapshot>? _roomSub;
  bool _navigatedToRace = false;

  @override
  void initState() {
    super.initState();
    _roomSub = _roomService.getRoomStream(widget.roomCode).listen((snapshot) {
      if (!mounted || !snapshot.exists || _navigatedToRace) return;
      final data = snapshot.data() as Map<String, dynamic>;
      if (data['status'] == 'racing') {
        _navigatedToRace = true;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => RaceScreen(
              carColor: widget.carColor,
              driverNumber: widget.driverNumber,
              roomCode: widget.roomCode,
            ),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _roomSub?.cancel();
    super.dispose();
  }

  Future<void> _exitLobby() async {
    await _roomService.leaveRoom(widget.roomCode);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exitLobby();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'PARRILLA DE SALIDA',
            style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5),
          ),
          centerTitle: true,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _exitLobby,
          ),
        ),
        body: StreamBuilder<DocumentSnapshot>(
          stream: _roomService.getRoomStream(widget.roomCode),
          builder: (context, roomSnapshot) {
            if (!roomSnapshot.hasData || !roomSnapshot.data!.exists) {
              return const Center(child: CircularProgressIndicator());
            }

            final roomData = roomSnapshot.data!.data() as Map<String, dynamic>;
            final hostUid = roomData['hostUid'] as String?;
            final isHost = hostUid == _currentUid;

            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  // Tarjeta con código de sala
                  GestureDetector(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: widget.roomCode));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Código copiado al portapapeles')),
                      );
                    },
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E1E),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE10600), width: 1.5),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'CÓDIGO DE SALA (TOCA PARA COPIAR)',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.roomCode,
                            style: const TextStyle(
                              fontSize: 38,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 8,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Lista de pilotos en la sala
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: _roomService.getPlayersStream(widget.roomCode),
                      builder: (context, playersSnapshot) {
                        if (!playersSnapshot.hasData) {
                          return const Center(child: CircularProgressIndicator());
                        }

                        final docs = playersSnapshot.data!.docs;
                        return ListView.separated(
                          itemCount: docs.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final doc = docs[index];
                            final p = doc.data() as Map<String, dynamic>;
                            final username = (p['username'] as String?) ?? 'Piloto';
                            final number = (p['driverNumber'] as int?) ?? 1;
                            final colorVal = (p['carColor'] as int?) ?? 0xFFE10600;
                            final isPlayerHost = doc.id == hostUid;

                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1E1E1E),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.grey.shade800),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 34,
                                    height: 34,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: Color(colorVal),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Text(
                                      '#$number',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      isPlayerHost ? '$username (Anfitrión)' : username,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const Icon(
                                    Icons.check_circle,
                                    color: Colors.greenAccent,
                                    size: 20,
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Botón de arranque (solo anfitrión) o mensaje de espera
                  if (isHost)
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE10600),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => _roomService.startRace(widget.roomCode),
                        child: const Text(
                          'INICIAR GRAN PREMIO',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ),
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Esperando a que el anfitrión inicie la carrera...',
                        style: TextStyle(color: Colors.grey, fontSize: 15),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class RoomService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final _random = Random();

  String _generateRoomCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    return List.generate(4, (_) => chars[_random.nextInt(chars.length)]).join();
  }

  Future<String> createRoom({
    required int carColorValue,
    required int driverNumber,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('Debes iniciar sesión.');

    final code = _generateRoomCode();
    final roomRef = _firestore.collection('rooms').doc(code);

    await roomRef.set({
      'code': code,
      'hostUid': user.uid,
      'status': 'waiting',
      'createdAt': FieldValue.serverTimestamp(),
    });

    await roomRef.collection('players').doc(user.uid).set({
      'username': user.displayName ?? 'Piloto',
      'carColor': carColorValue,
      'driverNumber': driverNumber,
      'progress': 0.0,
      'finished': false,
      'totalTimeMs': null,
      'joinedAt': FieldValue.serverTimestamp(),
    });

    return code;
  }

  Future<void> joinRoom({
    required String code,
    required int carColorValue,
    required int driverNumber,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('Debes iniciar sesión.');

    final normalizedCode = code.trim().toUpperCase();
    final roomRef = _firestore.collection('rooms').doc(normalizedCode);
    final roomSnap = await roomRef.get();

    if (!roomSnap.exists) {
      throw Exception('No existe una sala con el código $normalizedCode.');
    }

    final data = roomSnap.data() as Map<String, dynamic>;
    if (data['status'] != 'waiting') {
      throw Exception('Esa carrera ya inició.');
    }

    await roomRef.collection('players').doc(user.uid).set({
      'username': user.displayName ?? 'Piloto',
      'carColor': carColorValue,
      'driverNumber': driverNumber,
      'progress': 0.0,
      'finished': false,
      'totalTimeMs': null,
      'joinedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> startRace(String code) async {
    await _firestore.collection('rooms').doc(code).update({
      'status': 'racing',
      'startedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updatePlayerProgress(String code, double progress) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    await _firestore
        .collection('rooms')
        .doc(code)
        .collection('players')
        .doc(uid)
        .update({
      'progress': progress.clamp(0.0, 1.0),
    });
  }

  Future<void> finishPlayerRace(String code, int totalTimeMs) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    await _firestore
        .collection('rooms')
        .doc(code)
        .collection('players')
        .doc(uid)
        .update({
      'progress': 1.0,
      'finished': true,
      'totalTimeMs': totalTimeMs,
    });
  }

  Future<void> leaveRoom(String code) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    await _firestore
        .collection('rooms')
        .doc(code)
        .collection('players')
        .doc(uid)
        .delete();
  }

  Stream<DocumentSnapshot> getRoomStream(String code) {
    return _firestore.collection('rooms').doc(code).snapshots();
  }

  Stream<QuerySnapshot> getPlayersStream(String code) {
    return _firestore
        .collection('rooms')
        .doc(code)
        .collection('players')
        .orderBy('joinedAt')
        .snapshots();
  }
}
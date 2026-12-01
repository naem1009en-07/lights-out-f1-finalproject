import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class ScoreService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Future<bool> recordReactionTime(int reactionMs) async {
    final user = _auth.currentUser;
    if (user == null || reactionMs < 50 || reactionMs > 10000) return false;

    final userRef = _firestore.collection('users').doc(user.uid);
    bool isNewRecord = false;

    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(userRef);

      if (!snapshot.exists) {
        transaction.set(userRef, {
          'username': user.displayName ?? 'Piloto',
          'bestTimeMs': reactionMs,
          'attemptsCount': 1,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        isNewRecord = true;
        return;
      }

      final data = snapshot.data()!;
      final currentBest = data['bestTimeMs'] as int?;
      final currentAttempts = (data['attemptsCount'] as int?) ?? 0;

      if (currentBest == null || reactionMs < currentBest) {
        isNewRecord = true;
        transaction.update(userRef, {
          'bestTimeMs': reactionMs,
          'attemptsCount': currentAttempts + 1,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        transaction.update(userRef, {
          'attemptsCount': currentAttempts + 1,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });

    return isNewRecord;
  }

  Stream<DocumentSnapshot>? getUserProfileStream() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return null;
    return _firestore.collection('users').doc(uid).snapshots();
  }

  Stream<QuerySnapshot> getTop10Stream() {
    return _firestore
        .collection('users')
        .where('bestTimeMs', isGreaterThan: 0)
        .orderBy('bestTimeMs', descending: false)
        .limit(10)
        .snapshots();
  }
}
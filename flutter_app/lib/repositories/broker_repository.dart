import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/broker_connection.dart';

// ── Exceptions ────────────────────────────────────────────────────────────────

class BrokerVerificationException implements Exception {
  const BrokerVerificationException(this.message);
  final String message;
  @override
  String toString() => 'BrokerVerificationException: $message';
}

/// Thrown when the price server responds with { requires_oauth: true }.
/// Credentials have been saved successfully — the user just needs to complete
/// the OAuth login step (WebView flow) before the connection is active.
class OAuthRequiredException implements Exception {
  const OAuthRequiredException(this.brokerId);
  final String brokerId;
  @override
  String toString() => 'OAuthRequiredException: $brokerId requires OAuth login';
}

// ── Abstract interface ────────────────────────────────────────────────────────

abstract class BrokerRepository {
  /// Real-time stream of all broker connections for [uid].
  Stream<List<BrokerConnection>> watchConnections(String uid);

  /// Writes broker credentials to Firestore and then calls the price server
  /// to verify them. Throws [BrokerVerificationException] on verify failure.
  Future<void> saveAndVerify(String uid, BrokerConnectionInput input);

  /// Removes a broker connection document from Firestore.
  Future<void> deleteConnection(String uid, String brokerId);

  /// Re-runs the price server verify call for an existing connection and
  /// updates [is_connected] + [last_verified_at] in Firestore.
  Future<void> reverify(String uid, String brokerId);

  /// Returns the raw Firestore credential map for a broker, or null if the
  /// document does not exist. Used to pre-populate the reconfigure form.
  Future<Map<String, dynamic>?> fetchRawCredentials(String uid, String brokerId);
}

// ── Implementation ────────────────────────────────────────────────────────────

class BrokerRepositoryImpl implements BrokerRepository {
  BrokerRepositoryImpl({
    required FirebaseFirestore firestore,
    String? priceServerUrl,
  })  : _firestore = firestore,
        _priceServerUrl = priceServerUrl ??
            const String.fromEnvironment(
              'PRICE_SERVER_URL',
              defaultValue: 'http://31.172.87.141:3002',
            );

  final FirebaseFirestore _firestore;
  final String _priceServerUrl;

  static const Duration _timeout = Duration(seconds: 20);

  // ── Firestore path ─────────────────────────────────────────────────────────

  CollectionReference<Map<String, dynamic>> _connectionsRef(String uid) =>
      _firestore
          .collection('users')
          .doc(uid)
          .collection('broker_connections');

  // ── watchConnections ───────────────────────────────────────────────────────

  @override
  Stream<List<BrokerConnection>> watchConnections(String uid) {
    return _connectionsRef(uid).snapshots().map(
          (snap) => snap.docs
              .map(BrokerConnection.fromFirestore)
              .toList(),
        );
  }

  // ── saveAndVerify ──────────────────────────────────────────────────────────

  @override
  Future<void> saveAndVerify(String uid, BrokerConnectionInput input) async {
    final docRef = _connectionsRef(uid).doc(input.broker.id);

    // 1. Write credentials to Firestore (is_connected = false until verified).
    await docRef.set(input.toFirestore(), SetOptions(merge: true));
    final savedData = input.toFirestore();
    debugPrint('[BrokerRepository] Credentials saved for ${input.broker.id}: keys=${savedData.keys.toList()}');
    debugPrint('[BrokerRepository] totp_secret present: ${savedData.containsKey('totp_secret') && (savedData['totp_secret'] as String?)?.isNotEmpty == true}');

    // 2. Ask the price server to verify the credentials.
    try {
      await _callVerify(uid: uid, brokerId: input.broker.id);
    } on OAuthRequiredException {
      // Credentials saved — OAuth login still needed. Do NOT mark is_connected
      // false; just surface the exception so the UI can show step 2.
      rethrow;
    } catch (e) {
      // Any real failure: mark as not connected and bubble up.
      await docRef.update({'is_connected': false});
      rethrow;
    }

    // 3. Mark connected + record verification timestamp.
    await docRef.update({
      'is_connected':     true,
      'last_verified_at': FieldValue.serverTimestamp(),
    });
    debugPrint('[BrokerRepository] Verified ${input.broker.id} for user $uid');
  }

  // ── fetchRawCredentials ────────────────────────────────────────────────────

  @override
  Future<Map<String, dynamic>?> fetchRawCredentials(String uid, String brokerId) async {
    final snap = await _connectionsRef(uid).doc(brokerId).get();
    if (!snap.exists) return null;
    return snap.data();
  }

  // ── deleteConnection ───────────────────────────────────────────────────────

  @override
  Future<void> deleteConnection(String uid, String brokerId) async {
    await _connectionsRef(uid).doc(brokerId).delete();
    debugPrint('[BrokerRepository] Deleted $brokerId for user $uid');
  }

  // ── reverify ───────────────────────────────────────────────────────────────

  @override
  Future<void> reverify(String uid, String brokerId) async {
    final docRef = _connectionsRef(uid).doc(brokerId);

    try {
      await _callVerify(uid: uid, brokerId: brokerId);
    } on OAuthRequiredException {
      // Token has expired — credentials are still valid but OAuth login is
      // needed again. Do not mark is_connected false; surface to the caller.
      rethrow;
    } catch (e) {
      await docRef.update({'is_connected': false});
      rethrow;
    }

    await docRef.update({
      'is_connected':     true,
      'last_verified_at': FieldValue.serverTimestamp(),
    });
    debugPrint('[BrokerRepository] Re-verified $brokerId for user $uid');
  }

  // ── _callVerify ────────────────────────────────────────────────────────────

  /// Calls `POST /broker/verify` on the price server.
  ///
  /// The server reads the credentials from Firestore itself (using Admin SDK),
  /// so we only pass uid + brokerId — no credentials travel over this call.
  Future<void> _callVerify({
    required String uid,
    required String brokerId,
  }) async {
    final brokerType = BrokerType.fromId(brokerId);
    final verifyPath = brokerType?.verifyPath ?? '/broker/verify';
    final token = await _getIdToken();

    debugPrint('[BrokerRepository] calling $verifyPath uid=$uid token=${token.substring(0, 20)}...');

    final res = await http
        .post(
          Uri.parse('$_priceServerUrl$verifyPath'),
          headers: {
            'Content-Type':  'application/json',
            'Accept':        'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({'uid': uid, 'brokerId': brokerId}),
        )
        .timeout(_timeout);

    debugPrint('[BrokerRepository] /broker/verify → ${res.statusCode} body=${res.body}');

    if (res.statusCode >= 400) {
      String message = 'HTTP ${res.statusCode}';
      try {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        message = body['error'] as String? ?? message;
      } catch (_) {}
      throw BrokerVerificationException(message);
    }

    late Map<String, dynamic> body;
    try {
      body = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw const BrokerVerificationException('Invalid response from server');
    }

    final success = body['success'] as bool? ?? false;
    if (!success) {
      // Server signals that credentials are valid but OAuth login is still
      // needed (e.g. Zerodha / Fyers first-time setup).
      final requiresOAuth = body['requires_oauth'] as bool? ?? false;
      if (requiresOAuth) throw OAuthRequiredException(brokerId);
      final error = body['error'] as String? ?? 'Verification failed';
      throw BrokerVerificationException(error);
    }
  }

  // ── _getIdToken ────────────────────────────────────────────────────────────

  Future<String> _getIdToken() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const BrokerVerificationException('No authenticated user');
    }
    final token = await user.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw const BrokerVerificationException('Empty Firebase ID token');
    }
    return token;
  }
}

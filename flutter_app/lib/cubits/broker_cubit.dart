import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../models/broker_connection.dart';
import '../repositories/broker_repository.dart';
import '../repositories/user_repository.dart';

part 'broker_state.dart';

/// Cubit that manages the user's broker connections.
///
/// Lifecycle:
///   - Created in [_SessionManager] when the user logs in (with a real uid).
///   - Replaced with an idle instance (uid = '') on logout.
///   - The [watchConnections] Firestore stream drives the loaded state.
///   - The [watchActiveBrokerId] user-doc stream drives [activeBrokerId] in
///     [BrokerLoaded] so the UI always reflects the latest preference.
///
/// Usage:
/// ```dart
/// context.read<BrokerCubit>().save(uid, input);
/// context.read<BrokerCubit>().delete(uid, brokerId);
/// context.read<BrokerCubit>().setActiveBroker('upstox');
/// ```
class BrokerCubit extends Cubit<BrokerState> {
  BrokerCubit({
    required BrokerRepository brokerRepository,
    required UserRepository userRepository,
    required String userId,
  })  : _repository = brokerRepository,
        _userRepository = userRepository,
        _userId = userId,
        super(const BrokerInitial());

  final BrokerRepository _repository;
  final UserRepository _userRepository;
  final String _userId;

  StreamSubscription<List<BrokerConnection>>? _sub;
  StreamSubscription<String?>? _activeSub;

  // Keep latest values so we can combine them on each update.
  List<BrokerConnection> _latestConnections = [];
  String? _latestActiveBrokerId;

  // ── load ───────────────────────────────────────────────────────────────────

  /// Start streaming broker connections and the active broker preference.
  /// Safe to call multiple times — cancels any existing subscriptions first.
  void load() {
    if (_userId.isEmpty) return; // idle instance — nothing to stream

    emit(const BrokerLoading());
    _sub?.cancel();
    _activeSub?.cancel();

    // Stream 1: broker_connections subcollection
    _sub = _repository.watchConnections(_userId).listen(
      (connections) {
        if (isClosed) return;
        _latestConnections = connections;
        emit(BrokerLoaded(
          connections: _latestConnections,
          activeBrokerId: _latestActiveBrokerId,
        ));
      },
      onError: (Object error) {
        if (isClosed) return;
        emit(BrokerError(error.toString()));
      },
    );

    // Stream 2: users/{uid}.active_broker_id field
    _activeSub = _userRepository.watchActiveBrokerId(_userId).listen(
      (activeBrokerId) {
        if (isClosed) return;
        _latestActiveBrokerId = activeBrokerId;
        // Only re-emit if we already have connection data.
        if (state is BrokerLoaded || state is BrokerSaving) {
          emit(BrokerLoaded(
            connections: _latestConnections,
            activeBrokerId: _latestActiveBrokerId,
          ));
        }
      },
      onError: (_) {/* ignore — active_broker_id is optional */},
    );
  }

  // ── save ───────────────────────────────────────────────────────────────────

  /// Save new credentials and verify with the price server.
  Future<void> save(BrokerConnectionInput input) async {
    if (_userId.isEmpty) return;

    final previous = state.connections;
    emit(BrokerSaving(connections: previous));

    try {
      await _repository.saveAndVerify(_userId, input);
      if (isClosed) return;
      emit(const BrokerSaveSuccess());
    } on OAuthRequiredException {
      // Credentials are saved; the UI's _OAuthForm will show the WebView
      // login step. Treat this the same as a successful save.
      if (isClosed) return;
      emit(const BrokerSaveSuccess());
    } on BrokerVerificationException catch (e) {
      if (isClosed) return;
      emit(BrokerSaveFailed(message: e.message, connections: previous));
    } catch (e) {
      if (isClosed) return;
      emit(BrokerSaveFailed(message: e.toString(), connections: previous));
    }
  }

  // ── delete ─────────────────────────────────────────────────────────────────

  /// Remove a broker connection. The Firestore stream update drives the UI.
  Future<void> delete(String brokerId) async {
    if (_userId.isEmpty) return;
    try {
      await _repository.deleteConnection(_userId, brokerId);
      // If the deleted broker was the active one, clear the preference.
      if (_latestActiveBrokerId == brokerId) {
        await _userRepository.setActiveBroker(_userId, '');
      }
    } catch (_) {}
  }

  // ── reverify ───────────────────────────────────────────────────────────────

  /// Re-run the price server verification for an existing connection.
  Future<void> reverify(String brokerId) async {
    if (_userId.isEmpty) return;

    final previous = state.connections;
    emit(BrokerSaving(connections: previous));

    try {
      await _repository.reverify(_userId, brokerId);
      if (isClosed) return;
      emit(const BrokerSaveSuccess());
    } on OAuthRequiredException {
      // Token expired — credentials still valid, need OAuth login again.
      // Emit success so the screen can open the reconfigure editor with
      // the OAuth step visible.
      if (isClosed) return;
      emit(const BrokerSaveSuccess());
    } on BrokerVerificationException catch (e) {
      if (isClosed) return;
      emit(BrokerSaveFailed(message: e.message, connections: previous));
    } catch (e) {
      if (isClosed) return;
      emit(BrokerSaveFailed(message: e.toString(), connections: previous));
    }
  }

  // ── setActiveBroker ────────────────────────────────────────────────────────

  /// Persist [brokerId] as the user's preferred execution broker.
  ///
  /// If the target broker has an expired token (OAuth/manual-token brokers),
  /// emits [BrokerSwitchNeedsRelogin] instead of switching — the UI must
  /// send the user through the reconnect flow first.
  ///
  /// For TOTP brokers (Angel One, Upstox, MStock, KotakNeo, Groww) the token
  /// is auto-refreshed server-side, so we always allow the switch.
  Future<void> setActiveBroker(String brokerId) async {
    if (_userId.isEmpty) return;

    // Find the connection in the latest snapshot
    final connection = _latestConnections.cast<BrokerConnection?>()
        .firstWhere((c) => c?.brokerId == brokerId, orElse: () => null);

    // If the target broker has a stale token, block the switch and tell the UI
    if (connection != null && connection.isTokenExpired) {
      emit(BrokerSwitchNeedsRelogin(
        connection:  connection,
        connections: _latestConnections,
      ));
      return;
    }

    try {
      await _userRepository.setActiveBroker(_userId, brokerId);
    } catch (_) {
      // Non-critical — the engine falls back to the priority chain.
    }
  }

  // ── fetchRawCredentials ────────────────────────────────────────────────────

  /// Fetches the raw Firestore credential map for [brokerId].
  /// Returns null if the doc doesn't exist.
  Future<Map<String, dynamic>?> fetchRawCredentials(String brokerId) async {
    if (_userId.isEmpty) return null;
    try {
      return await _repository.fetchRawCredentials(_userId, brokerId);
    } catch (_) {
      return null;
    }
  }

  // ── hasConnectedBroker ─────────────────────────────────────────────────────

  /// Convenience getter — true if at least one broker is currently connected.
  bool get hasConnectedBroker {
    if (state is BrokerLoaded) {
      return (state as BrokerLoaded).connections.any((c) => c.isConnected);
    }
    return false;
  }

  // ── close ──────────────────────────────────────────────────────────────────

  @override
  Future<void> close() {
    _sub?.cancel();
    _activeSub?.cancel();
    return super.close();
  }
}

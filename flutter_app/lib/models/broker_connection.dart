import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

// ── BrokerType ────────────────────────────────────────────────────────────────

/// Supported brokers. Add a new value here when expanding to more brokers.
enum BrokerType {
  angelOne,
  upstox;

  /// Human-readable display name.
  String get displayName => switch (this) {
        BrokerType.angelOne => 'Angel One',
        BrokerType.upstox => 'Upstox',
      };

  /// Firestore document ID for this broker.
  String get id => switch (this) {
        BrokerType.angelOne => 'angel_one',
        BrokerType.upstox => 'upstox',
      };

  /// Icon asset path for this broker.
  String get iconAsset => switch (this) {
        BrokerType.angelOne => 'assets/images/angel_one_logo.png',
        BrokerType.upstox => 'assets/images/upstox_logo.png',
      };

  static BrokerType? fromId(String id) => switch (id) {
        'angel_one' => BrokerType.angelOne,
        'upstox' => BrokerType.upstox,
        _ => null,
      };
}

// ── BrokerConnection ──────────────────────────────────────────────────────────

/// Represents a saved broker connection for a user.
///
/// Stored at: `users/{uid}/broker_connections/{broker_id}`
///
/// Sensitive fields (totpSecret, pin) are write-only — they are never
/// read back into this model. The model only tracks connection status and
/// the non-sensitive client ID so the UI can show who is connected.
class BrokerConnection extends Equatable {
  const BrokerConnection({
    required this.brokerId,
    required this.broker,
    required this.clientId,
    required this.isConnected,
    this.lastVerifiedAt,
    required this.createdAt,
  });

  /// Firestore document ID — same as [broker.id] (e.g. "angel_one").
  final String brokerId;

  final BrokerType broker;

  /// The broker's client/user ID (e.g. Angel One client code like "A123456").
  /// Not sensitive — safe to display in the UI.
  final String clientId;

  /// True when the price server has successfully verified the credentials.
  final bool isConnected;

  /// Timestamp of last successful credential verification by the price server.
  final DateTime? lastVerifiedAt;

  final DateTime createdAt;

  // ── Derived ────────────────────────────────────────────────────────────────

  String get displayName => broker.displayName;

  String get statusLabel => isConnected ? 'Connected' : 'Not connected';

  // ── fromFirestore ──────────────────────────────────────────────────────────

  factory BrokerConnection.fromFirestore(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    final brokerType = BrokerType.fromId(d['broker_id'] as String? ?? '');
    return BrokerConnection(
      brokerId:       d['broker_id']  as String? ?? doc.id,
      broker:         brokerType      ?? BrokerType.angelOne,
      clientId:       d['client_id']  as String? ?? '',
      isConnected:    d['is_connected'] as bool? ?? false,
      lastVerifiedAt: d['last_verified_at'] is Timestamp
          ? (d['last_verified_at'] as Timestamp).toDate()
          : null,
      createdAt: d['created_at'] is Timestamp
          ? (d['created_at'] as Timestamp).toDate()
          : DateTime.now(),
    );
  }

  // ── toFirestore ────────────────────────────────────────────────────────────

  /// Safe fields only — never includes totpSecret or pin.
  Map<String, dynamic> toFirestore() => {
        'broker_id':        brokerId,
        'client_id':        clientId,
        'is_connected':     isConnected,
        'last_verified_at': lastVerifiedAt != null
            ? Timestamp.fromDate(lastVerifiedAt!)
            : null,
        'created_at': Timestamp.fromDate(createdAt),
      };

  // ── copyWith ───────────────────────────────────────────────────────────────

  BrokerConnection copyWith({
    bool? isConnected,
    DateTime? lastVerifiedAt,
  }) =>
      BrokerConnection(
        brokerId:       brokerId,
        broker:         broker,
        clientId:       clientId,
        isConnected:    isConnected     ?? this.isConnected,
        lastVerifiedAt: lastVerifiedAt  ?? this.lastVerifiedAt,
        createdAt:      createdAt,
      );

  @override
  List<Object?> get props => [
        brokerId,
        broker,
        clientId,
        isConnected,
        lastVerifiedAt,
        createdAt,
      ];
}

// ── BrokerConnectionInput ─────────────────────────────────────────────────────

/// Input DTO used when saving a new or updated broker connection.
///
/// Angel One fields:
///   - clientId   : Angel One client code (e.g. "A123456")
///   - pin        : 4-digit MPIN
///   - totpSecret : base-32 TOTP secret from Angel One security settings
///   - apiKey     : the user's own SmartAPI app key (required for real orders)
///
/// Upstox fields:
///   - apiKey     : the user's Upstox app API key (required)
///   - pin        : the user's 6-digit Upstox PIN
///   - totpSecret : base-32 TOTP secret from Upstox security settings
///   - clientId   : not needed — the price server derives user_id after verify
class BrokerConnectionInput {
  const BrokerConnectionInput({
    required this.broker,
    required this.clientId,
    required this.totpSecret,
    required this.pin,
    this.apiKey,
  });

  final BrokerType broker;
  final String clientId;

  /// Optional Angel One SmartAPI app key belonging to THIS user's account.
  /// Required for real order execution in the user's own broker account:
  /// Angel One authorizes order placement only for the client that owns the
  /// API key, so per-user keys are the multi-account execution path. When
  /// empty, the platform key is used (works only for the platform owner's
  /// account — suitable for demos/paper flows).
  final String? apiKey;

  /// TOTP secret key (base-32 encoded) used by the price server to generate
  /// time-based OTPs for Angel One programmatic login.
  final String totpSecret;

  /// Angel One 4-digit MPIN.
  final String pin;

  Map<String, dynamic> toFirestore() => {
        'broker_id':    broker.id,
        'client_id':    clientId,
        if (apiKey != null && apiKey!.trim().isNotEmpty)
          'api_key':    apiKey!.trim(),
        'totp_secret':  totpSecret,
        'pin':          pin,
        'is_connected': false, // set to true by price server after verification
        'created_at':   Timestamp.fromDate(DateTime.now()),
        'updated_at':   FieldValue.serverTimestamp(),
      };
}

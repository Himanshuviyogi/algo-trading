import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

// ── BrokerAuthType ────────────────────────────────────────────────────────────

/// How a broker authenticates — drives which form fields are shown.
enum BrokerAuthType {
  /// API key + Client ID + PIN + TOTP (Angel One, Upstox, Alice Blue)
  totp,
  /// Access token or API key only — no TOTP (Dhan, MStock)
  tokenOnly,
  /// Two-step login with consumer key + TOTP (Kotak Neo)
  kotakStyle,
  /// Form-encoded login with vendor code + API secret (Shoonya)
  shoonyaStyle,
}

// ── BrokerType ────────────────────────────────────────────────────────────────

/// All supported brokers. Add a new value + metadata here to add a broker.
enum BrokerType {
  angelOne,
  upstox,
  dhan,
  aliceBlue,
  kotakNeo,
  mstock,
  shoonya;

  String get displayName => switch (this) {
        BrokerType.angelOne  => 'Angel One',
        BrokerType.upstox    => 'Upstox',
        BrokerType.dhan      => 'Dhan',
        BrokerType.aliceBlue => 'Alice Blue',
        BrokerType.kotakNeo  => 'Kotak Neo',
        BrokerType.mstock    => 'MStock',
        BrokerType.shoonya   => 'Shoonya',
      };

  String get id => switch (this) {
        BrokerType.angelOne  => 'angel_one',
        BrokerType.upstox    => 'upstox',
        BrokerType.dhan      => 'dhan',
        BrokerType.aliceBlue => 'alice_blue',
        BrokerType.kotakNeo  => 'kotak_neo',
        BrokerType.mstock    => 'mstock',
        BrokerType.shoonya   => 'shoonya',
      };

  String get iconAsset => switch (this) {
        BrokerType.angelOne  => 'assets/images/angel_one_logo.png',
        BrokerType.upstox    => 'assets/images/upstox_logo.png',
        BrokerType.dhan      => 'assets/images/dhan_logo.png',
        BrokerType.aliceBlue => 'assets/images/aliceblue_logo.png',
        BrokerType.kotakNeo  => 'assets/images/kotakneo_logo.png',
        BrokerType.mstock    => 'assets/images/mstock_logo.png',
        BrokerType.shoonya   => 'assets/images/shoonya_logo.png',
      };

  BrokerAuthType get authType => switch (this) {
        BrokerType.angelOne  => BrokerAuthType.totp,
        BrokerType.upstox    => BrokerAuthType.totp,
        BrokerType.aliceBlue => BrokerAuthType.totp,
        BrokerType.dhan      => BrokerAuthType.tokenOnly,
        BrokerType.mstock    => BrokerAuthType.tokenOnly,
        BrokerType.kotakNeo  => BrokerAuthType.kotakStyle,
        BrokerType.shoonya   => BrokerAuthType.shoonyaStyle,
      };

  /// Verify endpoint path on the price server.
  String get verifyPath => switch (this) {
        BrokerType.angelOne  => '/broker/verify',
        BrokerType.upstox    => '/broker/verify',
        BrokerType.dhan      => '/broker/verify/dhan',
        BrokerType.aliceBlue => '/broker/verify/alice_blue',
        BrokerType.kotakNeo  => '/broker/verify/kotak_neo',
        BrokerType.mstock    => '/broker/verify/mstock',
        BrokerType.shoonya   => '/broker/verify/shoonya',
      };

  static BrokerType? fromId(String id) => switch (id) {
        'angel_one'  => BrokerType.angelOne,
        'upstox'     => BrokerType.upstox,
        'dhan'       => BrokerType.dhan,
        'alice_blue' => BrokerType.aliceBlue,
        'kotak_neo'  => BrokerType.kotakNeo,
        'mstock'     => BrokerType.mstock,
        'shoonya'    => BrokerType.shoonya,
        _            => null,
      };
}

// ── BrokerConnection ──────────────────────────────────────────────────────────

class BrokerConnection extends Equatable {
  const BrokerConnection({
    required this.brokerId,
    required this.broker,
    required this.clientId,
    required this.isConnected,
    this.lastVerifiedAt,
    required this.createdAt,
  });

  final String brokerId;
  final BrokerType broker;
  final String clientId;
  final bool isConnected;
  final DateTime? lastVerifiedAt;
  final DateTime createdAt;

  String get displayName => broker.displayName;
  String get statusLabel => isConnected ? 'Connected' : 'Not connected';

  factory BrokerConnection.fromFirestore(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    final brokerType = BrokerType.fromId(d['broker_id'] as String? ?? '');
    return BrokerConnection(
      brokerId:       d['broker_id']    as String? ?? doc.id,
      broker:         brokerType        ?? BrokerType.angelOne,
      clientId:       d['client_id']    as String? ?? '',
      isConnected:    d['is_connected'] as bool?   ?? false,
      lastVerifiedAt: d['last_verified_at'] is Timestamp
          ? (d['last_verified_at'] as Timestamp).toDate()
          : null,
      createdAt: d['created_at'] is Timestamp
          ? (d['created_at'] as Timestamp).toDate()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'broker_id':        brokerId,
        'client_id':        clientId,
        'is_connected':     isConnected,
        'last_verified_at': lastVerifiedAt != null
            ? Timestamp.fromDate(lastVerifiedAt!)
            : null,
        'created_at': Timestamp.fromDate(createdAt),
      };

  BrokerConnection copyWith({bool? isConnected, DateTime? lastVerifiedAt}) =>
      BrokerConnection(
        brokerId:       brokerId,
        broker:         broker,
        clientId:       clientId,
        isConnected:    isConnected    ?? this.isConnected,
        lastVerifiedAt: lastVerifiedAt ?? this.lastVerifiedAt,
        createdAt:      createdAt,
      );

  @override
  List<Object?> get props =>
      [brokerId, broker, clientId, isConnected, lastVerifiedAt, createdAt];
}

// ── BrokerConnectionInput ─────────────────────────────────────────────────────

/// Input DTO for saving a new or updated broker connection.
/// Each broker stores only the fields it needs in Firestore.
class BrokerConnectionInput {
  const BrokerConnectionInput({
    required this.broker,
    // Shared / common
    this.clientId = '',
    this.apiKey,
    this.pin,
    this.totpSecret,
    // Dhan
    this.accessToken,
    // Kotak Neo
    this.consumerKey,
    this.consumerSecret,
    this.mobile,
    // Shoonya
    this.vendorCode,
    this.apiSecret,
  });

  final BrokerType broker;
  final String clientId;
  final String? apiKey;
  final String? pin;
  final String? totpSecret;
  final String? accessToken;
  final String? consumerKey;
  final String? consumerSecret;
  final String? mobile;
  final String? vendorCode;
  final String? apiSecret;

  Map<String, dynamic> toFirestore() {
    final base = <String, dynamic>{
      'broker_id':    broker.id,
      'is_connected': false,
      'created_at':   Timestamp.fromDate(DateTime.now()),
      'updated_at':   FieldValue.serverTimestamp(),
    };

    switch (broker) {
      case BrokerType.angelOne:
        base['client_id']   = clientId;
        base['totp_secret'] = totpSecret ?? '';
        base['pin']         = pin ?? '';
        if (apiKey != null && apiKey!.trim().isNotEmpty) {
          base['api_key'] = apiKey!.trim();
        }

      case BrokerType.upstox:
        base['api_key']     = apiKey ?? '';
        base['pin']         = pin ?? '';
        base['totp_secret'] = totpSecret ?? '';

      case BrokerType.dhan:
        base['client_id']    = clientId;
        base['access_token'] = accessToken ?? '';

      case BrokerType.aliceBlue:
        base['client_id']   = clientId;
        base['api_key']     = apiKey ?? '';
        base['totp_secret'] = totpSecret ?? '';

      case BrokerType.kotakNeo:
        base['consumer_key']    = consumerKey ?? '';
        base['consumer_secret'] = consumerSecret ?? '';
        base['mobile']          = mobile ?? '';
        base['pin']             = pin ?? '';
        base['totp_secret']     = totpSecret ?? '';

      case BrokerType.mstock:
        base['client_id'] = clientId;
        base['api_key']   = apiKey ?? '';

      case BrokerType.shoonya:
        base['client_id']   = clientId;
        base['pin']         = pin ?? '';
        base['totp_secret'] = totpSecret ?? '';
        base['vendor_code'] = vendorCode ?? '';
        base['api_secret']  = apiSecret ?? '';
    }

    return base;
  }
}

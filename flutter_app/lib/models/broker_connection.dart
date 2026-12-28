import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

// ── BrokerAuthType ────────────────────────────────────────────────────────────

/// How a broker authenticates — drives which form fields are shown.
enum BrokerAuthType {
  /// API key + Client ID + PIN + TOTP (Angel One, Upstox, Alice Blue)
  totp,
  /// Access token or API key only — no TOTP (Dhan, MStock, Groww)
  tokenOnly,
  /// Access token + UCC + mobile + MPIN + TOTP (Kotak Neo new API)
  kotakStyle,
  /// OAuth WebView flow — credentials saved first, then OAuth login (Zerodha, Fyers, Shoonya)
  oauth,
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
  shoonya,
  zerodha,
  fyers,
  groww;

  String get displayName => switch (this) {
        BrokerType.angelOne  => 'Angel One',
        BrokerType.upstox    => 'Upstox',
        BrokerType.dhan      => 'Dhan',
        BrokerType.aliceBlue => 'Alice Blue',
        BrokerType.kotakNeo  => 'Kotak Neo',
        BrokerType.mstock    => 'MStock',
        BrokerType.shoonya   => 'Shoonya',
        BrokerType.zerodha   => 'Zerodha',
        BrokerType.fyers     => 'Fyers',
        BrokerType.groww     => 'Groww',
      };

  String get id => switch (this) {
        BrokerType.angelOne  => 'angel_one',
        BrokerType.upstox    => 'upstox',
        BrokerType.dhan      => 'dhan',
        BrokerType.aliceBlue => 'alice_blue',
        BrokerType.kotakNeo  => 'kotak_neo',
        BrokerType.mstock    => 'mstock',
        BrokerType.shoonya   => 'shoonya',
        BrokerType.zerodha   => 'zerodha',
        BrokerType.fyers     => 'fyers',
        BrokerType.groww     => 'groww',
      };

  String get iconAsset => switch (this) {
        BrokerType.angelOne  => 'assets/images/angel_one_logo.png',
        BrokerType.upstox    => 'assets/images/upstox_logo.png',
        BrokerType.dhan      => 'assets/images/dhan_logo.png',
        BrokerType.aliceBlue => 'assets/images/aliceblue_logo.png',
        BrokerType.kotakNeo  => 'assets/images/kotakneo_logo.png',
        BrokerType.mstock    => 'assets/images/mstock_logo.png',
        BrokerType.shoonya   => 'assets/images/shoonya_logo.png',
        BrokerType.zerodha   => 'assets/images/zerodha_logo.png',
        BrokerType.fyers     => 'assets/images/fyers_logo.png',
        BrokerType.groww     => 'assets/images/groww_logo.png',
      };

  BrokerAuthType get authType => switch (this) {
        BrokerType.angelOne  => BrokerAuthType.totp,
        BrokerType.upstox    => BrokerAuthType.totp,
        BrokerType.aliceBlue => BrokerAuthType.oauth,
        BrokerType.dhan      => BrokerAuthType.tokenOnly,
        BrokerType.mstock    => BrokerAuthType.tokenOnly,
        BrokerType.groww     => BrokerAuthType.tokenOnly,
        BrokerType.kotakNeo  => BrokerAuthType.kotakStyle,
        BrokerType.shoonya   => BrokerAuthType.oauth,
        BrokerType.zerodha   => BrokerAuthType.oauth,
        BrokerType.fyers     => BrokerAuthType.oauth,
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
        BrokerType.zerodha   => '/broker/verify/zerodha',
        BrokerType.fyers     => '/broker/verify/fyers',
        BrokerType.groww     => '/broker/verify/groww',
      };

  static BrokerType? fromId(String id) => switch (id) {
        'angel_one'  => BrokerType.angelOne,
        'upstox'     => BrokerType.upstox,
        'dhan'       => BrokerType.dhan,
        'alice_blue' => BrokerType.aliceBlue,
        'kotak_neo'  => BrokerType.kotakNeo,
        'mstock'     => BrokerType.mstock,
        'shoonya'    => BrokerType.shoonya,
        'zerodha'    => BrokerType.zerodha,
        'fyers'      => BrokerType.fyers,
        'groww'      => BrokerType.groww,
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
    this.tokenExpiresAt,
    this.disconnectedReason,
    required this.createdAt,
  });

  final String brokerId;
  final BrokerType broker;
  final String clientId;
  final bool isConnected;
  final DateTime? lastVerifiedAt;
  /// Non-null only for OAuth/manual-token brokers (Zerodha, Fyers, Shoonya,
  /// Dhan, AliceBlue). Null for TOTP brokers that auto-refresh.
  final DateTime? tokenExpiresAt;
  /// Set by the server expiry sweep when it marks is_connected=false overnight.
  /// Value is 'token_expired' for overnight expiry, null for user-initiated
  /// disconnects or brokers that were never connected.
  final String? disconnectedReason;
  final DateTime createdAt;

  String get displayName => broker.displayName;
  String get statusLabel => isConnected ? 'Connected' : 'Not connected';

  /// True if the server marked this broker disconnected due to token expiry
  /// (as opposed to a user-initiated disconnect or a broker never connected).
  /// Used to show the broker in its own "needs reconnect" tier in the UI.
  bool get wasTokenExpired => disconnectedReason == 'token_expired';

  /// True if this broker has a fixed-expiry token that has already passed.
  /// TOTP brokers always return false (they auto-refresh).
  bool get isTokenExpired {
    if (tokenExpiresAt == null) return false;
    return DateTime.now().isAfter(tokenExpiresAt!);
  }

  factory BrokerConnection.fromFirestore(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    final brokerType = BrokerType.fromId(d['broker_id'] as String? ?? '');

    // token_expires_at is stored as ms epoch (int) in Firestore
    DateTime? tokenExpiresAt;
    final rawExpiry = d['token_expires_at'];
    if (rawExpiry is int && rawExpiry > 0) {
      tokenExpiresAt = DateTime.fromMillisecondsSinceEpoch(rawExpiry);
    }

    return BrokerConnection(
      brokerId:            d['broker_id']           as String? ?? doc.id,
      broker:              brokerType               ?? BrokerType.angelOne,
      clientId:            d['client_id']           as String? ?? '',
      isConnected:         d['is_connected']        as bool?   ?? false,
      tokenExpiresAt:      tokenExpiresAt,
      disconnectedReason:  d['disconnected_reason'] as String?,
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
        brokerId:           brokerId,
        broker:             broker,
        clientId:           clientId,
        isConnected:        isConnected    ?? this.isConnected,
        lastVerifiedAt:     lastVerifiedAt ?? this.lastVerifiedAt,
        tokenExpiresAt:     tokenExpiresAt,
        disconnectedReason: disconnectedReason,
        createdAt:          createdAt,
      );

  @override
  List<Object?> get props =>
      [brokerId, broker, clientId, isConnected, lastVerifiedAt,
       tokenExpiresAt, disconnectedReason, createdAt];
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
    this.password,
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
  final String? password;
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
        // OAuth: user saves app_code + api_secret first; user_session set by OAuth callback
        base['app_code']   = apiKey ?? '';      // apiKey field reused for app_code
        base['api_secret'] = apiSecret ?? '';

      case BrokerType.kotakNeo:
        // New Kotak Neo API: access_token from NEO app + UCC (client ID) +
        // mobile + MPIN (6-digit) + TOTP secret.
        // Explicitly delete old V1 fields (consumer_key / consumer_secret) so
        // stale data from before the API migration doesn't linger in Firestore.
        base['client_id']       = clientId;          // UCC / client code
        base['access_token']    = accessToken ?? ''; // static token from NEO app
        base['mobile']          = mobile ?? '';
        base['pin']             = pin ?? '';         // 6-digit MPIN
        base['totp_secret']     = totpSecret ?? '';
        base['consumer_key']    = FieldValue.delete();
        base['consumer_secret'] = FieldValue.delete();

      case BrokerType.mstock:
        base['client_id']   = clientId;
        base['api_key']     = apiKey ?? '';
        base['password']    = password ?? '';
        base['totp_secret'] = totpSecret?.trim() ?? '';

      case BrokerType.shoonya:
        // New OAuth API: app_key + secret_code saved first; susertoken set by OAuth callback
        base['app_key']     = apiKey ?? '';      // app_key from Shoonya portal
        base['secret_code'] = apiSecret ?? '';   // secret_code from Shoonya portal

      case BrokerType.zerodha:
        // OAuth: user saves api_key + api_secret first; access_token set by OAuth callback
        base['api_key']    = apiKey ?? '';
        base['api_secret'] = apiSecret ?? '';

      case BrokerType.fyers:
        // OAuth: user saves app_id + app_secret first; access_token set by OAuth callback
        base['app_id']     = clientId;    // Fyers uses app_id as the identifier
        base['app_secret'] = apiSecret ?? '';

      case BrokerType.groww:
        base['api_key']    = apiKey ?? '';
        base['api_secret'] = apiSecret ?? '';
    }

    return base;
  }
}

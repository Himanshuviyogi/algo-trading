import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

/// Per-plan feature/usage limits — mirrors `limits` on the
/// `subscription_plans` docs seeded from algoedge_subscription_plans.json.
class PlanLimits extends Equatable {
  const PlanLimits({
    this.customStrategies = 1,
    this.adminStrategies = 1,
    this.liveDeployments = 0,
    this.paperDeployments = 1,
    this.monthlyBacktests = 3,
    this.maxBacktestMonths = 1,
    this.brokerConnections = 1,
  });

  final int customStrategies;
  final int adminStrategies;
  final int liveDeployments;
  final int paperDeployments;
  final int monthlyBacktests;
  final int maxBacktestMonths;
  final int brokerConnections;

  /// Limits applied when the user has NO active subscription (free tier).
  static const PlanLimits free = PlanLimits(
    customStrategies: 1,
    adminStrategies: 0,
    liveDeployments: 0,
    paperDeployments: 1,
    monthlyBacktests: 3,
    maxBacktestMonths: 1,
    brokerConnections: 1,
  );

  factory PlanLimits.fromMap(Map<String, dynamic>? map) {
    if (map == null) return free;
    int v(String key, int fallback) => (map[key] as num?)?.toInt() ?? fallback;
    return PlanLimits(
      customStrategies:  v('customStrategies',  free.customStrategies),
      adminStrategies:   v('adminStrategies',   free.adminStrategies),
      liveDeployments:   v('liveDeployments',   free.liveDeployments),
      paperDeployments:  v('paperDeployments',  free.paperDeployments),
      monthlyBacktests:  v('monthlyBacktests',  free.monthlyBacktests),
      maxBacktestMonths: v('maxBacktestMonths', free.maxBacktestMonths),
      brokerConnections: v('brokerConnections',  free.brokerConnections),
    );
  }

  @override
  List<Object?> get props => [
        customStrategies, adminStrategies, liveDeployments,
        paperDeployments, monthlyBacktests, maxBacktestMonths,
        brokerConnections,
      ];
}

/// Boolean feature gates (strategyCloning, advancedReports, …).
/// Unknown keys default to false.
class PlanFeatureFlags extends Equatable {
  const PlanFeatureFlags(this._flags);

  final Map<String, bool> _flags;

  static const PlanFeatureFlags none = PlanFeatureFlags({});

  bool call(String key) => _flags[key] == true;

  factory PlanFeatureFlags.fromMap(Map<String, dynamic>? map) {
    if (map == null) return none;
    return PlanFeatureFlags(
      map.map((k, v) => MapEntry(k, v == true)),
    );
  }

  @override
  List<Object?> get props => [_flags];
}

/// Prices are stored in RUPEES (integers) under both numeric and camelCase keys.
class PlanPricing extends Equatable {
  const PlanPricing({
    required this.oneMonth,
    this.threeMonth = 0,
    required this.sixMonth,
    required this.oneYear,
  });

  /// Price in rupees (integer, e.g. 1999 = ₹1999).
  final int oneMonth;
  final int threeMonth;
  final int sixMonth;
  final int oneYear;

  static int _num(Map<String, dynamic> map, List<String> keys, [int d = 0]) {
    for (final k in keys) {
      final v = map[k];
      if (v is num) return v.toInt();
    }
    return d;
  }

  factory PlanPricing.fromMap(Map<String, dynamic> map) => PlanPricing(
        oneMonth:   _num(map, ['1_month', 'oneMonth']),
        threeMonth: _num(map, ['3_month', 'threeMonth']),
        sixMonth:   _num(map, ['6_month', 'sixMonth']),
        oneYear:    _num(map, ['1_year', 'oneYear']),
      );

  Map<String, dynamic> toMap() => {
        '1_month': oneMonth,
        '3_month': threeMonth,
        '6_month': sixMonth,
        '1_year': oneYear,
      };

  /// Price for a billing duration in months (1, 3, 6 or 12).
  int priceForMonths(int months) {
    switch (months) {
      case 3:  return threeMonth;
      case 6:  return sixMonth;
      case 12: return oneYear;
      default: return oneMonth;
    }
  }

  @override
  List<Object?> get props => [oneMonth, threeMonth, sixMonth, oneYear];
}

class SubscriptionPlan extends Equatable {
  const SubscriptionPlan({
    required this.id,
    required this.name,
    required this.category,
    required this.fcmTopic,
    required this.pricing,
    required this.features,
    required this.isActive,
    required this.createdAt,
    this.limits = PlanLimits.free,
    this.featureFlags = PlanFeatureFlags.none,
    this.isRecommended = false,
    this.sortOrder = 0,
    this.supportLevel = 'standard',
  });

  final String id;
  final String name;
  final String category;
  final String fcmTopic;
  final PlanPricing pricing;
  final List<String> features;
  final bool isActive;
  final DateTime createdAt;
  final PlanLimits limits;
  final PlanFeatureFlags featureFlags;
  final bool isRecommended;
  final int sortOrder;
  final String supportLevel;

  /// Convenience: monthly price in rupees.
  double get monthlyPrice => pricing.oneMonth.toDouble();

  factory SubscriptionPlan.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;

    // `features` may be a List (legacy labels) or a Map (feature flags).
    List<String> featureLabels;
    PlanFeatureFlags flags;
    final rawFeatures = data['features'];
    if (rawFeatures is Map) {
      flags = PlanFeatureFlags.fromMap(
          Map<String, dynamic>.from(rawFeatures));
      featureLabels = const [];
    } else if (rawFeatures is List) {
      featureLabels = List<String>.from(rawFeatures);
      flags = PlanFeatureFlags.fromMap(
          (data['feature_flags'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v)));
    } else {
      featureLabels = const [];
      flags = PlanFeatureFlags.fromMap(
          (data['feature_flags'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v)));
    }

    return SubscriptionPlan(
      id: doc.id,
      name: data['name'] as String? ?? doc.id,
      category: data['category'] as String? ?? '',
      fcmTopic: data['fcm_topic'] as String? ?? '',
      pricing: PlanPricing.fromMap(
          (data['pricing'] as Map<String, dynamic>?) ?? {}),
      features: featureLabels,
      isActive: data['is_active'] as bool? ?? true,
      limits: PlanLimits.fromMap(
          (data['limits'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v))),
      featureFlags: flags,
      isRecommended: data['is_recommended'] as bool? ?? false,
      sortOrder: (data['sort_order'] as num?)?.toInt() ?? 0,
      supportLevel: data['support_level'] as String? ?? 'standard',
      createdAt: data['created_at'] is Timestamp
          ? (data['created_at'] as Timestamp).toDate()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'name': name,
        'category': category,
        'fcm_topic': fcmTopic,
        'pricing': pricing.toMap(),
        'features': features,
        'limits': {
          'customStrategies': limits.customStrategies,
          'adminStrategies': limits.adminStrategies,
          'liveDeployments': limits.liveDeployments,
          'paperDeployments': limits.paperDeployments,
          'monthlyBacktests': limits.monthlyBacktests,
          'maxBacktestMonths': limits.maxBacktestMonths,
          'brokerConnections': limits.brokerConnections,
        },
        'is_active': isActive,
        'is_recommended': isRecommended,
        'sort_order': sortOrder,
        'created_at': Timestamp.fromDate(createdAt),
      };

  @override
  List<Object?> get props =>
      [id, name, category, fcmTopic, pricing, features, isActive, createdAt,
       limits, isRecommended, sortOrder];
}

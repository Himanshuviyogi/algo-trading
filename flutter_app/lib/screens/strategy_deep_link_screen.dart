import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'strategy_detail_screen.dart';

/// Loader screen for deep links into a strategy detail.
///
/// Route: `/strategy-detail-link?id=<docId>&uid=<userUid>&source=own|admin`
///
/// `source=own`   → loads `users/{uid}/strategies/{id}`
/// `source=admin` → loads `admin_strategies/{id}`
///
/// This exists because [StrategyDetailScreen] takes the full strategy doc
/// via constructor args, so it cannot be deep-linked by id alone.
class StrategyDeepLinkScreen extends StatefulWidget {
  const StrategyDeepLinkScreen({super.key, required this.docId, this.uid, this.source = 'own'});

  final String docId;
  final String? uid;
  final String source;

  @override
  State<StrategyDeepLinkScreen> createState() => _StrategyDeepLinkScreenState();
}

class _StrategyDeepLinkScreenState extends State<StrategyDeepLinkScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final isAdmin = widget.source == 'admin';
      final snap = isAdmin
          ? await FirebaseFirestore.instance
              .collection('admin_strategies')
              .doc(widget.docId)
              .get()
          : await FirebaseFirestore.instance
              .collection('users')
              .doc(widget.uid)
              .collection('strategies')
              .doc(widget.docId)
              .get();
      final data = snap.data();
      if (!mounted) return;
      if (data == null) {
        setState(() {
          _loading = false;
          _error = 'Strategy not found. It may have been deleted.';
        });
        return;
      }
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null || _data == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Strategy')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  _error ?? 'Strategy not found.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF6B7280)),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }
    return StrategyDetailScreen(
      docId: widget.docId,
      uid: widget.uid ?? '',
      isOwn: widget.source == 'own',
      data: _data!,
    );
  }
}

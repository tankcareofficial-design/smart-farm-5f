import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'cloud_tunnel.dart';

/// Firestore: devices/{id}.rpc {id, m, p, b, at}  ->  devices/{id}.res {id, s, b}
class FirestoreTunnelTransport implements TunnelTransport {
  FirestoreTunnelTransport(this.deviceId);

  final String deviceId;
  final _waiters = <String, Completer<TunnelReply>>{};
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sub;

  DocumentReference<Map<String, dynamic>> get _ref =>
      FirebaseFirestore.instance.doc('devices/$deviceId');

  void _listen() {
    _sub ??= _ref.snapshots().listen((snap) {
      final res = snap.data()?['res'];
      if (res is! Map) return;
      final id = res['id'];
      if (id is! String) return;
      final waiter = _waiters.remove(id);
      if (waiter == null || waiter.isCompleted) return;
      final s = res['s'];
      final b = res['b'];
      waiter.complete(TunnelReply(s is num ? s.toInt() : 502, b is String ? b : ''));
    }, onError: (Object _) {});
  }

  @override
  Future<TunnelReply> call({
    required String id,
    required String method,
    required String path,
    required String body,
    required Duration timeout,
  }) async {
    _listen();
    final waiter = Completer<TunnelReply>();
    _waiters[id] = waiter;
    try {
      // transaction: ถ้าโทรศัพท์ไม่มีเน็ตจะล้มเหลวทันที ไม่ค้างคิวไปส่งทีหลัง
      await FirebaseFirestore.instance.runTransaction((tx) async {
        tx.update(_ref, {
          'rpc': {
            'id': id,
            'm': method,
            'p': path,
            'b': body,
            'at': FieldValue.serverTimestamp(),
          },
        });
      }, timeout: const Duration(seconds: 15));
      return await waiter.future.timeout(timeout);
    } finally {
      _waiters.remove(id);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _sub = null;
  }
}

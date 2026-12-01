import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/cash_closure_model.dart';
class CashClosureService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  CollectionReference<Map<String, dynamic>> get _ref =>
      _db.collection('cash_closures');
  CollectionReference<Map<String, dynamic>> get _sales =>
      _db.collection('sales');
  CollectionReference<Map<String, dynamic>> get _orders =>
      _db.collection('orders');
  Future<String> openCashRegister({
    required String idBranch,
    required String idUser,
    required double initialCash,
    required DateTime openingDate,
    double? configuredInitialCash,
    String? initialCashComment,
  }) async {
    final branch = idBranch.trim();
    final user = idUser.trim();
    if (branch.isEmpty || user.isEmpty) {
      throw Exception(
        'No se identificó al usuario o la sucursal.',
      );
    }
    if (!initialCash.isFinite || initialCash < 0) {
      throw Exception('El efectivo inicial no es válido.');
    }
    if (configuredInitialCash != null &&
        (!configuredInitialCash.isFinite ||
            configuredInitialCash < 0)) {
      throw Exception('El efectivo configurado no es válido.');
    }
    final existing = await getOpenCashRegister(
      idBranch: branch,
      idUser: user,
    );
    if (existing != null) {
      throw Exception(
        'Ya tienes una caja abierta. Ciérrala antes de abrir otra.',
      );
    }
    final doc = _ref.doc();
    final closure = CashClosureModel(
      idClosure: doc.id,
      openingDate: openingDate,
      initialCash: initialCash,
      expectedCash: initialCash,
      idBranch: branch,
      idUsers: user,
      statusClosing: false,
      saleCount: 0,
    );
    final closureData = closure.toMap();
    closureData['configured_initial_cash'] =
        configuredInitialCash;
    closureData['initial_cash_comment'] =
        initialCashComment?.trim().isNotEmpty == true
            ? initialCashComment!.trim()
            : null;
    await doc.set(closureData);
    return doc.id;
  }
  Future<CashClosureModel?> getOpenCashRegister({
    required String idBranch,
    required String idUser,
  }) async {
    final branch = idBranch.trim();
    final user = idUser.trim();
    if (branch.isEmpty || user.isEmpty) return null;
    final snapshot = await _ref
        .where('id_users', isEqualTo: user)
        .where('status_closing', isEqualTo: false)
        .get();
    final matches = snapshot.docs.where((doc) {
      final data = doc.data();
      final savedBranch =
          data['id_branch']?.toString() ?? '';
      final savedUser =
          (data['id_users'] ?? data['id_user'])?.toString() ?? '';
      return savedBranch == branch && savedUser == user;
    }).toList();
    if (matches.isEmpty) return null;
    matches.sort((a, b) {
      final dateA = a.data()['opening_date'];
      final dateB = b.data()['opening_date'];
      final millisA = dateA is Timestamp
          ? dateA.millisecondsSinceEpoch
          : 0;
      final millisB = dateB is Timestamp
          ? dateB.millisecondsSinceEpoch
          : 0;
      return millisB.compareTo(millisA);
    });
    return CashClosureModel.fromFirestore(matches.first);
  }
  Future<String?> getOpenClosureId({
    required String idBranch,
    required String idUser,
  }) async {
    final closure = await getOpenCashRegister(
      idBranch: idBranch,
      idUser: idUser,
    );
    return closure?.idClosure;
  }
  Future<CashClosureModel?> getCashClosureById(
    String idClosure,
  ) async {
    if (idClosure.trim().isEmpty) return null;
    final doc = await _ref.doc(idClosure.trim()).get();
    if (!doc.exists) return null;
    return CashClosureModel.fromFirestore(doc);
  }
  Stream<List<CashClosureModel>> getCashClosures({
    String? idBranch,
  }) {
    return _ref.snapshots().map((snapshot) {
      final list = snapshot.docs
          .where((doc) {
            if (idBranch == null || idBranch.trim().isEmpty) {
              return true;
            }
            return doc.data()['id_branch']?.toString() ==
                idBranch.trim();
          })
          .map((doc) => CashClosureModel.fromFirestore(doc))
          .toList();
      list.sort(
        (a, b) => b.openingDate.compareTo(a.openingDate),
      );
      return list;
    });
  }
  Future<Map<String, dynamic>> calculateSalesSummary(String idClosure) async {
    final closure = await getCashClosureById(idClosure);
    if (closure == null) throw Exception('No se encontró la caja.');
    final snapshot = await _sales
    .where('id_branch', isEqualTo: closure.idBranch)
    .where('id_users', isEqualTo: closure.idUsers)
    .where('id_cash_closures', isEqualTo: idClosure.trim())
    .where('sale_status', isEqualTo: true)
    .get();
    final totals = <String, double>{};
    final saleDetails = <String, List<double>>{};
    final catalog = await _db.collection('payment_methods').get();
    final definitions = {for (final doc in catalog.docs) doc.id: doc.data()};
    final activeNames = <String>{};
    for (final data in definitions.values) {
      final name = (data['payment_methods_name'] ?? '').toString().trim();
      if (name.isNotEmpty && data['payment_methods_satatus'] == true) {
        activeNames.add(_methodKey(name));
      }
    }
    double cashSales = 0;
    double total = 0;
    for (final doc in snapshot.docs) {
      final data = doc.data();
      total += _toDouble(data['total_sale']);
      final perSale = <String, double>{};
      final methods = data['payment_method'];
      if (methods is! List) continue;
      for (final item in methods) {
        if (item is! Map) continue;
        final id = (item['id_payment_methods'] ?? '').toString().trim();
        final definition = definitions[id];
        final name = _resolvePaymentName(item, definition);
        final amount = _toDouble(item['amount']);
        totals[name] = (totals[name] ?? 0) + amount;
        perSale[name] = (perSale[name] ?? 0) + amount;
        if (_isCashPayment(item, definition, name)) cashSales += amount;
      }
      for (final entry in perSale.entries) {
        saleDetails.putIfAbsent(entry.key, () => <double>[]).add(entry.value);
      }
    }
    final now = closure.closingDate ?? DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    final next = DateTime(now.year, now.month, now.day + 1);
   final daily = await _sales
    .where('id_branch', isEqualTo: closure.idBranch)
    .where('id_users', isEqualTo: closure.idUsers)
    .where('sale_status', isEqualTo: true)
    .get();
    double dailyTotal = 0;
    for (final doc in daily.docs) {
      final data = doc.data();
      final date = data['sale_data'];
      if (data['sale_status'] != true || data['id_users'] != closure.idUsers || date is! Timestamp) continue;
      final time = date.toDate();
      if (!time.isBefore(day) && time.isBefore(next)) dailyTotal += _toDouble(data['total_sale']);
    }
    final orders = await calculateOrderPaymentsSummary(idClosure);
    final orderMethods = Map<String, double>.from(orders['payment_methods'] as Map);
    for (final name in activeNames) {
      totals.putIfAbsent(name, () => 0.0);
      orderMethods.putIfAbsent(name, () => 0.0);
    }
    return {
      'total_sale': total, 'cash_sale': cashSales,
      'sale_count': snapshot.docs.length, 'daily_total_sale': dailyTotal,
      'sale_payment_details': saleDetails,
      'sale_payment_methods': totals, 'order_payment_methods': orderMethods,
      'cash_order': orders['cash_received'],
      'total_order': orders['total_received'],
    };
  }
  String _resolvePaymentName(Map payment, Map<String, dynamic>? definition) {
    final current = (definition?['payment_methods_name'] ?? '').toString().trim();
    if (current.isNotEmpty) return _methodKey(current);
    return _methodKey((payment['payment_methods_name'] ?? payment['name']
     ?? payment['payment_method'] ?? '').toString());
  }

  bool _isCashPayment(Map payment, Map<String, dynamic>? definition, String name) {
    final flag = payment['is_cash'] ?? definition?['is_cash'];
    if (flag is bool) return flag;
    final savedName = _methodKey((payment['payment_methods_name'] ?? payment['name'] ?? '').toString());
    return name == 'efectivo' || savedName == 'efectivo';
  }

  String _methodKey(String name) => name.trim().isEmpty ? 'método no identificado' : name.trim().toLowerCase();
  Future<Map<String, double>> calculatePaymentMethodSummary(String idClosure) async {
    final summary = await calculateSalesSummary(idClosure);
    return Map<String, double>.from(summary['sale_payment_methods'] as Map);
  }
  Future<Map<String, dynamic>> calculateOrderPaymentsSummary(
    String idClosure,
  ) async {
    final closure = await getCashClosureById(idClosure);
    if (closure == null) {
      throw Exception('No se encontró la caja.');
    }
    final start = closure.openingDate;
    final end = closure.closingDate ?? DateTime.now();
    final userId = closure.idUsers.trim();
    final branchId = closure.idBranch.trim();
    final methodsSnapshot =
        await _db.collection('payment_methods').get();
    final definitions = {for (final doc in methodsSnapshot.docs) doc.id: doc.data()};
    double cashReceived = 0;
    final totals = <String, double>{};
    final orderIds = <String>[];
    final orderDetails = <String, List<double>>{};
    final perOrder = <String, double>{};
    double totalReceived = 0;
    bool inPeriod(dynamic value) {
      DateTime? date;
      if (value is Timestamp) {
        date = value.toDate();
      } else if (value is DateTime) {
        date = value;
      }
      if (date == null) return false;
      return !date.isBefore(start) && !date.isAfter(end);
    }
    double addMethods(dynamic value) {
      if (value is! List) return 0;
      double subtotal = 0;
      for (final item in value) {
        if (item is! Map) continue;
        final amount = _toDouble(item['amount']);
        if (!amount.isFinite || amount <= 0) continue;
        final id = (item['id_payment_methods'] ?? '').toString().trim();
        final definition = definitions[id];
        final name = _resolvePaymentName(item, definition);
        if (_isCashPayment(item, definition, name)) cashReceived += amount;
        totals[name] = (totals[name] ?? 0) + amount;
        perOrder[name] = (perOrder[name] ?? 0) + amount;
        subtotal += amount;
      }
      return subtotal;
    }
   final snapshot = await _orders
    .where('id_branches', isEqualTo: branchId)
    .get();
    for (final doc in snapshot.docs) {
      final order = doc.data();
      final branchValue = order['id_branches'];
      final orderBranch = branchValue is DocumentReference
          ? branchValue.id
          : branchValue is Map
              ? (branchValue['id_branches'] ??
                      branchValue['id'] ??
                      '')
                  .toString()
                  .trim()
              : (branchValue ?? '').toString().trim();
      if (orderBranch != branchId) continue;
      perOrder.clear();
      double receivedForOrder = 0;
      final initialUser = (
        order['initial_payment_registered_by_id'] ??
        order['id_users'] ??
        ''
      ).toString().trim();
      final initialDate =
          order['initial_payment_registered_at'] ??
          order['created_at'];
      if (initialUser == userId && inPeriod(initialDate)) {
        final initialMethods =
            order['initial_payment_methods'] ??
            order['payment_method'];
        receivedForOrder += addMethods(initialMethods);
      }
      final history = order['delivery_payment_history'];
      if (history is List) {
        for (final entry in history) {
          if (entry is! Map) continue;
          final paymentUser =
              (entry['registered_by_id'] ?? '')
                  .toString()
                  .trim();
          if (paymentUser != userId) continue;
          if (!inPeriod(entry['registered_at'])) continue;
          receivedForOrder +=
              addMethods(entry['payment_methods']);
        }
      }
      if (receivedForOrder > 0) {
        orderIds.add(doc.id);
        for (final entry in perOrder.entries) {
          orderDetails.putIfAbsent(entry.key, () => <double>[]).add(entry.value);
        }
        totalReceived += receivedForOrder;
      }
    }
    for (final definition in definitions.values) {
      final name = (definition['payment_methods_name'] ?? '').toString().trim();
      if (name.isNotEmpty && definition['payment_methods_satatus'] == true) {
        totals.putIfAbsent(_methodKey(name), () => 0.0);
      }
    }
    return {
      'order_payment_details': orderDetails,
      'order_count': orderIds.length,
      'order_ids': orderIds,
      'total_received': totalReceived,
      'cash_received': cashReceived,
      'payment_methods': totals,
    };
  }
  double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) {
      return double.tryParse(
            value.replaceAll(',', '').trim(),
          ) ??
          0;
    }
    return 0;
  }
  Future<void> closeCashRegister({
    required String idClosure,
    required double recordedCash,
    String? closingComment,
  }) async {
    final id = idClosure.trim();
    if (id.isEmpty) {
      throw Exception(
        'No se identificó la caja que deseas cerrar.',
      );
    }
    if (!recordedCash.isFinite || recordedCash < 0) {
      throw Exception('El efectivo contado no es válido.');
    }
    final docRef = _ref.doc(id);
    await _db.runTransaction((transaction) async {
      final doc = await transaction.get(docRef);
      if (!doc.exists) {
        throw Exception('La caja no existe.');
      }
      final data = doc.data()!;
      if (data['status_closing'] == true) {
        throw Exception('Esta caja ya fue cerrada.');
      }
      final summary = await calculateSalesSummary(id);
      summary.remove('sale_payment_details');
      final expectedCash = _toDouble(data['initial_cash']) + _toDouble
      (summary['cash_sale']) + _toDouble(summary['cash_order']);
      final difference = ((recordedCash - expectedCash) * 100).round() / 100;
      if (difference < 0 && (closingComment?.trim().isEmpty ?? true)) {
        throw Exception('Escribe el motivo del faltante de efectivo.');
      }
      transaction.update(docRef, {
        'closing_date': Timestamp.now(),
        ...summary,
        'expected_cash': expectedCash,
        'recorded_cash': recordedCash,
        'difference': difference,
        'closing_comment':
            closingComment?.trim().isNotEmpty == true
                ? closingComment!.trim()
                : null,
        'status_closing': true,
      });
    });
  }
}

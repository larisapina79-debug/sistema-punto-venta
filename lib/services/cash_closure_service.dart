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
      
  Future<double> _cashFromSale(Map<String, dynamic> sale) async {
    final methods = sale['payment_method'];
    if (methods is! List) return 0;
    double total = 0;
    for (final raw in methods) {
      if (raw is! Map) continue;
      var name = (raw['payment_methods_name'] ?? '').toString().trim();
      final methodId = (raw['id_payment_methods'] ?? '').toString().trim();
      if (name.isEmpty && methodId.isNotEmpty) {
        final method = await _db.collection('payment_methods').doc(methodId).get();
        name = (method.data()?['payment_methods_name'] ?? '').toString().trim();
      }
      if (name.toLowerCase() == 'efectivo') {
        total += _toDouble(raw['amount']);
      }
    }
    return total;
  }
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
      expectedCash: configuredInitialCash ?? initialCash,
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

  Future<Map<String, dynamic>> calculateSalesSummary(
    String idClosure,
  ) async {
    final id = idClosure.trim();
    if (id.isEmpty) {
      throw Exception('No se identificó la caja.');
    }
    final snapshot = await _sales
        .where('id_cash_closures', isEqualTo: id)
        .where('sale_status', isEqualTo: true)
        .get();
    double totalSale = 0;
    double cashSale = 0;
    int saleCount = 0;

    for (final doc in snapshot.docs) {
      final data = doc.data();
      totalSale += _toDouble(data['total_sale']);
      cashSale += await _cashFromSale(data);
      saleCount++;
    }
    return {
      'total_sale': totalSale,
      'cash_sale': cashSale,
      'sale_count': saleCount,
    };
  }

  Future<Map<String, double>> calculatePaymentMethodSummary(
    String idClosure,
  ) async {
    final id = idClosure.trim();
    if (id.isEmpty) {
      throw Exception('No se identificó la caja.');
    }
    final salesSnapshot = await _sales
        .where('id_cash_closures', isEqualTo: id)
        .where('sale_status', isEqualTo: true)
        .get();
    final paymentMethodsRef = _db.collection('payment_methods');
    final Map<String, double> totals = {};
    final Set<String> paymentMethodIds = {};
    for (final saleDoc in salesSnapshot.docs) {
      final sale = saleDoc.data();
      final methods = sale['payment_method'];
      if (methods is! List) continue;
      for (final item in methods) {
        if (item is! Map) continue;
        final methodId =
            item['id_payment_methods']?.toString().trim() ?? '';
        if (methodId.isNotEmpty) {
          paymentMethodIds.add(methodId);
        }
      }
    }
    final Map<String, String> methodNames = {};
    await Future.wait(
      paymentMethodIds.map((methodId) async {
        final methodDoc =
            await paymentMethodsRef.doc(methodId).get();
        if (methodDoc.exists) {
          final methodData = methodDoc.data();
          methodNames[methodId] =
              methodData?['payment_methods_name']?.toString() ??
                  'Método de pago';
        } else {
          methodNames[methodId] = 'Método de pago';
        }
      }),
    );
    for (final saleDoc in salesSnapshot.docs) {
      final sale = saleDoc.data();
      final methods = sale['payment_method'];
      if (methods is! List) continue;
      for (final item in methods) {
        if (item is! Map) continue;
        final methodId =
            item['id_payment_methods']?.toString().trim() ?? '';
        if (methodId.isEmpty) continue;
        final amount = _toDouble(item['amount']);
        if (!amount.isFinite) continue;
        final methodName =
            methodNames[methodId] ?? 'Método de pago';
        final normalizedName = methodName.trim().isEmpty
            ? 'Método de pago'
            : methodName.trim();
        totals[normalizedName] =
            (totals[normalizedName] ?? 0) + amount;
      }
    }
    return totals;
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
    final methodNames = <String, String>{};
    for (final doc in methodsSnapshot.docs) {
      final name =
          (doc.data()['payment_methods_name'] ?? '')
              .toString()
              .trim();
      if (name.isNotEmpty) {
        methodNames[doc.id] = name;
      }
    }
    final totals = <String, double>{};
    final orderIds = <String>[];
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
    String resolveMethod(Map payment) {
      final id =
          (payment['id_payment_methods'] ?? '')
              .toString()
              .trim();
      if (id.isNotEmpty && methodNames.containsKey(id)) {
        return methodNames[id]!;
      }
      final name = (
        payment['payment_methods_name'] ??
        payment['name'] ??
        payment['payment_method'] ??
        ''
      ).toString().trim();
      return name.isNotEmpty
          ? name
          : 'Método no identificado';
    }
    double addMethods(dynamic value) {
      if (value is! List) return 0;
      double subtotal = 0;
      for (final item in value) {
        if (item is! Map) continue;
        final amount = _toDouble(item['amount']);
        if (!amount.isFinite || amount <= 0) continue;
        final name = resolveMethod(item);
        totals[name] = (totals[name] ?? 0) + amount;
        subtotal += amount;
      }
      return subtotal;
    }
    final snapshot = await _orders.get();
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
        totalReceived += receivedForOrder;
      }
    }
    return {
      'order_count': orderIds.length,
      'order_ids': orderIds,
      'total_received': totalReceived,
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
      final salesSnapshot = await _sales
          .where('id_cash_closures', isEqualTo: id)
          .where('sale_status', isEqualTo: true)
          .get();
      double totalSale = 0;
      double cashSale = 0;
      int saleCount = 0;
      for (final saleDoc in salesSnapshot.docs) {
        final sale = saleDoc.data();
        totalSale += _toDouble(sale['total_sale']);
        cashSale += await _cashFromSale(sale);
        saleCount++;
      }
      final initialCash = _toDouble(data['initial_cash']);
      final expectedCash = initialCash + cashSale;
      final difference = recordedCash - expectedCash;
      transaction.update(docRef, {
        'closing_date': Timestamp.now(),
        'total_sale': totalSale,
        'cash_sale': cashSale,
        'sale_count': saleCount,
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

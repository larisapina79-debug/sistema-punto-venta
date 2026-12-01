import 'package:cloud_firestore/cloud_firestore.dart';

class OrderService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  static const List<String> statuses = ['pendiente', 'entregado', 'cancelado'];
  CollectionReference<Map<String, dynamic>> get _orders =>
      _db.collection('orders');
  static double toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString().replaceAll(',', '') ?? '') ?? 0;
  }
  static double round2(double value) => (value * 100).roundToDouble() / 100;
  static String statusOf(Map<String, dynamic> data) {
    final s = (data['order_status'] ?? '').toString().trim().toLowerCase();
    return s.isEmpty ? 'pendiente' : s;
  }

  Map<String, dynamic> _validatedOrder(Map<String, dynamic> data) {
    final rawProducts = data['products'];
    if (rawProducts is! List || rawProducts.isEmpty) {
      throw StateError('El pedido debe contener productos.');
    }

    final products = <Map<String, dynamic>>[];
    double total = 0;
    for (final raw in rawProducts) {
      if (raw is! Map) throw StateError('Hay un producto inválido.');
      final item = Map<String, dynamic>.from(raw);
      final qty = toDouble(item['quantity_product']);
      final price = toDouble(item['unitPrice_product']);
      if (!qty.isFinite || qty <= 0 || !price.isFinite || price < 0) {
        throw StateError('Cantidad o precio inválido en el pedido.');
      }
      final gross = round2(qty * price);
      if (!gross.isFinite) throw StateError('Importe inválido en el pedido.');
      final discount = toDouble(item['discount_amount']);
      if (!discount.isFinite || discount < 0 || discount > gross) {
        throw StateError('Descuento inválido en el pedido.');
      }
      final applied = item['promotion_applied'] == true;
      if (discount > 0 && !applied) {
        throw StateError('Falta identificar la promoción aplicada.');
      }
      if (discount > 0) {
        final rawPromotion = item['promotion'];
        if (rawPromotion is! Map) {
          throw StateError('Faltan los datos de la promoción aplicada.');
        }
        final promotion = Map<String, dynamic>.from(rawPromotion);
        final minimum = toDouble(promotion['min_quantity']);
        final value = toDouble(promotion['discount_value']);
        final kind = promotion['discount_type']?.toString();
        if (promotion['enabled'] != true ||
            minimum <= 0 || qty < minimum || value <= 0 ||
            (kind != 'amount' && kind != 'percent')) {
          throw StateError('La promoción del pedido no es válida.');
        }
        final expected = round2((kind == 'amount'
                ? value
                : gross * value.clamp(0, 100).toDouble() / 100)
            .clamp(0.0, gross).toDouble());
        if ((expected - discount).abs() > 0.011) {
          throw StateError('El descuento no coincide con la promoción.');
        }
      }
      final net = round2(gross - discount);
      final supplied = toDouble(item['total_detailSale']);
      if ((supplied - net).abs() > 0.011) {
        throw StateError('El subtotal de un producto no coincide.');
      }
      item['subtotal_before_discount'] = gross;
      item['discount_amount'] = round2(discount);
      item['promotion_applied'] = discount > 0;
      item['total_detailSale'] = net;
      products.add(item);
      total += net;
    }
    total = round2(total);
    if ((toDouble(data['total_order']) - total).abs() > 0.011) {
      throw StateError('El total del pedido no coincide con los productos.');
    }
    final paid = toDouble(data['paid_amount']);
    if (!paid.isFinite || paid < 0 || paid > total + 0.009) {
      throw StateError('El anticipo no es válido.');
    }
    return {
    ...data,
    'products': products,
    'total_order': total,
    'paid_amount': round2(paid),
    'balance_due': round2((total - paid).clamp(0.0, total).toDouble()),
    'payment_status': round2(total - paid) <= 0.009
        ? 'pagado'
        : 'pendiente',
    'total_discount': round2(products.fold<double>(
      0,
      (acumulado, item) =>
          acumulado + toDouble(item['discount_amount']),
    )),
  };
  }

  Stream<List<Map<String, dynamic>>> watchOrders() {
    return _orders.snapshots().map(
      (snapshot) => snapshot.docs
          .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
          .toList(),
    );
  }

  Future<Map<String, dynamic>?> getOrder(String id) async {
    final doc = await _orders.doc(id).get();
    if (!doc.exists) return null;
    return <String, dynamic>{'id': doc.id, ...?doc.data()};
  }

  Future<String> createOrder(Map<String, dynamic> data) async {
    final validated = _validatedOrder(data);
    final ref = _orders.doc();
    await ref.set({
      ...validated,
      'created_at': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  Future<void> updateOrder(String id, Map<String, dynamic> data) {
    final touchesAmounts = data.containsKey('products') ||
        data.containsKey('total_order') ||
        data.containsKey('paid_amount') ||
        data.containsKey('balance_due');
    if (!touchesAmounts) {
      return _orders.doc(id).update({
        ...data,
        'updated_at': FieldValue.serverTimestamp(),
      });
    }
    return _updateAmounts(id, data);
  }

  Future<void> _updateAmounts(String id, Map<String, dynamic> changes) async {
    final ref = _orders.doc(id);
    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) throw StateError('El pedido no existe.');
      final current = snapshot.data() ?? <String, dynamic>{};
      final validated = _validatedOrder({...current, ...changes});
      transaction.update(ref, {
        ...changes,
        'products': validated['products'],
        'total_order': validated['total_order'],
        'paid_amount': validated['paid_amount'],
        'balance_due': validated['balance_due'],
        'total_discount': validated['total_discount'],
        'updated_at': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> updateStatus(String id, String status) {
    return _orders.doc(id).update({
      'order_status': status,
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  Future<List<Map<String, dynamic>>> getBranches() async {
    final snapshot = await _db.collection('branches').get();
    return snapshot.docs
        .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
        .where((branch) => branch['branch_status'] != false)
        .toList();
  }

    Future<List<Map<String, dynamic>>> getProductsForBranch(
    String branchId,
  ) async {
    final branch = await _db
        .collection('branches')
        .doc(branchId)
        .get();
    if (!branch.exists) return [];
    final branchData = branch.data() ?? <String, dynamic>{};
    String referenceId(dynamic value) {
      if (value is DocumentReference) return value.id;
      return value?.toString().trim() ?? '';
    }
    final disabledCategories = (
      branchData['disabled_categories'] as List? ?? []
    ).map(referenceId).toSet();
    final disabledSaleTypes = (
      branchData['disabled_sale_types'] as List? ?? []
    ).map(referenceId).toSet();
    final inventory = await _db
        .collection('inventory')
        .where('id_branches', isEqualTo: branchId)
        .get();
    final productIds = <String>{};
    for (final doc in inventory.docs) {
      final data = doc.data();
      if (data['inventory_status'] == false) continue;
      final productId = referenceId(data['id_products']);
      if (productId.isNotEmpty) {
        productIds.add(productId);
      }
    }
    if (productIds.isEmpty) return [];
    final products = await _db.collection('products').get();
    final list = <Map<String, dynamic>>[];
    for (final doc in products.docs) {
      final data = doc.data();
      if (!productIds.contains(doc.id)) continue;
      if (data['status_product'] == false) continue;
      final categoryId = referenceId(data['id_categories']);
      if (disabledCategories.contains(categoryId)) continue;
      final rawTypes = data['sale_types'];
      final saleTypes = <Map<String, dynamic>>[];
      if (rawTypes is List && rawTypes.isNotEmpty) {
        for (final raw in rawTypes.whereType<Map>()) {
          final type = Map<String, dynamic>.from(raw);
          final typeId = referenceId(type['id_type']);
          if (type['status'] == false) continue;
          if (disabledSaleTypes.contains(typeId)) continue;
          saleTypes.add(type);
        }
      } else {
        if (!disabledSaleTypes.contains('unidad')) {
          saleTypes.add({
            'id_type': 'unidad',
            'name_type': data['base_unit'] ?? 'Unidad',
            'price': toDouble(data['prince']),
            'allows_decimal': true,
            'units_per_sale': 1,
            'status': true,
          });
        }
      }
      if (saleTypes.isEmpty) continue;
      list.add({
        ...data,
        'id': doc.id,
        'sale_types': saleTypes,
      });
    }
    list.sort(
      (a, b) => (a['name_product'] ?? '')
          .toString()
          .toLowerCase()
          .compareTo(
            (b['name_product'] ?? '')
                .toString()
                .toLowerCase(),
          ),
    );
    return list;
  }
}

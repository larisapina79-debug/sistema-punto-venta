import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'auth_service.dart';
class SaleService {
  final FirebaseFirestore db;
  final FirebaseAuth auth;
  SaleService({
    FirebaseFirestore? firestore,
    FirebaseAuth? firebaseAuth,
  })  : db = firestore ?? FirebaseFirestore.instance,
        auth = firebaseAuth ?? FirebaseAuth.instance;
  static double number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(
          '${value ?? ''}'
              .replaceAll(',', '')
              .replaceAll(r'$', '')
              .trim(),
        ) ??
        0;
  }
  static double roundMoney(double value) => (value * 100).roundToDouble() / 100;
  static double promotionDiscount(dynamic raw, double quantity, double price) {
    if (raw is! Map || raw['enabled'] != true) return 0;
    final minimum = number(raw['min_quantity']);
    final value = number(raw['discount_value']);
    final kind = raw['discount_type'];
    if (!minimum.isFinite ||
    !value.isFinite ||
    minimum < 1 ||
    quantity < minimum ||
    value <= 0 ||
    (kind != 'amount' && kind != 'percent')) {
    return 0;
  }
    final gross = roundMoney(quantity * price);
    return roundMoney((kind == 'amount' 
    ? value : gross * value / 100).clamp(0.0, gross).toDouble());
  }
  static String idOf(dynamic value) {
    if (value is DocumentReference) return value.id;
    return '${value ?? ''}'.trim();
  }
  static Set<String> branchIds(dynamic raw) {
    final result = <String>{};
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          final id = idOf(
            item['id'] ?? item['branch_id'],
          );
          if (id.isNotEmpty) result.add(id);
        } else {
          final id = idOf(item);
          if (id.isNotEmpty) result.add(id);
        }
      }
    } else if (raw != null) {
      final id = idOf(raw);
      if (id.isNotEmpty) result.add(id);
    }
    return result;
  }
  static String roleOf(Map<String, dynamic> data) {
    const keys = [
      'role_user', 'roleUser', 'role', 'rol', 'role_users', 'user_role',
    ];
    for (final key in keys) {
      final raw = data[key];
      if (raw == null) continue;
      final text = idOf(raw)
          .toLowerCase()
          .replaceAll('á', 'a')
          .replaceAll('é', 'e')
          .replaceAll('í', 'i')
          .replaceAll('ó', 'o')
          .replaceAll('ú', 'u');
      if (text.isNotEmpty) return text;
    }
    return '';
  }
  static bool paymentMethodActive(Map<String, dynamic>? data) =>
      data != null &&
      (data['payment_methods_status'] ?? data['payment_methods_satatus']) != false;
  Stream<QuerySnapshot<Map<String, dynamic>>> paymentMethods() =>
      db.collection('payment_methods').snapshots();
  Stream<QuerySnapshot<Map<String, dynamic>>> sales() =>
      db.collection('sales').snapshots();
  Stream<QuerySnapshot<Map<String, dynamic>>> products() =>
      db.collection('products').snapshots();
  Future<void> createPaymentMethod(
    String name, {
    required String role,
  }) async {
    if (!['administrador', 'supervisor']
        .contains(role.trim().toLowerCase())) {
      throw StateError('No tienes permiso para registrar formas de pago.');
    }
    final clean = name.trim();
    if (clean.isEmpty) {
      throw ArgumentError('Escribe el nombre de la forma de pago.');
    }
    final snapshot = await db.collection('payment_methods').get();
    final exists = snapshot.docs.any(
      (doc) =>
          '${doc.data()['payment_methods_name'] ?? ''}'
              .trim()
              .toLowerCase() ==
          clean.toLowerCase(),
    );
    if (exists) throw StateError('La forma de pago ya existe.');
    await db.collection('payment_methods').add({
      'payment_methods_name': clean,
      'payment_methods_status': true,
    });
  }
  Future<String> registerSale({
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> payments,
    Set<String>? allowedBranchIds,
    String? selectedBranchId,
    String? cashClosureId,
    double? cashReceived,
    double? change,
  }) async {
    final uid = auth.currentUser?.uid;
    if (uid == null) throw StateError('Debes iniciar sesión.');
    if (items.isEmpty) throw StateError('Agrega productos.');
    if (payments.isEmpty) {
      throw StateError('Selecciona al menos una forma de pago.');
    }
    final currentUser = auth.currentUser;
    if (currentUser == null) {
      throw StateError('Debes iniciar sesión.');
    }
    final token = await currentUser.getIdTokenResult();
    final claimId = token.claims?['userDocId'];
    final possibleIds = <String>{
      if (claimId is String && claimId.trim().isNotEmpty) claimId.trim(),
      if (Session.user != null && Session.user!.idUser.isNotEmpty)
        Session.user!.idUser,
      uid,
    };
    DocumentSnapshot<Map<String, dynamic>>? userDoc;
    for (final id in possibleIds) {
      final doc = await db.collection('users').doc(id).get();
      if (!doc.exists || doc.data()?['authUid'] != uid) continue;
      userDoc = doc;
      break;
    }
    if (userDoc == null) {
      throw StateError('No se encontró el usuario autenticado.');
    }
    final userRef = userDoc.reference;
    final userData = userDoc.data()!;
    final role = roleOf(userData);
    if (!['administrador', 'supervisor', 'empleado'].contains(role)) {
      throw StateError(
        'El rol del usuario no es válido (rol encontrado: '
        '"${role.isEmpty ? 'sin rol' : role}").',
      );
    }
    if (userData['status'] == false) {
      throw StateError('El usuario está desactivado.');
    }
    final assigned = branchIds(userData['id_branches']);
    final branch = (selectedBranchId ?? '').trim();
    if (branch.isEmpty) {
      throw StateError('Selecciona una sucursal para realizar la venta.');
    }
    if (allowedBranchIds != null &&
        !allowedBranchIds.contains(branch)) {
      throw StateError('La sucursal no está permitida.');
    }
    if (role != 'administrador' && !assigned.contains(branch)) {
      throw StateError('No tienes permiso para vender en esta sucursal.');
    }
    final closureQuery = await db
        .collection('cash_closures')
        .where('id_branch', isEqualTo: branch)
        .where('status_closing', isEqualTo: false)
        .get();
    final openClosures = closureQuery.docs;
    final userOpenClosures = openClosures.where((doc) {
      final owner = idOf(doc.data()['id_users'] ?? doc.data()['id_user']);
      return owner == userRef.id;
    }).toList();
    final matchingClosures = cashClosureId == null
        ? userOpenClosures
        : userOpenClosures.where((doc) => doc.id == cashClosureId).toList();
    if (matchingClosures.length != 1) {
      throw StateError(
        matchingClosures.isEmpty
            ? 'No hay una caja abierta válida para esta sucursal.'
            : 'Hay varias cajas abiertas. Debes indicar la caja correspondiente.',
      );
    }
    final closureRef = matchingClosures.first.reference;
    final paymentIds = payments
        .map((p) => idOf(p['id_payment_methods']))
        .toSet();
    if (paymentIds.contains('')) {
      throw StateError('Hay una forma de pago sin identificador.');
    }
    final methodRefs = <String, DocumentReference<Map<String, dynamic>>>{};
    for (final id in paymentIds) {
      methodRefs[id] = db.collection('payment_methods').doc(id);
    }
    final productRefs = <String, DocumentReference<Map<String, dynamic>>>{};
    double sentTotal = 0;
    for (final item in items) {
      final productId = idOf(item['id_products']);
      final quantity = number(item['quantity_product']);
      final price = number(item['unitPrince_product']);
      if (productId.isEmpty) {
        throw StateError('Hay un producto sin identificador.');
      }
      if (!quantity.isFinite || quantity <= 0) {
        throw StateError('La cantidad debe ser mayor a cero.');
      }
      if (!price.isFinite || price < 0) {
        throw StateError('El precio no es válido.');
      }
      productRefs[productId] = db.collection('products').doc(productId);
      sentTotal += roundMoney(roundMoney(quantity * price) - number(item['discount_amount']));
    }
    if (sentTotal <= 0 || !sentTotal.isFinite) {
      throw StateError('El total de la venta debe ser mayor a cero.');
    }
    double paid = 0;
    for (final payment in payments) {
      final amount = number(payment['amount']);
      if (!amount.isFinite || amount <= 0) {
        throw StateError('Los montos de pago deben ser mayores a cero.');
      }
      paid += amount;
    }
    if ((paid - sentTotal).abs() > 0.009) {
      throw StateError('Las formas de pago deben sumar el total de la venta.');
    }
    final inventoryQuery = await db
        .collection('inventory')
        .where('id_branches', isEqualTo: branch)
        .get();
    final inventoryRefs =
        <String, List<DocumentReference<Map<String, dynamic>>>>{};
    for (final doc in inventoryQuery.docs) {
      final productId = idOf(doc.data()['id_products']);
      if (!productRefs.containsKey(productId)) continue;
      inventoryRefs.putIfAbsent(productId, () => []).add(doc.reference);
    }
    for (final id in productRefs.keys) {
      if ((inventoryRefs[id] ?? []).isEmpty) {
        throw StateError(
          'El producto $id no tiene inventario en la sucursal.',
        );
      }
    }
    final saleRef = db.collection('sales').doc();
    await db.runTransaction((tx) async {
      final requested = <String, double>{};
      final userSnap = await tx.get(userRef);
      final closureSnap = await tx.get(closureRef);
      final branchSnap = await tx.get(
        db.collection('branches').doc(branch),
      );
      final branchData = branchSnap.data();
      if (!branchSnap.exists ||
          branchData == null ||
          branchData['branch_status'] == false) {
        throw StateError('La sucursal no está activa.');
      }
      final disabledCategories =
          branchIds(branchData['disabled_categories']);
      final disabledSaleTypes =
          branchIds(branchData['disabled_sale_types']);
      final enabledPaymentMethods =
          branchIds(branchData['enabled_payment_methods']);
      final disabledPaymentMethods =
          branchIds(branchData['disabled_payment_methods']);
      final productSnaps =
          <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final entry in productRefs.entries) {
        productSnaps[entry.key] = await tx.get(entry.value);
      }
      final methodSnaps =
          <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final entry in methodRefs.entries) {
        methodSnaps[entry.key] = await tx.get(entry.value);
      }
      final inventorySnaps =
          <String, List<DocumentSnapshot<Map<String, dynamic>>>>{};
      for (final entry in inventoryRefs.entries) {
        final list = <DocumentSnapshot<Map<String, dynamic>>>[];
        for (final ref in entry.value) {
          list.add(await tx.get(ref));
        }
        inventorySnaps[entry.key] = list;
      }
      if (!userSnap.exists ||
          userSnap.data()?['authUid'] != uid ||
          userSnap.data()?['status'] == false) {
        throw StateError('El usuario ya no está autorizado.');
      }
      final latestUser = userSnap.data()!;
      final latestRole = roleOf(latestUser);
      final latestBranches = branchIds(latestUser['id_branches']);
      if (!['administrador', 'supervisor', 'empleado']
          .contains(latestRole)) {
        throw StateError('Rol no válido.');
      }
      if (latestRole != 'administrador' &&
          !latestBranches.contains(branch)) {
        throw StateError('Ya no tienes permiso en esta sucursal.');
      }
      final closureData = closureSnap.data();
      final closureBranch = idOf(closureData?['id_branch']);
      if (!closureSnap.exists ||
          closureData?['status_closing'] != false ||
          closureBranch != branch ||
          idOf(closureData?['id_users'] ?? closureData?['id_user']) !=
              userRef.id) {
        throw StateError('La caja ya no está abierta.');
      }
      double netCash = 0;
      for (final payment in payments) {
        final methodId = idOf(payment['id_payment_methods']);
        final snap = methodSnaps[methodId];
       if (snap == null ||
        !snap.exists ||
        !(enabledPaymentMethods.contains(methodId) ||
            (paymentMethodActive(snap.data()) &&
                !disabledPaymentMethods.contains(methodId)))) {
      throw StateError(
        'Una forma de pago no está activa en esta sucursal.',
      );
    }
        final name =
            '${snap.data()?['payment_methods_name'] ?? ''}'
                .trim()
                .toLowerCase();
        if (name == 'efectivo') {
          netCash += number(payment['amount']);
        }
      }
      final changeGiven = (change ?? 0) < 0 ? 0.0 : (change ?? 0);
      final cashHandedOver = cashReceived ?? (netCash + changeGiven);
      if (changeGiven > 0 &&
          (cashHandedOver - changeGiven - netCash).abs() > 0.009) {
        throw StateError('El efectivo recibido y el cambio no coinciden.');
      }
      double verifiedTotal = 0;
      final savedItems = <Map<String, dynamic>>[];
      for (final item in items) {
        final productId = idOf(item['id_products']);
        final snap = productSnaps[productId];
        if (snap == null ||
            !snap.exists ||
            snap.data()?['status_product'] == false) {
          throw StateError('Un producto ya no está disponible.');
        }
        final product = snap.data()!;
        final categoryId = idOf(product['id_categories']);
        if (categoryId.isEmpty ||
            disabledCategories.contains(categoryId)) {
          throw StateError(
            'La categoría de ${product['name_product']} '
            'no está disponible en esta sucursal.',
          );
        }
        final categorySnap = await tx.get(
          db.collection('categories').doc(categoryId),
        );
        if (!categorySnap.exists ||
            categorySnap.data()?['status_category'] == false) {
          throw StateError('La categoría está desactivada.');
        }
        final quantity = number(item['quantity_product']);
        final typeId = idOf(item['id_type']);
        if (typeId.isEmpty ||
            disabledSaleTypes.contains(typeId)) {
          throw StateError(
            'La forma de venta no está activa en esta sucursal.',
          );
        }
        final typeSnap = await tx.get(
          db.collection('product_types').doc(typeId),
        );
        if (!typeSnap.exists ||
            typeSnap.data()?['status_type'] == false) {
          throw StateError('La forma de venta está desactivada.');
        }
        final rawTypes = product['sale_types'];
        Map<String, dynamic>? selectedType;
        if (rawTypes is List) {
          for (final raw in rawTypes) {
            if (raw is! Map) continue;
            final type = Map<String, dynamic>.from(raw);
            if (type['status'] == false) continue;
            if (idOf(type['id_type']) == typeId) {
              selectedType = type;
              break;
            }
          }
        }
        if (selectedType == null) {
          throw StateError(
            'Selecciona una forma de venta válida para '
            '${product['name_product']}.',
          );
        }
        final units = number(selectedType['units_per_sale'] ?? 1);
        final price = number(selectedType['price']);
        if (!units.isFinite ||
            units <= 0 ||
            !price.isFinite ||
            price < 0) {
          throw StateError('Precio o equivalencia inválidos.');
        }
        if (selectedType['allows_decimal'] != true &&
            (quantity - quantity.round()).abs() > 0.000001) {
          throw StateError(
            'Esta forma de venta no permite cantidades decimales.',
          );
        }
        if ((number(item['unitPrince_product']) - price).abs() > 0.009) {
          throw StateError(
            'El precio de ${product['name_product']} cambió. '
            'Actualiza la venta.',
          );
        }
        final gross = roundMoney(price * quantity);
        final discount = promotionDiscount(
          selectedType['promotion'],
          quantity,
          price,
        );
        final net = roundMoney(gross - discount);
        if ((number(item['discount_amount']) - discount).abs() > 0.009) {
          throw StateError('La promoción cambió. Actualiza la venta.');
        }
        verifiedTotal += net;
        requested[productId] =
            (requested[productId] ?? 0) + quantity * units;
        savedItems.add({
          'id_products': productId,
          'name_product': '${product['name_product'] ?? 'Producto'}',
          'quantity_product': quantity,
          'unitPrince_product': price,
          'subtotal_before_discount': gross,
          'discount_amount': discount,
          'subtotal_product': net,
          'promotion_applied': discount > 0,
          if (discount > 0) 'promotion': selectedType['promotion'],
          'id_type': typeId,
          'name_type': selectedType['name_type'] ??
              product['base_unit'] ??
              'Unidad',
          'units_per_sale': units,
        });
      }
      if ((verifiedTotal - paid).abs() > 0.009) {
        throw StateError(
          'El total cambió. Revisa los productos antes de cobrar.',
        );
      }
      final updates =
          <DocumentReference<Map<String, dynamic>>, double>{};
      bool negativeInventory = false;
      for (final entry in requested.entries) {
        final rows = inventorySnaps[entry.key] ?? [];
        final valid = rows.where((snap) {
          final data = snap.data();
          return snap.exists &&
              data != null &&
              data['inventory_status'] == true &&
              idOf(data['id_branches']) == branch &&
              idOf(data['id_products']) == entry.key;
        }).toList();
        if (valid.isEmpty) {
          throw StateError(
            'El producto no tiene inventario activo en esta sucursal.',
          );
        }
        valid.sort((a, b) => a.id.compareTo(b.id));
        for (final snap in valid) {
          if (!number(snap.data()?['stock']).isFinite) {
            throw StateError('Hay existencias inválidas.');
          }
        }
        double balance = valid.fold<double>(
          0,
          (total, snap) => total + number(snap.data()?['stock']),
        );
        for (final item in savedItems) {
          if (item['id_products'] != entry.key) {
            continue;
          }
          item['stock_before_sale'] = balance;
          balance -= number(item['quantity_product']) *
              number(item['units_per_sale']);
          item['stock_after_sale'] = balance;
          item['negative_inventory'] = balance < -0.000001;
          if (item['negative_inventory'] == true) {
            negativeInventory = true;
          }
        }
        double remaining = entry.value;
        for (final snap in valid) {
          if (remaining <= 0.000001) {
            break;
          }
          final current = number(snap.data()?['stock']);
          if (current <= 0) {
            continue;
          }
          final deducted = current < remaining ? current : remaining;
          updates[snap.reference] = current - deducted;
          remaining -= deducted;
        }
        if (remaining > 0.000001) {
          final ref = valid.first.reference;
          final current =
              updates[ref] ?? number(valid.first.data()?['stock']);
          updates[ref] = current - remaining;
        }
      }
      for (final entry in updates.entries) {
        final value = entry.value;
        tx.update(entry.key, {
          'stock': value == value.roundToDouble()
              ? value.toInt()
              : value,
        });
      }
      final savedPayments = payments.map((payment) {
        final methodId = idOf(payment['id_payment_methods']);
        final methodData = methodSnaps[methodId]?.data();
        return <String, dynamic>{
          'id_payment_methods': methodId,
          'payment_methods_name':
              '${methodData?['payment_methods_name'] ?? payment['payment_methods_name'] ?? ''}',
          'amount': number(payment['amount']),
        };
      }).toList();
      tx.set(saleRef, {
        'id_branch': branch,
        'id_cash_closures': closureRef.id,
        'id_user': userRef.id,
        'id_users': userRef.id,
        'payment_method': savedPayments,
        'products': savedItems,
        'negative_inventory': negativeInventory,
        'sale_data': FieldValue.serverTimestamp(),
        'sale_status': true,
        'total_sale': roundMoney(verifiedTotal),
        'total_discount': roundMoney(
          savedItems.fold<double>(
            0,
            (total, item) => total + number(item['discount_amount']),
          ),
        ),
        'cash_received': cashHandedOver,
        'change': changeGiven,
      });
    });
    return saleRef.id;
  }
}



import 'package:cloud_firestore/cloud_firestore.dart';

class OrderModel {
  final String id;
  final String idUser;
  final String idBranch;
  final String clientName;
  final String orderStatus;
  final String paymentStatus;
  final double totalOrder;
  final double paidAmount;
  final double balanceDue;
  final double initialPaymentAmount;
  final double deliveryPayment;
  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> initialPaymentMethods;
  final List<Map<String, dynamic>> deliveryPaymentMethods;
  final List<Map<String, dynamic>> deliveryPaymentHistory;
  final String observationsOrder;
  final DateTime? deliveryDate;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const OrderModel({
    this.id = '',
    this.idUser = '',
    this.idBranch = '',
    this.clientName = '',
    this.orderStatus = 'pendiente',
    this.paymentStatus = 'pendiente',
    this.totalOrder = 0,
    this.paidAmount = 0,
    this.balanceDue = 0,
    this.initialPaymentAmount = 0,
    this.deliveryPayment = 0,
    this.products = const [],
    this.initialPaymentMethods = const [],
    this.deliveryPaymentMethods = const [],
    this.deliveryPaymentHistory = const [],
    this.observationsOrder = '',
    this.deliveryDate,
    this.createdAt,
    this.updatedAt,
  });

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(
          value?.toString().replaceAll(',', '.') ?? '',
        ) ??
        0;
  }

  static DateTime? _toDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  static List<Map<String, dynamic>> _toMapList(dynamic value) {
    if (value is! List) return [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  factory OrderModel.fromMap(Map<String, dynamic> data, {String id = ''}) {
    return OrderModel(
      id: id.isNotEmpty ? id : (data['id'] ?? '').toString(),
      idUser: (data['id_user'] ?? '').toString(),
      idBranch: (data['id_branches'] ?? '').toString(),
      clientName: (data['client_name'] ?? '').toString(),
      orderStatus: (data['order_status'] ?? 'pendiente').toString(),
      paymentStatus: (data['payment_status'] ?? 'pendiente').toString(),
      totalOrder: _toDouble(data['total_order']),
      paidAmount: _toDouble(data['paid_amount']),
      balanceDue: _toDouble(data['balance_due']),
      initialPaymentAmount: _toDouble(data['initial_payment_amount']),
      deliveryPayment: _toDouble(data['delivery_payment']),
      products: _toMapList(data['products']),
      initialPaymentMethods: _toMapList(data['initial_payment_methods']),
      deliveryPaymentMethods: _toMapList(data['delivery_payment_methods']),
      deliveryPaymentHistory: _toMapList(data['delivery_payment_history']),
      observationsOrder: (data['observations_order'] ?? '').toString(),
      deliveryDate: _toDate(data['delivery_date']),
      createdAt: _toDate(data['created_at']),
      updatedAt: _toDate(data['updated_at']),
    );
  }

  factory OrderModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return OrderModel.fromMap(doc.data() ?? {}, id: doc.id);
  }

  Map<String, dynamic> toMap() {
    return {
      'id_user': idUser,
      'id_branches': idBranch,
      'client_name': clientName,
      'order_status': orderStatus,
      'payment_status': paymentStatus,
      'total_order': totalOrder,
      'paid_amount': paidAmount,
      'balance_due': balanceDue,
      'initial_payment_amount': initialPaymentAmount,
      'delivery_payment': deliveryPayment,
      'products': products,
      'initial_payment_methods': initialPaymentMethods,
      'delivery_payment_methods': deliveryPaymentMethods,
      'delivery_payment_history': deliveryPaymentHistory,
      'observations_order': observationsOrder,
      'delivery_date': deliveryDate,
    };
  }

  OrderModel copyWith({
    String? id,
    String? idUser,
    String? idBranch,
    String? clientName,
    String? orderStatus,
    String? paymentStatus,
    double? totalOrder,
    double? paidAmount,
    double? balanceDue,
    double? initialPaymentAmount,
    double? deliveryPayment,
    List<Map<String, dynamic>>? products,
    List<Map<String, dynamic>>? initialPaymentMethods,
    List<Map<String, dynamic>>? deliveryPaymentMethods,
    List<Map<String, dynamic>>? deliveryPaymentHistory,
    String? observationsOrder,
    DateTime? deliveryDate,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return OrderModel(
      id: id ?? this.id,
      idUser: idUser ?? this.idUser,
      idBranch: idBranch ?? this.idBranch,
      clientName: clientName ?? this.clientName,
      orderStatus: orderStatus ?? this.orderStatus,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      totalOrder: totalOrder ?? this.totalOrder,
      paidAmount: paidAmount ?? this.paidAmount,
      balanceDue: balanceDue ?? this.balanceDue,
      initialPaymentAmount:
          initialPaymentAmount ?? this.initialPaymentAmount,
      deliveryPayment: deliveryPayment ?? this.deliveryPayment,
      products: products ?? this.products,
      initialPaymentMethods:
          initialPaymentMethods ?? this.initialPaymentMethods,
      deliveryPaymentMethods:
          deliveryPaymentMethods ?? this.deliveryPaymentMethods,
      deliveryPaymentHistory:
          deliveryPaymentHistory ?? this.deliveryPaymentHistory,
      observationsOrder: observationsOrder ?? this.observationsOrder,
      deliveryDate: deliveryDate ?? this.deliveryDate,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

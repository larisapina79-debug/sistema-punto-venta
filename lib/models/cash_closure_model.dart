import 'package:cloud_firestore/cloud_firestore.dart';

class CashClosureModel {
  final String idClosure;
  final DateTime openingDate;
  final DateTime? closingDate;
  final double initialCash;
  final double cashSale;
  final double totalSale;
  final double expectedCash;
  final double recordedCash;
  final double difference;
  final String idBranch;
  final String idUsers;
  final bool statusClosing;
  final int saleCount;
  final double? configuredInitialCash;
  final String? initialCashComment;
  final String? closingComment;
  final double cashOrder;
  final double totalOrder;
  final double dailyTotalSale;
  final Map<String, double> salePaymentMethods;
  final Map<String, double> orderPaymentMethods;

  const CashClosureModel({
    this.idClosure = '',
    required this.openingDate,
    this.closingDate,
    required this.initialCash,
    this.cashSale = 0,
    this.totalSale = 0,
    required this.expectedCash,
    this.recordedCash = 0,
    this.difference = 0,
    required this.idBranch,
    required this.idUsers,
    this.statusClosing = false,
    this.saleCount = 0,
    this.configuredInitialCash,
    this.initialCashComment,
    this.closingComment,
    this.cashOrder = 0,
    this.totalOrder = 0,
    this.dailyTotalSale = 0,
    this.salePaymentMethods = const {},
    this.orderPaymentMethods = const {},
  });

  factory CashClosureModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? <String, dynamic>{};
    return CashClosureModel(
      idClosure: doc.id,
      openingDate: _date(data['opening_date']) ?? DateTime.now(),
      closingDate: _date(data['closing_date']),
      initialCash: _number(data['initial_cash']),
      cashSale: _number(data['cash_sale']),
      totalSale: _number(data['total_sale']),
      expectedCash: _number(data['expected_cash']),
      recordedCash: _number(data['recorded_cash']),
      difference: _number(data['difference']),
      idBranch: _id(data['id_branch'] ?? data['id_branches']),
      idUsers: _id(data['id_users'] ?? data['id_user']),
      statusClosing: data['status_closing'] == true,
      saleCount: _integer(data['sale_count']),
      configuredInitialCash: data['configured_initial_cash'] == null ? null : _number(data['configured_initial_cash']),
      initialCashComment: data['initial_cash_comment']?.toString(),
      closingComment: data['closing_comment']?.toString(),
      cashOrder: _number(data['cash_order']),
      totalOrder: _number(data['total_order']),
      dailyTotalSale: _number(data['daily_total_sale']),
      salePaymentMethods: _methods(data['sale_payment_methods']),
      orderPaymentMethods: _methods(data['order_payment_methods']),
    );
  }

  Map<String, dynamic> toMap() => {
    'opening_date': Timestamp.fromDate(openingDate),
    'closing_date': closingDate == null ? null : Timestamp.fromDate(closingDate!),
    'initial_cash': initialCash,
    'cash_sale': cashSale,
    'total_sale': totalSale,
    'expected_cash': expectedCash,
    'recorded_cash': recordedCash,
    'difference': difference,
    'id_branch': idBranch,
    'id_users': idUsers,
    'status_closing': statusClosing,
    'sale_count': saleCount,
    'configured_initial_cash': configuredInitialCash,
    'initial_cash_comment': initialCashComment,
    'closing_comment': closingComment,
    'cash_order': cashOrder,
    'total_order': totalOrder,
    'daily_total_sale': dailyTotalSale,
    'sale_payment_methods': salePaymentMethods,
    'order_payment_methods': orderPaymentMethods,
  };
  static String _id(dynamic value) {
    if (value is DocumentReference) return value.id;
    if (value is Map) return (value['id'] ?? value['id_branches'] ?? value['branch_id'] ?? '').toString().trim();
    return value?.toString().trim() ?? '';
  }
  static DateTime? _date(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
  static double _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString().replaceAll(',', '').trim() ?? '') ?? 0;
  }
  static int _integer(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString().trim() ?? '') ?? 0;
  }
  static Map<String, double> _methods(dynamic value) {
    if (value is! Map) return {};
    return value.map((key, amount) => MapEntry(key.toString(), _number(amount)));
  }
  CashClosureModel copyWith({
    bool clearClosingDate = false,
    String? idClosure,
    DateTime? openingDate,
    DateTime? closingDate,
    double? initialCash,
    double? cashSale,
    double? totalSale,
    double? expectedCash,
    double? recordedCash,
    double? difference,
    String? idBranch,
    String? idUsers,
    bool? statusClosing,
    int? saleCount,
    double? configuredInitialCash,
    String? initialCashComment,
    String? closingComment,
    double? cashOrder,
    double? totalOrder,
    double? dailyTotalSale,
    Map<String, double>? salePaymentMethods,
    Map<String, double>? orderPaymentMethods,
  }) => CashClosureModel(
    idClosure: idClosure ?? this.idClosure,
    openingDate: openingDate ?? this.openingDate,
    closingDate: clearClosingDate ? null : closingDate ?? this.closingDate,
    initialCash: initialCash ?? this.initialCash,
    cashSale: cashSale ?? this.cashSale,
    totalSale: totalSale ?? this.totalSale,
    expectedCash: expectedCash ?? this.expectedCash,
    recordedCash: recordedCash ?? this.recordedCash,
    difference: difference ?? this.difference,
    idBranch: idBranch ?? this.idBranch,
    idUsers: idUsers ?? this.idUsers,
    statusClosing: statusClosing ?? this.statusClosing,
    saleCount: saleCount ?? this.saleCount,
    configuredInitialCash: configuredInitialCash ?? this.configuredInitialCash,
    initialCashComment: initialCashComment ?? this.initialCashComment,
    closingComment: closingComment ?? this.closingComment,
    cashOrder: cashOrder ?? this.cashOrder,
    totalOrder: totalOrder ?? this.totalOrder,
    dailyTotalSale: dailyTotalSale ?? this.dailyTotalSale,
    salePaymentMethods: salePaymentMethods ?? this.salePaymentMethods,
    orderPaymentMethods: orderPaymentMethods ?? this.orderPaymentMethods,
  );
}

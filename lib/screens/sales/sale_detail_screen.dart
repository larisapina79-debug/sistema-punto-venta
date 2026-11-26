import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
class SaleDetailScreen extends StatefulWidget {
  final String saleId;
  const SaleDetailScreen({
    super.key,
    required this.saleId,
  });
  @override
  State<SaleDetailScreen> createState() =>
      _SaleDetailScreenState();
}
class _SaleDetailScreenState extends State<SaleDetailScreen> {
  static const Color _teal = Color(0xFF63B7C4);
  static const Color _textDark = Color(0xFF212121);
  static const Color _muted = Color(0xFF757575);
  static const Color _border = Color(0xFFE5E5E5);
  static const Color _fieldBg = Color(0xFFF7F8F9);
  String get _role =>
      (Session.user?.roleUser ?? '').trim().toLowerCase();
  bool get _admin => _role == 'administrador';
  Set<String> get _assigned =>
      (Session.user?.idBranches ?? [])
          .map((branch) => branch.id)
          .where((id) => id.isNotEmpty)
          .toSet();
  double _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(
          value?.toString().replaceAll(',', '') ?? '',
        ) ??
        0;
  }
  String _money(num value) {
    final parts = value.toStringAsFixed(2).split('.');
    final integer = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return '\$$integer.${parts[1]}';
  }
  DateTime? _saleDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
  String _branchId(dynamic value) {
    if (value is DocumentReference) {
      return value.id;
    }
    if (value is Map) {
      final id = value['id'] ??
          value['id_branches'] ??
          value['id_branch'] ??
          value['branch_id'];
      if (id is DocumentReference) {
        return id.id;
      }
      return id?.toString() ?? '';
    }
    return value?.toString() ?? '';
  }
  String _quantity(dynamic value) {
    final number = _number(value);
    if (number == number.roundToDouble()) {
      return number.toStringAsFixed(0);
    }
    return number.toStringAsFixed(2);
  }
  String _recordId(dynamic value) {
    if (value is DocumentReference) return value.id;
    if (value is Map) {
      return _recordId(
        value['id'] ??
            value['id_users'] ??
            value['id_branch'],
      );
    }
    return value?.toString().trim() ?? '';
  }
  Widget _infoCard({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(
          color: const Color(0xFFE2EAF0),
          width: 1.1,
        ),
      ),
      child: child,
    );
  }
  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: _textDark,
        ),
      ),
    );
  }
  Widget _detailRow(
    String label,
    String value, {
    Color? valueColor,
    bool emphasize = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: emphasize ? _textDark : _muted,
                fontSize: 14,
                fontWeight: emphasize
                    ? FontWeight.w700
                    : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                value.isEmpty ? '—' : value,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: valueColor ?? _textDark,
                  fontSize: 15,
                  fontWeight: emphasize
                      ? FontWeight.w800
                      : FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
  Widget _header(bool canceled) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () =>
                Navigator.of(context).maybePop(),
            style: TextButton.styleFrom(
              foregroundColor: _teal,
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 6,
              ),
              minimumSize: const Size(0, 36),
              tapTargetSize:
                  MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
            ),
            icon: const Icon(
              Icons.arrow_back_rounded,
              size: 20,
            ),
            label: const Text(
              'Regresar',
              style: TextStyle(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Detalles de la venta',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 7),
        const Text(
          'Consulta los productos y el pago de esta venta',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: _muted,
          ),
        ),
      ],
    );
  }
  String _userFullName(Map<String, dynamic> data) {
    String firstValue(List<String> keys) {
      for (final key in keys) {
        final value = data[key]?.toString().trim() ?? '';
        if (value.isNotEmpty) return value;
      }
      return '';
    }
    final full = firstValue([
      'full_name',
      'fullName',
      'name_complete',
      'nameComplete',
      'user_full_name',
      'name_user_complete',
      'nombre_completo',
    ]);
    if (full.isNotEmpty) return full;
    final first = firstValue([
      'name_user',
      'user_name',
      'first_name',
      'firstName',
      'name',
      'nombre',
    ]);
    final last = firstValue([
      'last_name',
      'lastName',
      'last_name_user',
      'surname',
      'apellidos',
      'apellido',
    ]);
    final maternal = firstValue([
      'mother_last_name',
      'second_last_name',
      'apellido_materno',
    ]);
    final combined = [
      first,
      last,
      maternal,
    ].where((v) => v.isNotEmpty).join(' ').trim();
    return combined.isEmpty
        ? 'No registrado'
        : combined;
  }
  String _time12(DateTime? date) {
    if (date == null) return 'Sin hora';
    final local = date.toLocal();
    final hour =
        local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute =
        local.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${local.hour < 12 ? 'a.m.' : 'p.m.'}';
  }
  String _dateOnly(DateTime? date) {
    if (date == null) return 'Sin fecha';
    final local = date.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/'
        '${local.year}';
  }
  Widget _generalField(
    String title,
    String value, {
    double fontSize = 12,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: fontSize,
            color: _muted,
          ),
        ),
      ],
    );
  }
  Widget _generalSection(
    Map<String, dynamic> data,
    String branchId,
    bool canceled,
  ) {
    final userId = _recordId(data['id_users']);
    final date = _saleDate(data['sale_data']);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 16,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(
          color: const Color(0xFFE2EAF0),
          width: 1.1,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isMobile = constraints.maxWidth < 600;
          final fontSize = isMobile ? 11.0 : 13.0;
          final branch = FutureBuilder<
              DocumentSnapshot<Map<String, dynamic>>>(
            future: branchId.isEmpty
                ? null
                : FirebaseFirestore.instance
                    .collection('branches')
                    .doc(branchId)
                    .get(),
            builder: (context, snapshot) {
              final value = snapshot.data?.data();
              final name = (
                value?['name_branch'] ??
                value?['branch_name'] ??
                value?['name'] ??
                value?['nombre'] ??
                ''
              ).toString().trim();
              return _generalField(
                'Sucursal',
                name.isNotEmpty
                    ? name
                    : snapshot.connectionState ==
                            ConnectionState.waiting
                        ? 'Cargando...'
                        : 'No registrada',
                fontSize: fontSize,
              );
            },
          );
          final cashier = FutureBuilder<
              DocumentSnapshot<Map<String, dynamic>>>(
            future: userId.isEmpty
                ? null
                : FirebaseFirestore.instance
                    .collection('users')
                    .doc(userId)
                    .get(),
            builder: (context, snapshot) {
              final user = snapshot.data?.data();
              final name = user == null
                  ? snapshot.connectionState ==
                          ConnectionState.waiting
                      ? 'Cargando...'
                      : 'No registrado'
                  : _userFullName(user);
              return _generalField(
                'Cajero',
                name,
                fontSize: fontSize,
              );
            },
          );
          final fields = [
            branch,
            _generalField(
              'Fecha',
              _dateOnly(date),
              fontSize: fontSize,
            ),
            _generalField(
              'Hora',
              _time12(date),
              fontSize: fontSize,
            ),
            cashier,
          ];
          final status = _generalField(
            'Estado',
            canceled ? 'Cancelada' : 'Registrada',
            fontSize: fontSize,
          );
          Widget mobileField(Widget child) {
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 12,
                ),
                child: Center(child: child),
              ),
            );
          }
          if (isMobile) {
            return Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    mobileField(fields[0]),
                    Container(
                      width: 1,
                      height: 48,
                      color: _border,
                    ),
                    mobileField(fields[1]),
                  ],
                ),
                const Divider(
                  height: 1,
                  color: _border,
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    mobileField(fields[2]),
                    Container(
                      width: 1,
                      height: 48,
                      color: _border,
                    ),
                    mobileField(fields[3]),
                  ],
                ),
                const Divider(
                  height: 1,
                  color: _border,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                  ),
                  child: status,
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var i = 0; i < 5; i++) ...[
                if (i > 0)
                  Container(
                    width: 1,
                    height: 48,
                    margin: const EdgeInsets.symmetric(
                      horizontal: 8,
                    ),
                    color: _border,
                  ),
                Expanded(
                  child: Center(
                    child: i == 4 ? status : fields[i],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
  Widget _productItem(Map<String, dynamic> item) {
    final name =
        '${item['name_product'] ?? 'Producto'}';
    final quantity = _number(
      item['quantity_product'],
    );
    final unitPrice = _number(
      item['unitPrince_product'] ??
          item['unitPrice_product'] ??
          item['price'],
    );
    final discount = _number(item['discount_amount']);
    final original = quantity * unitPrice;
    final savedSubtotal = item['subtotal_product'] ?? item['subtotal'];
    final subtotal = savedSubtotal == null
        ? original - discount
        : _number(savedSubtotal);
    final typeName = (item['name_type'] ?? 'Unidad').toString();
    final rawPromotion = item['promotion'];
    final promotion = rawPromotion is Map ? rawPromotion : <String, dynamic>{};
    final value = _number(promotion['discount_value']);
    final promotionLabel = promotion['discount_type'] == 'percent'
        ? '${_quantity(value)}%'
        : _money(value > 0 ? value : discount);
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _fieldBg,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0xFFE8E8E8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: const TextStyle(fontSize: 14,
              fontWeight: FontWeight.w700, color: _textDark)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text(
              '${_quantity(quantity)} $typeName × ${_money(unitPrice)} c/u',
              style: const TextStyle(fontSize: 12, color: _muted),
            )),
            const SizedBox(width: 8),
            Text(_money(discount > 0 ? original : subtotal),
                style: const TextStyle(fontSize: 14,
                    fontWeight: FontWeight.w800, color: _textDark)),
          ]),
          if (discount > 0) ...[
            const SizedBox(height: 6),
            Text('Promoción aplicada: $promotionLabel',
                style: const TextStyle(fontSize: 12, color: Colors.green)),
            _detailRow('Descuento', '-${_money(discount)}',
                valueColor: Colors.green),
            const Divider(height: 1, color: _border),
            _detailRow('Total del producto', _money(subtotal), emphasize: true),
          ],
          if (item['negative_inventory'] == true ||
              (item['stock_after_sale'] != null &&
                  _number(item['stock_after_sale']) < 0)) ...[
            const SizedBox(height: 8),
            const Text('Venta con inventario negativo. Se requería actualizar el inventario.',
                style: TextStyle(color: Colors.red, fontSize: 12)),
          ],
        ],
      ),
    );
  }
  Widget _productsSection(List<dynamic> products) {
    return _infoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Productos'),
          if (products.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'No hay productos registrados.',
                style: TextStyle(
                  color: _muted,
                  fontSize: 13,
                ),
              ),
            )
          else
            ...products.map((raw) {
              final item = raw is Map
                  ? Map<String, dynamic>.from(raw)
                  : <String, dynamic>{};
              return _productItem(item);
            }),
        ],
      ),
    );
  }
  String _paymentName(Map<dynamic, dynamic> payment) {
    final value = payment['payment_methods_name'] ??
        payment['name_payment_methods'] ??
        payment['id_payment_methods'] ??
        payment['name'] ??
        'Forma de pago';
    return value.toString();
  }
  Widget _paymentMethods(dynamic payments) {
    if (payments is List) {
      final items = payments.whereType<Map>().toList();
      if (items.isEmpty) {
        return const SizedBox.shrink();
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final payment in items)
            _detailRow(
              _paymentName(payment),
              _money(
                _number(
                  payment['amount'] ??
                      payment['amount_payment'] ??
                      payment['total'],
                ),
              ),
            ),
        ],
      );
    }
    if (payments is Map) {
      return _detailRow(
        _paymentName(payments),
        payments['amount'] != null
            ? _money(_number(payments['amount']))
            : '',
      );
    }
    if (payments != null &&
        payments.toString().trim().isNotEmpty) {
      return _detailRow(
        'Forma de pago',
        payments.toString(),
      );
    }
    return const SizedBox.shrink();
  }
  Widget _paymentSection(Map<String, dynamic> data) {
    final total = _number(data['total_sale']);
    final payments = data['payment_method'];
    return _infoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Resumen de pago'),
          _paymentMethods(payments),
          if (data['cash_received'] != null)
            _detailRow(
              'Efectivo recibido',
              _money(
                _number(data['cash_received']),
              ),
            ),
          if (data['change'] != null)
            _detailRow(
              'Cambio',
              _money(
                _number(data['change']),
              ),
            ),
          const Divider(
            height: 30,
            color: _border,
          ),
          if (_number(data['total_discount']) > 0)
            _detailRow('Descuento total', _money(_number(data['total_discount'])), valueColor: Colors.green),
          _detailRow(
            'Total de la venta',
            _money(total),
            emphasize: true,
          ),
        ],
      ),
    );
  }
  Widget _content(Map<String, dynamic> data) {
    final id = _branchId(
      data['id_branch'] ?? data['id_branches'],
    );
    if (!_admin &&
        (id.isEmpty || !_assigned.contains(id))) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No tienes permiso para consultar esta venta.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final canceled = data['sale_status'] == false;
    final products = data['products'] is List
        ? data['products'] as List
        : <dynamic>[];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: 1100,
        ),
        child: ListView(
          padding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 20,
          ),
          children: [
            _header(canceled),
            const SizedBox(height: 26),
            _generalSection(
              data,
              id,
              canceled,
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 680) {
                  return Column(
                    children: [
                      _productsSection(products),
                      const SizedBox(height: 16),
                      _paymentSection(data),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _productsSection(products),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _paymentSection(data),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: StreamBuilder<
            DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('sales')
              .doc(widget.saleId)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Error al consultar la venta: ${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(
                  color: _teal,
                ),
              );
            }
            if (!snapshot.data!.exists) {
              return const Center(
                child: Text(
                  'La venta no existe.',
                ),
              );
            }
            final data = snapshot.data!.data() ??
                <String, dynamic>{};
            return _content(data);
          },
        ),
      ),
    );
  }
}

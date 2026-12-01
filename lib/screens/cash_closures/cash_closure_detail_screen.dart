import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../models/cash_closure_model.dart';
import '../../services/cash_closure_service.dart';
import '../orders/orders_screen.dart';

const Color primary = Color(0xFF61B8C4);
const Color background = Color(0xFFF5F7F9);
const Color dark = Color(0xFF263238);
const Color muted = Color(0xFF707780);
const Color orange = Color(0xFFE68A00);
const Color red = Color(0xFFDC2626);
const Color green = Color(0xFF159A75);
class CashClosureDetailScreen extends StatefulWidget {
  final String closureId;
  const CashClosureDetailScreen({
    super.key,
    required this.closureId,
  });
  @override
  State<CashClosureDetailScreen> createState() =>
      _CashClosureDetailScreenState();
}
class _CashClosureDetailScreenState
    extends State<CashClosureDetailScreen> {
  final CashClosureService _service = CashClosureService();
  late Future<_DetailData> _future;
  @override
  void initState() {
    super.initState();
    _future = _load();
  }
  Future<_DetailData> _load() async {
    final closure =
        await _service.getCashClosureById(widget.closureId);
    if (closure == null) {
      throw Exception('No se encontró el cierre seleccionado.');
    }
    final results = await Future.wait<dynamic>([
      _service.calculateSalesSummary(closure.idClosure),
      _loadBranchInfo(closure.idBranch),
      _service.calculateOrderPaymentsSummary(closure.idClosure),
    ]);
    return _DetailData(
      closure: closure,
      payments: Map<String, double>.from(results[0]['sale_payment_methods'] as Map),
      saleDetails: Map<String, List<double>>.from(results[0]['sale_payment_details'] as Map),
      branchName: (results[1] as _BranchInfo).name,
      branchImageUrl: (results[1] as _BranchInfo).imageUrl,
      orderPayments: Map<String, dynamic>.from(results[2] as Map),
    );
  }
  Future<_BranchInfo> _loadBranchInfo(String branchId) async {
    final db = FirebaseFirestore.instance;
    for (final collectionName in ['branches', 'sucursales']) {
      try {
        final doc =
            await db.collection(collectionName).doc(branchId).get();
        if (doc.exists) {
          final data = doc.data() ?? {};
          return _BranchInfo(
            name: _firstString(data, [
                  'branch_name',
                  'branchName',
                  'name',
                  'nombre',
                  'sucursal',
                ]) ??
                'Sucursal',
            imageUrl: _firstString(data, [
              'branch_logo',
              'image_url',
              'imageUrl',
              'photo_url',
              'photoUrl',
              'logo_url',
              'logoUrl',
              'imagen',
              'imagen_url',
              'foto',
              'logo',
              'image',
            ]),
          );
        }
      } catch (_) {}
    }
    for (final collectionName in ['branches', 'sucursales']) {
      try {
        final query = await db
            .collection(collectionName)
            .where('id', isEqualTo: branchId)
            .limit(1)
            .get();
        if (query.docs.isNotEmpty) {
          final data = query.docs.first.data();
          return _BranchInfo(
            name: _firstString(data, [
                  'branch_name',
                  'branchName',
                  'name',
                  'nombre',
                  'sucursal',
                ]) ??
                'Sucursal',
            imageUrl: _firstString(data, [
              'branch_logo',
              'image_url',
              'imageUrl',
              'photo_url',
              'photoUrl',
              'logo_url',
              'logoUrl',
              'imagen',
              'imagen_url',
              'foto',
              'logo',
              'image',
            ]),
          );
        }
      } catch (_) {}
    }
    return const _BranchInfo(
      name: 'Sucursal',
      imageUrl: null,
    );
  }
  String? _firstString(
    Map<String, dynamic> data,
    List<String> keys,
  ) {
    for (final key in keys) {
      final value = data[key];
      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    return null;
  }
  Future<void> _refresh() async {
    final future = _load();
    setState(() {
      _future = future;
    });
    await future;
  }
  String _money(double value) {
    final negative = value < 0;
    final parts = value.abs().toStringAsFixed(2).split('.');
    final entero = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => ',',
    );
    return '${negative ? '-' : ''}\$$entero.${parts[1]}';
  }
 String _date(DateTime? date) {
  if (date == null) return 'Pendiente';
  final local = date.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'p.m.' : 'a.m.';
  return '${local.day.toString().padLeft(2, '0')}/'
      '${local.month.toString().padLeft(2, '0')}/'
      '${local.year} '
      '$hour:$minute $period';
  }

  Widget _generalField(
    String label,
    String value, {
    double fontSize = 14,
    Color? valueColor,
  }) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: muted,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          value.isEmpty ? 'No disponible' : value,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: valueColor ?? dark,
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
Widget _header(_DetailData data) {
  final c = data.closure;
  Widget field(
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 12,
      ),
      child: _generalField(
        label,
        value,
        fontSize: 14,
        valueColor: valueColor,
      ),
    );
  }
  Widget divider() {
    return Container(
      width: 1,
      height: 48,
      color: const Color(0xFFE5E7EB),
    );
  }
  return LayoutBuilder(
    builder: (context, constraints) {
      final isMobile = constraints.maxWidth < 600;
      return Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 10 : 16,
          vertical: isMobile ? 12 : 22,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFFE8ECEF),
          ),
        ),
        child: isMobile
            ? Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: field(
                          'Sucursal',
                          data.branchName,
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 55,
                        color: const Color(0xFFE5E7EB),
                      ),
                      Expanded(
                        child: field(
                          'Apertura',
                          _date(c.openingDate),
                        ),
                      ),
                    ],
                  ),
                  const Divider(
                    height: 1,
                    color: Color(0xFFE5E7EB),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: field(
                          'Cierre',
                          _date(c.closingDate),
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 55,
                        color: const Color(0xFFE5E7EB),
                      ),
                      Expanded(
                        child: field(
                          'Estado',
                          c.statusClosing ? 'Cerrada' : 'Abierta',
                          valueColor:
                              c.statusClosing ? green : red,
                        ),
                      ),
                    ],
                  ),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: field(
                      'Sucursal',
                      data.branchName,
                    ),
                  ),
                  divider(),
                  Expanded(
                    child: field(
                      'Apertura',
                      _date(c.openingDate),
                    ),
                  ),
                  divider(),
                  Expanded(
                    child: field(
                      'Cierre',
                      _date(c.closingDate),
                    ),
                  ),
                  divider(),
                  Expanded(
                    child: field(
                      'Estado',
                      c.statusClosing ? 'Cerrada' : 'Abierta',
                      valueColor:
                          c.statusClosing ? green : red,
                    ),
                  ),
                ],
              ),
      );
    },
  );
}
  Widget _twoColumnRow(
    String leftLabel,
    String leftValue,
    String rightLabel,
    String rightValue, {
    Color leftColor = dark,
    Color rightColor = dark,
    bool prominent = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _columnInfo(
            leftLabel,
            leftValue,
            valueColor: leftColor,
            prominent: prominent,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _columnInfo(
            rightLabel,
            rightValue,
            valueColor: rightColor,
            prominent: prominent,
          ),
        ),
      ],
    );
  }
  Widget _columnInfo(
    String label,
    String value, {
    Color valueColor = dark,
    bool prominent = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: muted,
            fontSize: 12,
            fontWeight: prominent
                ? FontWeight.w600
                : FontWeight.w400,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: valueColor,
            fontSize: prominent ? 17 : 14,
            fontWeight: prominent
                ? FontWeight.w800
                : FontWeight.w700,
          ),
        ),
      ],
    );
  }
Widget _initial(CashClosureModel c) {
  final configured = c.configuredInitialCash;
  final hasConfiguredAmount = configured != null;
  final difference = configured == null
      ? 0.0
      : ((c.initialCash - configured) * 100).round() / 100;
  final matchesConfigured = hasConfiguredAmount && difference == 0;
  final shortage = hasConfiguredAmount && difference < 0;
  final initialColor = !hasConfiguredAmount
      ? primary
      : matchesConfigured
          ? green
          : shortage
              ? red
              : orange;
  final statusColor = !hasConfiguredAmount
      ? muted
      : initialColor;
  final statusText = !hasConfiguredAmount
      ? 'No hay importe configurado para comparar'
      : matchesConfigured
          ? 'El importe coincide con lo configurado'
          : shortage
              ? 'Faltante de efectivo: ${_money(difference.abs())}'
              : 'Sobrante de efectivo: ${_money(difference)}';
  final statusIcon = !hasConfiguredAmount
    ? Icons.info_outline_rounded
    : matchesConfigured
        ? Icons.check_circle_outline
        : Icons.warning_amber_rounded;
  return _card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title('Efectivo inicial'),
        const SizedBox(height: 20),
        _twoColumnRow(
          'Importe de apertura',
          _money(c.initialCash),
          'Importe configurado',
          configured != null
              ? _money(configured)
              : 'No configurado',
          leftColor: initialColor,
        ),
        const SizedBox(height: 18),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: statusColor.withAlpha(20),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: statusColor.withAlpha(55),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                statusIcon,
                color: statusColor,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  statusText,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
  Widget _payments(_DetailData data) {
    final entries = data.payments.entries
        .where((entry) => entry.value != 0)
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('Desglose de ventas por forma de pago'),
          const SizedBox(height: 20),
          if (entries.isEmpty)
            const Text(
              'No se registraron ventas durante este turno.',
              style: TextStyle(color: muted),
            )
          else
            ...entries.map((entry) => _salePaymentGroup(entry, data.saleDetails[entry.key] ?? const <double>[])),
          const Divider(height: 28),
          _twoColumnRow(
            'Número de ventas',
            '${data.closure.saleCount}',
            'Total de ventas',
            _money(data.closure.totalSale),
            prominent: true,
          ),
        ],
      ),
    );
  }
  Widget _salePaymentGroup(MapEntry<String, double> entry, List<double> amounts, 
  {String itemLabel = 'Venta', String emptyLabel = 'Sin ventas'}) {
    final name = entry.key.isEmpty ? 
    'Método no identificado' : entry.key[0].toUpperCase() + entry.key.substring(1);
    Widget line(String label, double amount, {bool total = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Expanded(child: Text(label, style: TextStyle(color:
         total ? dark : muted, fontWeight: total ? FontWeight.w700 : FontWeight.w400))),
        const SizedBox(width: 8),
        Text(_money(amount), style: TextStyle(color: dark, fontWeight: total 
        ? FontWeight.w700 : FontWeight.w500)),
      ]),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE8EDF1)),
       borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name, style: const TextStyle(color: primary, fontWeight: FontWeight.w700, fontSize: 15)),
        const SizedBox(height: 8),
        for (var i = 0; i < amounts.length; i++) line('$itemLabel ${i + 1}', amounts[i]),
        if (amounts.isEmpty) Text(emptyLabel, style: const TextStyle(color: muted)),
        const Divider(),
        line('Total', entry.value, total: true),
      ]),
    );
  }
Widget _orderPayments(_DetailData data) {
  final summary = data.orderPayments;
  final count = (summary['order_count'] as num?)?.toInt() ?? 0;
  final total = (summary['total_received'] as num?)?.toDouble() ?? 0;
  final methods = Map<String, double>.from(
    summary['payment_methods'] as Map? ?? {},
  );
  final details = Map<String, List<double>>.from(
    summary['order_payment_details'] as Map? ?? {},
  );
  final entries = methods.entries
      .where((entry) => entry.value != 0)
      .toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  if (count == 0 && total == 0 && entries.isEmpty) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('Cobros de pedidos'),
          const SizedBox(height: 18),
          const Text(
            'No se registraron cobros de pedidos durante este turno.',
            style: TextStyle(color: muted),
          ),
        ],
      ),
    );
  }
  return _card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title('Cobros de pedidos'),
        const SizedBox(height: 18),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Pedidos con cobros',
                style: TextStyle(
                  color: dark,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: count == 0
                  ? null
                  : () {
                      final orderIds = List<String>.from(
                        summary['order_ids'] ?? [],
                      );
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => OrdersScreen(
                            cashClosureOrderIds: orderIds.toSet(),
                          ),
                        ),
                      );
                    },
              iconAlignment: IconAlignment.end,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF63B7C4),
                disabledForegroundColor: const Color(0xFFB0BEC5),
                backgroundColor: const Color(0xFFEEF7F9),
                disabledBackgroundColor: const Color(0xFFF5F5F5),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                minimumSize: const Size(0, 38),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
              icon: const Icon(
                Icons.chevron_right_rounded,
                size: 22,
              ),
              label: Text(
                '$count',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (entries.isEmpty)
          const Text(
            'No se registraron cobros de pedidos durante este turno.',
            style: TextStyle(color: muted),
          )
        else
          ...entries.map((entry) => _salePaymentGroup(
            entry, details[entry.key] ?? const <double>[],
            itemLabel: 'Pedido', emptyLabel: 'Sin pedidos',
          )),
        const Divider(height: 28),
        _twoColumnRow(
          'Total recibido por pedidos',
          _money(total),
          '',
          '',
          leftColor: green,
          prominent: true,
        ),
      ],
    ),
  );
}
  Widget _closing(CashClosureModel c) {
    final difference = c.difference;
    final balanced = difference == 0;
    final shortage = difference < 0;
    final color = balanced
        ? green
        : shortage
            ? red
            : Colors.orange.shade800;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('Efectivo final'),
          const SizedBox(height: 20),
          _twoColumnRow(
            'Efectivo inicial',
            _money(c.initialCash),
            'Ventas en efectivo',
            _money(c.cashSale),
          ),
          const Divider(height: 28),
          _twoColumnRow(
            'Efectivo esperado',
            _money(c.expectedCash),
            'Efectivo contado',
            _money(c.recordedCash),
            prominent: true,
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: color.withAlpha(20),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  balanced
                      ? Icons.check_circle_outline
                      : Icons.warning_amber_rounded,
                  color: color,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    balanced
                        ? 'Caja cuadrada'
                        : shortage
                            ? 'Faltante de efectivo'
                            : 'Sobrante de efectivo',
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  _money(difference),
                  style: TextStyle(
                    color: color,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
Widget _comments(CashClosureModel c) {
  final initial = (c.initialCashComment ?? '').trim();
  final closing = (c.closingComment ?? '').trim();
  if (initial.isEmpty && closing.isEmpty) {
    return const SizedBox.shrink();
  }
  Widget commentBox({
    required String title,
    required String comment,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color.withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                color: color,
                size: 21,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            comment,
            style: const TextStyle(
              color: dark,
              fontSize: 14,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
  return _card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title('Comentarios'),
        const SizedBox(height: 18),
        if (initial.isNotEmpty)
          commentBox(
            title: 'Comentario de apertura',
            comment: initial,
            icon: Icons.lock_open_outlined,
            color: orange,
          ),
        if (initial.isNotEmpty && closing.isNotEmpty)
          const SizedBox(height: 14),
        if (closing.isNotEmpty)
          commentBox(
            title: 'Comentario de cierre',
            comment: closing,
            icon: Icons.lock_outline,
            color: orange,
          ),
      ],
    ),
  );
}
  Widget _title(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: dark,
        fontWeight: FontWeight.w700,
        fontSize: 17,
      ),
    );
  }
  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: const Color(0xFFE8EDF1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(8),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }
  Widget _equalHeightRow(
    Widget left,
    Widget right,
  ) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: left),
          const SizedBox(width: 14),
          Expanded(child: right),
        ],
      ),
    );
  }
  Widget _contentLayout(
    _DetailData data,
    double availableWidth,
  ) {
    final isWide = availableWidth >= 700;
    if (!isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _initial(data.closure),
          const SizedBox(height: 14),
          _closing(data.closure),
          const SizedBox(height: 14),
          _payments(data),
          const SizedBox(height: 14),
          _orderPayments(data),
          const SizedBox(height: 14),
          _comments(data.closure),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _equalHeightRow(
          _initial(data.closure),
          _payments(data),
        ),
        const SizedBox(height: 14),
        _equalHeightRow(
          _closing(data.closure),
          _orderPayments(data),
        ),
        const SizedBox(height: 14),
        _comments(data.closure),
      ],
    );
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: FutureBuilder<_DetailData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState ==
              ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(
                color: primary,
              ),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'No se pudo cargar el detalle.',
                      style: TextStyle(
                        color: dark,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: muted),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _refresh,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            );
          }
          final data = snapshot.data!;
          return LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth > 1100
                  ? 1100.0
                  : constraints.maxWidth;
              return Center(
                child: SizedBox(
                  width: width,
                  child: RefreshIndicator(
                    onRefresh: _refresh,
                    color: primary,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () =>
                                Navigator.of(context).maybePop(),
                            style: TextButton.styleFrom(
                              foregroundColor: primary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 6,
                              ),
                            ),
                            icon: const Icon(
                              Icons.arrow_back_rounded,
                              size: 20,
                            ),
                            label: const Text(
                              'Regresar',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Center(
                          child: Text(
                            'Resumen de caja',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: dark,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Consulta los movimientos y el estado de tu caja',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: muted,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 25),
                        _header(data),
                        const SizedBox(height: 14),
                        _contentLayout(
                          data,
                          width - 32,
                        ),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
class _BranchInfo {
  final String name;
  final String? imageUrl;
  const _BranchInfo({
    required this.name,
    required this.imageUrl,
  });
}
class _DetailData {
  final CashClosureModel closure;
  final Map<String, double> payments;
  final Map<String, List<double>> saleDetails;
  final String branchName;
  final String? branchImageUrl;
  final Map<String, dynamic> orderPayments;
  const _DetailData({
    required this.closure,
    required this.payments,
    required this.saleDetails,
    required this.branchName,
    required this.branchImageUrl,
    required this.orderPayments,
  });
}

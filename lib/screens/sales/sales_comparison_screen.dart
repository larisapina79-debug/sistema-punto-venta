import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
const teal = Color(0xFF58B8C8);
const dark = Color(0xFF26353D);
const muted = Color(0xFF74818A);
const border = Color(0xFFDCE8ED);
const fieldBg = Color(0xFFEDF7F9);
class SalesComparisonScreen extends StatefulWidget {
  final Set<String>? allowedBranchIds;
  const SalesComparisonScreen({
    super.key,
    this.allowedBranchIds,
  });
  @override
  State<SalesComparisonScreen> createState() =>
      _SalesComparisonScreenState();
}
class _SalesComparisonScreenState
    extends State<SalesComparisonScreen> {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final LayerLink _branchLink = LayerLink();
  final GlobalKey _branchKey = GlobalKey();
  OverlayEntry? _branchOverlay;
  String _branchSearch = '';
  String _selectedBranch = '';
  String _period = 'Este mes';
  bool _rankByAmount = false;
  late DateTime _from;
  late DateTime _to;
  @override
  void initState() {
    super.initState();
    _setPeriod('Este mes');
  }
  @override
  void dispose() {
    _closeBranchMenu();
    super.dispose();
  }
  DateTime _day(DateTime d) =>
      DateTime(d.year, d.month, d.day);
  void _setPeriod(String value) {
    final now = _day(DateTime.now());
    if (value == 'Hoy') {
      _from = now;
      _to = now;
    } else if (value == 'Esta semana') {
      _from = now.subtract(
        Duration(days: now.weekday - 1),
      );
      _to = _from.add(const Duration(days: 6));
    } else {
      _from = DateTime(now.year, now.month, 1);
      _to = DateTime(now.year, now.month + 1, 0);
    }
    _period = value;
  }
  double _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(
          '${value ?? ''}'
              .replaceAll(',', '')
              .replaceAll(r'$', '')
              .trim(),
        ) ??
        0;
  }
  DateTime? _date(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
  String _money(num value) {
    final negative = value < 0;
    final parts = value.abs().toStringAsFixed(2).split('.');
    final digits = parts.first;
    final result = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        result.write(',');
      }
      result.write(digits[i]);
    }
    return '${negative ? '-' : ''}\$${result.toString()}.${parts.last}';
  }
  String _dateText(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }
  Future<void> _selectDate(bool isFrom) async {
    DateTime selected = isFrom ? _from : _to;
    final result = await showDialog<DateTime>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Theme(
                    data: Theme.of(dialogContext).copyWith(
                      colorScheme: Theme.of(dialogContext)
                          .colorScheme
                          .copyWith(
                            primary: teal,
                            onPrimary: Colors.white,
                          ),
                    ),
                    child: CalendarDatePicker(
                      initialDate: selected,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                      onDateChanged: (date) {
                        selected = date;
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: () =>
                            Navigator.pop(dialogContext),
                        style: OutlinedButton.styleFrom(
                          foregroundColor:
                              const Color(0xFFFF5722),
                          side: const BorderSide(
                            color: Color(0xFFFF5722),
                          ),
                        ),
                        child: const Text('Cancelar'),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton(
                        onPressed: () =>
                            Navigator.pop(dialogContext, selected),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: dark,
                          backgroundColor: fieldBg,
                          side: const BorderSide(
                            color: teal,
                            width: 1.5,
                          ),
                        ),
                        child: const Text('Aceptar'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (result == null || !mounted) return;
    setState(() {
      if (isFrom) {
        _from = result;
        if (_from.isAfter(_to)) _to = _from;
      } else {
        _to = result;
        if (_to.isBefore(_from)) _from = _to;
      }
      _period = 'Personalizado';
    });
  }
  void _closeBranchMenu() {
    _branchOverlay?.remove();
    _branchOverlay?.dispose();
    _branchOverlay = null;
  }
  void _openBranchMenu(Map<String, String> branches) {
    if (_branchOverlay != null) {
      _closeBranchMenu();
      return;
    }
    _branchSearch = '';
    final render = _branchKey.currentContext?.findRenderObject();
    if (render is! RenderBox) return;
    final double width = render.size.width;
    _branchOverlay = OverlayEntry(
      builder: (overlayContext) {
        return StatefulBuilder(
          builder: (context, updateMenu) {
            final entries = branches.entries.where((entry) {
              if (_branchSearch.isEmpty) return true;
              return entry.value
                  .toLowerCase()
                  .contains(_branchSearch.toLowerCase());
            }).toList()
              ..sort((a, b) =>
                  a.value.compareTo(b.value));
            return Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _closeBranchMenu,
                    child: const SizedBox.expand(),
                  ),
                ),
                CompositedTransformFollower(
                  link: _branchLink,
                  showWhenUnlinked: false,
                  targetAnchor: Alignment.bottomLeft,
                  followerAnchor: Alignment.topLeft,
                  offset: const Offset(0, 6),
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      width: width,
                      constraints: const BoxConstraints(
                        maxHeight: 420,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius:
                            BorderRadius.circular(16),
                        border: Border.all(
                          color: teal,
                          width: 1.3,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: 0.08,
                            ),
                            blurRadius: 12,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextField(
                              onChanged: (value) {
                                updateMenu(() {
                                  _branchSearch = value;
                                });
                              },
                              decoration: InputDecoration(
                                hintText: 'Buscar sucursal...',
                                hintStyle: const TextStyle(
                                  fontSize: 13,
                                ),
                                prefixIcon: const Icon(
                                  Icons.search,
                                  color: teal,
                                ),
                                isDense: true,
                                filled: true,
                                fillColor: Colors.white,
                                contentPadding:
                                    const EdgeInsets.symmetric(
                                  vertical: 14,
                                  horizontal: 12,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFE0E0E0),
                                    width: 1.5,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: teal,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Flexible(
                              child: ListView(
                                shrinkWrap: true,
                                padding: EdgeInsets.zero,
                                children: [
                                  if (_branchSearch.isEmpty ||
                                      'Todas'
                                          .contains(
                                        _branchSearch.toLowerCase(),
                                      ))
                                    _branchOption(
                                      'Todas',
                                      '',
                                    ),
                                  ...entries.map(
                                    (entry) => _branchOption(
                                      entry.value,
                                      entry.key,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    Overlay.of(context).insert(_branchOverlay!);
  }
Widget _branchOption(String name, String id) {
  final selected = _selectedBranch == id;
  return InkWell(
    onTap: () {
      _closeBranchMenu();
      setState(() => _selectedBranch = id);
    },
    borderRadius: BorderRadius.circular(9),
    child: SizedBox(
      height: 60,
      child: Row(
        children: [
          const SizedBox(width: 8),
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? teal : Colors.white,
              border: selected
                  ? null
                  : Border.all(
                      color: const Color(0xFFDADADA),
                      width: 2.5,
                    ),
            ),
            child: selected
                ? const Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: 20,
                  )
                : null,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: dark,
                fontSize: 16,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    ),
  );
}
  Widget _dateButton(
    String label,
    DateTime date,
    bool isFrom,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              color: dark,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(height: 7),
        SizedBox(
          height: 49,
          child: OutlinedButton(
            onPressed: () => _selectDate(isFrom),
            style: OutlinedButton.styleFrom(
              backgroundColor: fieldBg,
              foregroundColor: dark,
              side: const BorderSide(
                color: teal,
                width: 1.4,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  color: teal,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _dateText(date),
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
  Widget _periodButtons() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(
          child: Text(
            'Periodo',
            style: TextStyle(fontSize: 14, color: dark),
          ),
        ),
        const SizedBox(height: 7),
        Container(
          height: 49,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              for (final period in [
                'Hoy',
                'Esta semana',
                'Este mes',
              ])
                Expanded(
                  child: InkWell(
                    onTap: () {
                      setState(() => _setPeriod(period));
                    },
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _period == period
                            ? fieldBg
                            : Colors.transparent,
                        borderRadius:
                            BorderRadius.circular(9),
                        border: _period == period
                            ? Border.all(
                                color: teal,
                                width: 1.3,
                              )
                            : null,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          period,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: _period == period
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: dark,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
  Widget _branchButton(Map<String, String> branches) {
    final selectedName = _selectedBranch.isEmpty
        ? 'Sucursales'
        : branches[_selectedBranch] ??
            'Sucursales';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(
          child: Text(
            'Sucursal',
            style: TextStyle(fontSize: 14, color: dark),
          ),
        ),
        const SizedBox(height: 7),
        CompositedTransformTarget(
          link: _branchLink,
          child: SizedBox(
            key: _branchKey,
            height: 49,
            child: OutlinedButton(
              onPressed: () => _openBranchMenu(branches),
              style: OutlinedButton.styleFrom(
                backgroundColor: fieldBg,
                foregroundColor: dark,
                side: const BorderSide(
                  color: teal,
                  width: 1.4,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text(
                        selectedName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Icon(
                      Icons.keyboard_arrow_down,
                      size: 19,
                      color: teal,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
  Widget _filters(
    Map<String, String> branches,
    bool mobile,
  ) {
    if (mobile) {
      return Column(
        children: [
          _periodButtons(),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _dateButton('Desde', _from, true),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _dateButton('Hasta', _to, false),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _branchButton(branches),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          flex: 15,
          child: _periodButtons(),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 10,
          child: _dateButton('Desde', _from, true),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 10,
          child: _dateButton('Hasta', _to, false),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 12,
          child: _branchButton(branches),
        ),
      ],
    );
  }
  Widget _panel({
    required String title,
    String? subtitle,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: border,
          width: 1.1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: dark,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 5),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 13,
                color: muted,
              ),
            ),
          ],
          const SizedBox(height: 22),
          child,
        ],
      ),
    );
  }
  Widget _topProductRow({
    required int position,
    required String name,
    required String saleType,
    required double units,
    required double amount,
    required double maxUnits,
  }) {
    final fraction =
        maxUnits <= 0 ? 0.0 : (_rankByAmount ? amount : units) / maxUnits;
    return Padding(
      padding: const EdgeInsets.only(bottom: 17),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: teal,
            child: Text(
              '$position',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: dark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Cantidad: ${units.toStringAsFixed(units % 1 == 0 ? 0 : 2)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: dark,
                      ),
                    ),
                  ],
                ),
                Text('Forma de venta: $saleType',
                  style: const TextStyle(fontSize: 12, color: muted)),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(
                    value: fraction.clamp(0.0, 1.0),
                    minHeight: 6,
                    color: teal,
                    backgroundColor: fieldBg,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Importe vendido: ${_money(amount)}',
                  style: const TextStyle(
                    color: muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
  Widget _branchDetailRow({
    required String name,
    required int count,
    required double amount,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              name,
              style: const TextStyle(
                fontSize: 14,
                color: dark,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              '$count ventas',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: muted,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              _money(amount),
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: dark,
              ),
            ),
          ),
        ],
      ),
    );
  }
  Widget _chart(
    List<_BranchSales> values,
    double maxValue,
  ) {
    if (values.isEmpty) {
      return const SizedBox(
        height: 200,
        child: Center(
          child: Text('No hay ventas en este periodo'),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final chartWidth = math.max(
          constraints.maxWidth,
          values.length * 105.0,
        );
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: chartWidth,
            height: 310,
            child: CustomPaint(
              painter: _SalesChartPainter(
                values: values,
                maxValue: maxValue,
                money: _money,
              ),
            ),
          ),
        );
      },
    );
  }
  Widget _comparisonBody(
    Map<String, String> branches,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> sales,
    bool mobile,
  ) {
    final branchStats = <String, _BranchSales>{};
    for (final entry in branches.entries) {
      branchStats[entry.key] = _BranchSales(
        name: entry.value,
        count: 0,
        amount: 0,
      );
    }
    final products = <String, _ProductSales>{};
    double total = 0;
    int saleCount = 0;
    for (final doc in sales) {
      final data = doc.data();
      final date = _date(data['sale_data']);
      if (date == null) continue;
      final day = _day(date);
      if (day.isBefore(_from) || day.isAfter(_to)) {
        continue;
      }
      if (data['sale_status'] == false) continue;
      final branchId = '${data['id_branch'] ?? ''}';
      if (!branches.containsKey(branchId)) continue;
      if (_selectedBranch.isNotEmpty &&
          branchId != _selectedBranch) {
        continue;
      }
      final amount = _number(data['total_sale']);
      total += amount;
      saleCount++;
      final currentBranch = branchStats[branchId]!;
      branchStats[branchId] = _BranchSales(
        name: currentBranch.name,
        count: currentBranch.count + 1,
        amount: currentBranch.amount + amount,
      );
      final saleProducts = data['products'];
      if (saleProducts is List) {
        for (final item in saleProducts) {
          if (item is! Map) continue;
          final name =
              '${item['name_product'] ?? 'Producto'}';
          final quantity =
              _number(item['quantity_product']);
          final price =
              _number(item['unitPrince_product']);
          if (quantity <= 0 || !quantity.isFinite || !price.isFinite) continue;
          final productId = '${item['id_products'] ?? item['id_product'] ?? ''}'.trim();
          final typeId = '${item['id_type'] ?? ''}'.trim();
          final rawType = '${item['name_type'] ?? ''}'.trim();
          final saleType = rawType.isEmpty ? 'Sin especificar' : rawType;
          final productKey = productId.isEmpty ? 'name:$name' : 'id:$productId';
          final typeKey = typeId.isEmpty ? 'name:${saleType.toLowerCase()}' : 'id:$typeId';
          final key = '${productKey.length}:$productKey$typeKey';
          final current = products[key] ??
              _ProductSales(
                name: name,
                saleType: saleType,
                units: 0,
                amount: 0,
              );
          products[key] = _ProductSales(
            name: name,
            saleType: saleType,
            units: current.units + quantity,
            amount: ((current.amount * 100).round() + (quantity * price * 100).round()) / 100,
          );
        }
      }
    }
    final sortedBranches = branchStats.values.toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));
    num rankValue(_ProductSales p) => _rankByAmount ? (p.amount * 100).round() : p.units;
    final sortedProducts = products.values.toList()
      ..sort((a, b) {
        final primary = rankValue(b).compareTo(rankValue(a));
        if (primary != 0) return primary;
        final secondary = _rankByAmount ? b.units.compareTo(a.units) : b.amount.compareTo(a.amount);
        return secondary != 0 ? secondary : a.name.compareTo(b.name);
      });
    final maxAmount = sortedBranches.fold<double>(
      0,
      (previous, item) =>
          math.max(previous, item.amount),
    );
    final maxUnits = sortedProducts.fold<double>(
      0,
      (previous, item) =>
          math.max(previous, _rankByAmount ? item.amount : item.units),
    );
    final topProducts = sortedProducts.take(8).toList();
    if (topProducts.isNotEmpty) {
      topProducts.addAll(sortedProducts.skip(8).takeWhile(
        (p) => rankValue(p) == rankValue(topProducts.last),
      ));
    }
    final productsPanel = _panel(
      title: 'Productos más vendidos',
      subtitle: _rankByAmount
          ? 'Por importe generado por presentación · Los empates comparten posición.'
          : 'Por cantidad de cada presentación (sin convertir a piezas) · Los empates comparten posición.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Por cantidad')),
              ButtonSegment(value: true, label: Text('Por importe')),
            ],
            selected: {_rankByAmount},
            showSelectedIcon: false,
            onSelectionChanged: (value) => setState(() => _rankByAmount = value.first),
            style: ButtonStyle(
              foregroundColor: WidgetStateProperty.all(dark),
              side: WidgetStateProperty.all(const BorderSide(color: teal)),
              backgroundColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.selected) ? fieldBg : Colors.white),
            ),
          ),
          const SizedBox(height: 20),
          if (topProducts.isEmpty)
            const Text('No hay productos vendidos en este periodo.', style: TextStyle(color: muted)),
          for (final product in topProducts)
            _topProductRow(
              position: sortedProducts.indexWhere((p) => rankValue(p) == rankValue(product)) + 1,
              name: product.name,
              saleType: product.saleType,
              units: product.units,
              amount: product.amount,
              maxUnits: maxUnits,
            ),
        ],
      ),
    );
    final branchPanel = _panel(
      title: 'Detalle por sucursal',
      child: Column(
        children: [
          for (int i = 0;
              i < sortedBranches.length;
              i++) ...[
            _branchDetailRow(
              name: sortedBranches[i].name,
              count: sortedBranches[i].count,
              amount: sortedBranches[i].amount,
            ),
            if (i != sortedBranches.length - 1)
              const Divider(height: 1),
          ],
        ],
      ),
    );
    return Column(
      children: [
        _panel(
          title: 'Rendimiento por sucursal',
          subtitle:
              'Importe vendido · Comparación en tiempo real',
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ventas realizadas: $saleCount',
                      style: const TextStyle(
                        color: muted,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Text(
                    'Total: ${_money(total)}',
                    style: const TextStyle(
                      color: dark,
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 25),
              _chart(sortedBranches, maxAmount),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (mobile) ...[
          productsPanel,
          const SizedBox(height: 18),
          branchPanel,
        ] else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment:
                  CrossAxisAlignment.stretch,
              children: [
                Expanded(child: productsPanel),
                const SizedBox(width: 18),
                Expanded(child: branchPanel),
              ],
            ),
          ),
      ],
    );
  }
@override
Widget build(BuildContext context) {
  return LayoutBuilder(
    builder: (context, constraints) {
      final mobile = constraints.maxWidth < 650;
      return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db.collection('branches').snapshots(),
        builder: (context, branchSnapshot) {
          if (branchSnapshot.hasError) {
            return const Center(
              child: Text('Error al cargar sucursales'),
            );
          }
          if (!branchSnapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: teal),
            );
          }
          final branches = <String, String>{};
          for (final doc in branchSnapshot.data!.docs) {
            final data = doc.data();
            if (data['branch_status'] != true) continue;
            if (widget.allowedBranchIds != null &&
                !widget.allowedBranchIds!.contains(doc.id)) {
              continue;
            }
            branches[doc.id] =
                '${data['branch_name'] ?? doc.id}';
          }
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _db.collection('sales').snapshots(),
            builder: (context, saleSnapshot) {
              if (saleSnapshot.hasError) {
                return const Center(
                  child: Text('Error al cargar las ventas'),
                );
              }
              if (!saleSnapshot.hasData) {
                return const Center(
                  child: CircularProgressIndicator(color: teal),
                );
              }
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 20,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () {
                          _closeBranchMenu();
                          Navigator.of(context).maybePop();
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF63B7C4),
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
                      'Comparación de ventas',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF212121),
                      ),
                    ),
                    const SizedBox(height: 7),
                    const Text(
                      'Consulta y compara las ventas de tus sucursales',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: Color(0xFF757575),
                      ),
                    ),
                    const SizedBox(height: 28),
                    _filters(branches, mobile),
                    const SizedBox(height: 22),
                    _comparisonBody(
                      branches,
                      saleSnapshot.data!.docs,
                      mobile,
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    },
  );
}
}
class _BranchSales {
  final String name;
  final int count;
  final double amount;
  const _BranchSales({
    required this.name,
    required this.count,
    required this.amount,
  });
}
class _ProductSales {
  final String name;
  final String saleType;
  final double units;
  final double amount;
  const _ProductSales({
    required this.name,
    required this.saleType,
    required this.units,
    required this.amount,
  });
}
class _SalesChartPainter extends CustomPainter {
  final List<_BranchSales> values;
  final double maxValue;
  final String Function(num) money;
  const _SalesChartPainter({
    required this.values,
    required this.maxValue,
    required this.money,
  });
  void _text(
    Canvas canvas,
    String value,
    Offset offset, {
    double fontSize = 12,
    Color color = const Color(0xFF74818A),
    FontWeight weight = FontWeight.normal,
    double? maxWidth,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: weight,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '...',
    );
    painter.layout(
      maxWidth: maxWidth ?? double.infinity,
    );
    painter.paint(
      canvas,
      Offset(
        offset.dx - painter.width / 2,
        offset.dy,
      ),
    );
  }
  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    const left = 80.0;
    const top = 28.0;
    const bottom = 55.0;
    final plotHeight = size.height - top - bottom;
    final plotWidth = size.width - left - 12;
    final gridPaint = Paint()
      ..color = const Color(0xFFE2EBEF)
      ..strokeWidth = 1;
    final maximum =
        maxValue <= 0 ? 1.0 : maxValue * 1.15;
    for (int i = 0; i <= 4; i++) {
      final fraction = i / 4;
      final y =
          top + plotHeight * (1 - fraction);
      canvas.drawLine(
        Offset(left, y),
        Offset(size.width - 10, y),
        gridPaint,
      );
      _text(
        canvas,
        money(maximum * fraction),
        Offset(left / 2, y - 7),
        fontSize: 10,
      );
    }
    final slot = plotWidth / values.length;
    final barWidth =
        math.min(65.0, slot * 0.55);
    for (int i = 0; i < values.length; i++) {
      final item = values[i];
      final centerX =
          left + slot * (i + 0.5);
      final height = item.amount <= 0
          ? 0.0
          : plotHeight * item.amount / maximum;
      final rect = Rect.fromLTWH(
        centerX - barWidth / 2,
        top + plotHeight - height,
        barWidth,
        height,
      );
      final shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF12A5B4),
          Color(0xFF64C4CF),
        ],
      ).createShader(rect);
      final paint = Paint()..shader = shader;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect,
          const Radius.circular(9),
        ),
        paint,
      );
      _text(
        canvas,
        money(item.amount),
        Offset(
          centerX,
          top + plotHeight - height - 21,
        ),
        fontSize: 11,
        color: const Color(0xFF0795A7),
        weight: FontWeight.w700,
      );
      _text(
        canvas,
        item.name,
        Offset(
          centerX,
          top + plotHeight + 13,
        ),
        fontSize: 11,
        color: const Color(0xFF26353D),
        maxWidth: slot - 10,
      );
    }
  }
  @override
  bool shouldRepaint(
    covariant _SalesChartPainter oldDelegate,
  ) {
    return oldDelegate.values != values ||
        oldDelegate.maxValue != maxValue;
  }
}

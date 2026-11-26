import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
import '../../widgets/app_header.dart';
import '../../widgets/search.dart';
import 'sale_screen.dart';
import 'sales_comparison_screen.dart';
import 'sale_detail_screen.dart';
import 'ticket_sale_screen.dart';

const Color _accent = Color(0xFF63B7C4);
const Color _borderGrey = Color(0xFFE0E0E0);
const Color _green = Color(0xFF188038);
const Color _red = Color(0xFFF4512A);
const Color _dark = Color(0xFF212121);
const Color _muted = Color(0xFF757575);

String saleBranchId(Map<String, dynamic> data) {
  for (final key in ['id_branch', 'branch_id', 'id_branches', 'branchId']) {
    final value = data[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return '';
}

double saleNumber(dynamic value) {
  if (value is num) return value.toDouble();
  if (value == null) return 0;
  return double.tryParse(value.toString().replaceAll(',', '').replaceAll('\$', '').trim()) ?? 0;
}

int saleTotalCents(Map<String, dynamic> data) {
  final stored = data['total_sale'];
  if (stored != null) {
    final amount = saleNumber(stored);
    if (amount.isFinite) return (amount * 100).round();
  }
  final products = data['products'];
  if (products is! List) return 0;
  var cents = 0;
  for (final item in products.whereType<Map>()) {
    final net = item['subtotal_product'] ?? item['total_detailSale'] ?? item['subtotal'];
    final gross = item['subtotal_before_discount'] != null
        ? saleNumber(item['subtotal_before_discount'])
        : saleNumber(item['quantity_product']) *
            saleNumber(item['unitPrince_product'] ?? item['unitPrice_product']);
    final amount = net != null
        ? saleNumber(net)
        : gross - saleNumber(item['discount_amount']);
    if (amount.isFinite) cents += (amount * 100).round();
  }
  return cents;
}

DateTime? saleDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String) return DateTime.tryParse(value);
  return null;
}

String saleMoney(dynamic value) {
  final parts = saleNumber(value).toStringAsFixed(2).split('.');
  final whole = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'), (match) => ',');
  return '\$$whole.${parts[1]}';
}
OverlayEntry? _saleAlertEntry;
void _showSaleAlert(BuildContext context, String message, {bool error = true}) {
  _saleAlertEntry?.remove();
  _saleAlertEntry?.dispose();
  final overlay = Overlay.of(context, rootOverlay: true);
  final color = error ? const Color(0xFFD71920) : const Color(0xFF188038);
  final entry = OverlayEntry(builder: (context) => Positioned(
    top: MediaQuery.paddingOf(context).top + 24,
    left: 16,
    right: 16,
    child: Center(child: Material(
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
          decoration: BoxDecoration(
            color: error ? const Color(0xFFFFEEEE) : const Color(0xFFEAF6EE),
            border: Border.all(color: error ? const Color(0xFFFF9A9A) : const Color(0xFF8CCBA0)),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(error ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
              color: color, size: 25),
            const SizedBox(width: 20),
            Flexible(child: Text(message,
              style: TextStyle(color: color, fontSize: 17, fontWeight: FontWeight.w700))),
          ]),
        ),
      ),
    )),
  ));
  _saleAlertEntry = entry;
  overlay.insert(entry);
  Future.delayed(const Duration(seconds: 2), () {
    if (identical(_saleAlertEntry, entry)) _saleAlertEntry = null;
    if (entry.mounted) entry.remove();
    entry.dispose();
  });
}
class SaleHistoryScreen extends StatefulWidget {
  final Set<String>? allowedBranchIds;
  const SaleHistoryScreen({
    super.key,
    this.allowedBranchIds,
  });
  @override
  State<SaleHistoryScreen> createState() => _SaleHistoryScreenState();
}
class _SaleHistoryScreenState extends State<SaleHistoryScreen> {
  String saleSellerId(Map<String, dynamic> data) {
    for (final key in [
      'id_user',
      'id_users',
      'user_id',
      'idUser',
      'userId',
      'seller_id',
      'cashier_id',
      'created_by',
      'authUid',
    ]) {
      final value = data[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }
  String _search = '';
  final _searchCtrl = TextEditingController();
  String _period = 'Este mes';
  String _selectedBranch = '';
  DateTime? _from;
  DateTime? _to;
  int _page = 0;
  String _cardFilter = 'ninguna';
  Map<String, String> _branchNames = {};
  Map<String, String> _paymentNames = {};
  final GlobalKey _paymentMenuKey = GlobalKey();
  OverlayEntry? _paymentOverlay;
  final GlobalKey _branchMenuKey = GlobalKey();
  OverlayEntry? _branchOverlay;
  static const int _pageSize = 25;
  String get _role =>
      (Session.user?.roleUser ?? '').trim().toLowerCase();
  bool get _admin => _role == 'administrador';
  bool get _supervisor => _role == 'supervisor';
  bool get _employee => _role == 'empleado';
 
bool _canSeeSale(Map<String, dynamic> data) {
  if (_admin) return true;
  final branchId = saleBranchId(data);
  if (_supervisor) {
    return _canSeeBranch(branchId);
  }
  if (_employee) {
    final sellerId = saleSellerId(data);
    final currentUserId = Session.user?.idUser ?? '';
    return sellerId.isNotEmpty &&
        currentUserId.isNotEmpty &&
        sellerId == currentUserId &&
        _canSeeBranch(branchId);
  }
  return false;
}
  Set<String> get _assignedBranches =>
      (Session.user?.idBranches ?? [])
          .map((branch) => branch.id)
          .where((id) => id.isNotEmpty)
          .toSet();
  Set<String>? get _authorizedBranches {
    Set<String>? result;
    if (_admin) {
      result = null;
    } else if (_supervisor || _employee) {
      result = _assignedBranches;
    } else {
      result = <String>{};
    }
    if (widget.allowedBranchIds != null) {
      result = result == null
          ? {...widget.allowedBranchIds!}
          : result.intersection(widget.allowedBranchIds!);
    }
    return result;
  }
  bool _canSeeBranch(String id) {
    if (id.isEmpty) return false;
    final allowed = _authorizedBranches;
    return allowed == null || allowed.contains(id);
  }

  @override
  void initState() {
    super.initState();
    if (!_employee) _changePeriod('Este mes', notify: false);
    _loadBranches();
    _loadSaleReferences();
  }

 Future<void> _loadBranches() async {
  try {
    final snapshot = await FirebaseFirestore.instance
        .collection('branches')
        .where('branch_status', isEqualTo: true)
        .get();
    final allowed = _authorizedBranches;
    final names = <String, String>{};
    for (final doc in snapshot.docs) {
      if (allowed != null && !allowed.contains(doc.id)) {
        continue;
      }
      final data = doc.data();
      final name = [
        'name_branches',
        'branch_name',
        'name_branch',
        'name',
      ]
          .map((field) => data[field]?.toString().trim() ?? '')
          .firstWhere(
            (value) => value.isNotEmpty,
            orElse: () => '',
          );
      if (name.isNotEmpty) {
        names[doc.id] = name;
      }
    }
    if (!mounted) return;
    setState(() {
      _branchNames = names;
      if (_selectedBranch.isNotEmpty &&
          !_branchNames.containsKey(_selectedBranch)) {
        _selectedBranch = '';
      }
    });
  } catch (error) {
    debugPrint('Error al cargar sucursales activas: $error');
  }
}
  Future<void> _loadSaleReferences() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('payment_methods').get();
      final payments = <String, String>{};
      for (final doc in snapshot.docs) {
        final name = doc.data()['payment_methods_name']?.toString().trim() ?? '';
        if (name.isNotEmpty) payments[doc.id] = name;
      }
      if (!mounted) return;
      setState(() => _paymentNames = payments);
    } catch (error) {
      debugPrint('No se pudieron cargar formas de pago: $error');
    }
  }

  String _salePaymentName(Map<String, dynamic> data) {
    final names = <String>[];
    void add(dynamic value) {
      if (value == null) return;
      if (value is List) {
        for (final item in value) { add(item); }
      } else if (value is Map) {
        for (final key in ['payment_methods_name', 'name', 'method_name', 
        'payment_method_name', 'payment_method_id', 'id']) {
          if (value[key] != null) { add(value[key]); return; }
        }
      } else {
        final raw = value.toString().trim();
        if (raw.isEmpty) return;
        final name = _paymentNames[raw] ?? raw;
        if (!names.contains(name)) names.add(name);
      }
    }
    for (final key in ['payment_methods', 'payment_method', 'payment_method_name', 
    'payment_methods_name', 'payment_method_id', 'paymentMethod', 
    'paymentMethods', 'payment_type', 'payment_type_name']) {
      if (data[key] != null) { add(data[key]); if (names.isNotEmpty) break; }
    }
    return names.isEmpty ? 'No registrada' : names.join(' + ');
  }

  void _changePeriod(String value, {bool notify = true}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    void update() {
      _period = value;
      _page = 0;
      if (value == 'Hoy') {
        _from = today;
        _to = today;
      } else if (value == 'Esta semana') {
        _from = today.subtract(Duration(days: today.weekday - 1));
        _to = today.add(Duration(days: 7 - today.weekday));
      } else if (value == 'Este año') {
        _from = DateTime(now.year, 1, 1);
        _to = DateTime(now.year, 12, 31);
      } else {
        _from = DateTime(now.year, now.month, 1);
        _to = DateTime(now.year, now.month + 1, 0);
      }
    }
    if (notify) {
      setState(update);
    } else {
      update();
    }
  }

  String _dateLabel(DateTime? date) {
    if (date == null) return 'Seleccionar';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Future<void> _chooseDate(bool from) async {
    final picked = await showDialog<DateTime>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => _SalesCalendarDialog(
        initialDate: (from ? _from : _to) ?? DateTime.now(),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (from) {
        _from = picked;
        if (_to != null && _to!.isBefore(picked)) _to = picked;
      } else {
        _to = picked;
        if (_from != null && _from!.isAfter(picked)) _from = picked;
      }
      _period = 'Personalizado';
      _page = 0;
    });
  }

  void _openSalesComparison() {
    if (!_admin) return;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (dialogContext) {
        final size = MediaQuery.of(dialogContext).size;
        return Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: size.width > 888 ? 840 : size.width - 32,
            height: size.height * 0.90,
            child: SalesComparisonScreen(
              allowedBranchIds: _authorizedBranches,
            ),
          ),
        );
      },
    );
  }

  Future<void> _returnToSales() async {
    if (!_employee) return;
    if (await Navigator.of(context).maybePop()) return;
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => SaveScreen(allowedBranchIds: _authorizedBranches),
    ));
  }

  Widget _backButton() => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: _returnToSales,
      icon: const Icon(Icons.arrow_back, size: 20),
      label: const Text('Regresar', style: TextStyle(fontWeight: FontWeight.w700)),
      style: TextButton.styleFrom(
        foregroundColor: _accent,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
  );

  void _openDetails(String saleId) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (dialogContext) {
        final size = MediaQuery.of(dialogContext).size;
        return Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: size.width > 888 ? 840 : size.width - 32,
            height: size.height * 0.90,
            child: SaleDetailScreen(saleId: saleId),
          ),
        );
      },
    );
  }

  void _closeBranchMenu() {
    final entry = _branchOverlay;
    _branchOverlay = null;
    entry?.remove();
    entry?.dispose();
  }
 
void _openBranchMenu(
  String value,
  List<MapEntry<String, String>> options,
) {
  if (_branchOverlay != null) {
    _closeBranchMenu();
    return;
  }
  _closePaymentMethods();
  final button = _branchMenuKey.currentContext?.findRenderObject();
  if (button is! RenderBox || !button.hasSize) return;
  final overlay = Overlay.of(context);
  final box = overlay.context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return;
  final position = button.localToGlobal(
    Offset.zero,
    ancestor: box,
  );
  final screenHeight = box.size.height;
  final width = button.size.width;
  final left = position.dx;
  final below = position.dy + button.size.height + 6;
  final availableBelow = screenHeight - below - 12;
  final availableAbove = position.dy - 12;
  final showBelow =
      availableBelow >= 230 || availableBelow >= availableAbove;
  final available =
      showBelow ? availableBelow : availableAbove;
  final desiredHeight =
      (82.0 + (options.length + 1) * 48.0)
          .clamp(130.0, 380.0)
          .toDouble();
  final height = desiredHeight
      .clamp(100.0, available < 100 ? 100.0 : available)
      .toDouble();
  final top = showBelow
      ? below
      : position.dy - height - 6;
  final entries = <MapEntry<String, String>>[
    const MapEntry('', 'Todas'),
    ...options,
  ];
  _branchOverlay = OverlayEntry(
    builder: (_) => Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _closeBranchMenu,
            child: const ColoredBox(
              color: Colors.transparent,
            ),
          ),
        ),
        Positioned(
          left: left,
          top: top,
          width: width,
          height: height,
          child: Material(
            color: Colors.white,
            elevation: 7,
            shadowColor: Colors.black26,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(
                  color: _accent,
                  width: 1.2,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: _BranchSearchMenu(
                entries: entries,
                selected: value,
                onSelect: (id) {
                  _closeBranchMenu();
                  setState(() {
                    _selectedBranch = id;
                    _page = 0;
                  });
                },
              ),
            ),
          ),
        ),
      ],
    ),
  );
  overlay.insert(_branchOverlay!);
}

  void _closePaymentMethods() {
    final entry = _paymentOverlay;
    _paymentOverlay = null;
    entry?.remove();
    entry?.dispose();
  }

  void _openPaymentMethods() {
    _closeBranchMenu();
    if (_paymentOverlay != null) {
      _closePaymentMethods();
      return;
    }
    if (!_admin && !_supervisor) return;
    final allowed = _authorizedBranches;
    final branchId = _selectedBranch.isNotEmpty && _canSeeBranch(_selectedBranch)
        ? _selectedBranch
        : (allowed != null && allowed.length == 1 ? allowed.first : '');
    final button = _paymentMenuKey.currentContext?.findRenderObject();
    if (button is! RenderBox || !button.hasSize) return;
    final overlay = Overlay.of(context);
    final overlayBox = overlay.context.findRenderObject();
    if (overlayBox is! RenderBox || !overlayBox.hasSize) return;
    final position = button.localToGlobal(Offset.zero, ancestor: overlayBox);
    final screenWidth = overlayBox.size.width;
    final screenHeight = overlayBox.size.height;
    final width = (button.size.width < 300 ? 300.0 : button.size.width)
        .clamp(220.0, screenWidth - 24).toDouble();
    final below = position.dy + button.size.height + 5;
    final availableBelow = screenHeight - below - 12;
    final availableAbove = position.dy - 17;
    final left = position.dx.clamp(12.0, screenWidth - width - 12).toDouble();
    _paymentOverlay = OverlayEntry(builder: (overlayContext) => Stack(children: [
      Positioned.fill(child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _closePaymentMethods,
        child: const ColoredBox(color: Colors.transparent),
      )),
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('payment_methods').snapshots(),
        builder: (context, snapshot) {
          final count = snapshot.data?.docs.length ?? 2;
          final desiredHeight = (78.0 + count * 46.0).clamp(130.0, 340.0);
          final showBelow = availableBelow >= desiredHeight ||
              availableBelow >= availableAbove;
          final available = showBelow ? availableBelow : availableAbove;
          final height = desiredHeight.clamp(100.0, available < 100 ? 100.0 : available);
          final top = showBelow ? below : position.dy - height - 5;
          return Positioned(
            left: left, top: top, width: width, height: height,
            child: Material(
              color: Colors.white,
              elevation: 7,
              shadowColor: Colors.black26,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: _accent, width: 1.2),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: _BranchPaymentMethodsMenu(
                  branchId: branchId,
                  branchName: _branchNames[branchId] ?? 'Sucursal',
                ),
              ),
            ),
          );
        },
      ),
    ]));
    overlay.insert(_paymentOverlay!);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _closePaymentMethods();
    _closeBranchMenu();
    super.dispose();
  }

  Widget _metric(
    String title,
    String value,
    Color color,
    String subtitle, {
    required VoidCallback onTap,
    bool selected = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: Container(
      height: 104,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: selected ? color : _borderGrey, width: selected ? 2 : 1),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          Container(width: 4, color: color),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 11,
                    color: _muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
  String _formatTotal(double value) {
    final parts = value.toStringAsFixed(2).split('.');
    final integer = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => ',',
    );
    return '$integer.${parts[1]}';
  }

  Widget _saleCard(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    final canceled = data['sale_status'] == false;
    final color = canceled ? _red : _green;
    final branchId = saleBranchId(data);
    final branchName = _branchNames[branchId] ?? 'Sucursal';
    final total = '\$${_formatTotal(saleTotalCents(data) / 100)}';
    final paymentName = _salePaymentName(data);
    final date = saleDate(data['sale_data']);
    final dateText = date == null
        ? 'Sin fecha'
        : '${date.day.toString().padLeft(2, '0')}/'
          '${date.month.toString().padLeft(2, '0')}/${date.year}';
    final timeText = date == null
        ? 'Sin hora'
        : '${(date.hour % 12 == 0 ? 12 : date.hour % 12)}:'
          '${date.minute.toString().padLeft(2, '0')}'
          '${date.hour < 12 ? 'a.m' : 'p.m'}';
    void openDetails() {
      if (!_canSeeBranch(branchId)) return;
      _openDetails(doc.id);
    }

    Widget info(String label, String value) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: _muted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
    }
    final heading = Row(
      children: [
        Container(
          width: 4,
          height: 55,
          color: color,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            branchName,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
   final printButton = InkWell(
  borderRadius: BorderRadius.circular(12),
  onTap: () => SaleTicket.printNow(
    context,
    saleId: doc.id,
    sale: data,
  ),
  child: Container(
    width: 38,
    height: 36,
    decoration: BoxDecoration(
      color: _accent.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: _accent,
        width: 1.5,
      ),
    ),
    child: const Icon(
      Icons.print_outlined,
      color: _accent,
      size: 20,
    ),
  ),
);
    final detailsButton = TextButton(
      onPressed: openDetails,
      style: TextButton.styleFrom(
        foregroundColor: _accent,
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Ver detalles',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          SizedBox(width: 5),
          Icon(Icons.chevron_right, size: 20),
        ],
      ),
    );
    final status = canceled
        ? Container(
            height: 38,
            width: 130,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _red.withValues(alpha: 0.09),
              border: Border.all(color: _red, width: 1.4),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'Cancelada',
              style: TextStyle(
                color: _red,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        : null;
    return _PressableSaleCard(
      onTap: openDetails,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: MediaQuery.sizeOf(context).width < 550 ? 12 : 26,
          vertical: MediaQuery.sizeOf(context).width < 550 ? 10 : 20,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 520) {
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 4,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  branchName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              detailsButton,
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 3,
                                child: Column(children: [
                                  info('Fecha', dateText),
                                  const SizedBox(height: 14),
                                  info('Forma de pago', paymentName),
                                ]),
                              ),
                              Expanded(
                                flex: 2,
                                child: Column(children: [
                                  info('Hora', timeText),
                                  const SizedBox(height: 14),
                                  info('Total', total),
                                ]),
                              ),
                              Expanded(
                                flex: 2,
                                child: Center(child: printButton),
                              ),
                            ],
                          ),
                          if (status != null) ...[
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerRight,
                              child: status,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }
            if (constraints.maxWidth < 980) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  heading,
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 20,
                    runSpacing: 14,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      info('Fecha', dateText),
                      info('Hora', timeText),
                      info('Forma de pago', paymentName),
                      info('Total de la compra', total),
                      ?status,
                      printButton,
                      detailsButton,
                    ],
                  ),
                ],
              );
            }
            return Row(
              children: [
                SizedBox(width: 120, child: heading),
                const SizedBox(width: 10),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(flex: 18, child: info('Fecha', dateText)),
                      Expanded(flex: 15, child: info('Hora', timeText)),
                      Expanded(flex: 27, child: info('Total de la compra', total)),
                      Expanded(flex: 26, child: info('Forma de pago', paymentName)),
                    ],
                  ),
                ),
                if (status != null) ...[
                  const SizedBox(width: 8),
                  status,
                ],
                const SizedBox(width: 12),
                printButton,
                const SizedBox(width: 12),
                detailsButton,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _periodSelector() {
    return Column(
      children: [
        const Text(
          'Periodo',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 7),
        Container(
          height: 48,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _borderGrey),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: ['Hoy', 'Esta semana', 'Este mes', 'Este año'].map((value) {
              final selected = _period == value;
              return Expanded(
                child: InkWell(
                  onTap: () => _changePeriod(value),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected
                          ? _accent.withValues(alpha: 0.16)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selected
                            ? _accent
                            : Colors.transparent,
                        width: 1.2,
                      ),
                    ),
                    child: Text(
                      value,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _dateField(
    String label,
    DateTime? value,
    bool from,
  ) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 7),
        InkWell(
          onTap: () => _chooseDate(from),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: _accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _accent,
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 17,
                  color: _accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _dateLabel(value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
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

  Widget _paymentButton() {
    return Column(children: [
      const Text('Formas de pago', style: TextStyle(
        fontSize: 14, fontWeight: FontWeight.w600)),
      const SizedBox(height: 7),
      InkWell(
        onTap: _openPaymentMethods,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          key: _paymentMenuKey,
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: _accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _accent, width: 1.5),
          ),
          child: const Row(children: [
            Expanded(child: Text('Seleccionar',
              textAlign: TextAlign.center,
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
            Icon(Icons.keyboard_arrow_down_rounded, color: _accent, size: 19),
          ]),
        ),
      ),
    ]);
  }

 
Widget _branchSelector(
  String value,
  List<MapEntry<String, String>> options,
) {
  final label = value.isEmpty
      ? 'Sucursales'
      : (options.any((entry) => entry.key == value)
          ? options.firstWhere((entry) => entry.key == value).value
          : (_branchNames[value] ?? 'Sucursal'));
  return Column(
    children: [
      const Text(
        'Sucursal',
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 7),
      InkWell(
        onTap: () => _openBranchMenu(value, options),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          key: _branchMenuKey,
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: _accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _accent,
              width: 1.5,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: _accent,
                size: 19,
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

  Widget _compareButton() {
    return SizedBox(
      height: 48,
      child: OutlinedButton.icon(
        onPressed: _openSalesComparison,
        label: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'Comparar ventas',
            maxLines: 1,
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        style: OutlinedButton.styleFrom(
          backgroundColor: _accent.withValues(alpha: 0.12),
          foregroundColor: _dark,
          side: const BorderSide(
            color: _accent,
            width: 1.5,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  Widget _pageButton(
    String label, {
    bool selected = false,
    VoidCallback? onTap,
  }) {
    final previous = label == '‹';
    final arrow = previous || label == '›';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: selected ? 54 : 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? _accent.withValues(alpha: 0.12)
              : Colors.transparent,
          border: Border.all(
            color: selected
                ? _accent
                : arrow
                    ? _borderGrey
                    : Colors.transparent,
            width: 1.5,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: arrow
            ? Icon(
                previous
                    ? Icons.chevron_left_rounded
                    : Icons.chevron_right_rounded,
                color: onTap == null ? Colors.black26 : _dark,
              )
            : selected
                ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold))),
                    const Icon(Icons.keyboard_arrow_down_rounded, color: _accent, size: 16),
                  ])
                : Text(
                label,
                style: TextStyle(
                  fontWeight: selected
                      ? FontWeight.bold
                      : FontWeight.w500,
                ),
              ),
      ),
    );
  }

  Future<void> _selectPage(BuildContext anchor, int pages, int page) async {
    if (pages == 0) return;
    final button = anchor.findRenderObject();
    final overlay = Navigator.of(anchor, rootNavigator: true).overlay?.context.findRenderObject();
    if (button is! RenderBox || overlay is! RenderBox) return;
    final position = button.localToGlobal(Offset.zero, ancestor: overlay);
    final width = (overlay.size.width - 24).clamp(0.0, 210.0).toDouble();
    final left = position.dx.clamp(12.0, overlay.size.width - width - 12).toDouble();
    final height = (70.0 + pages * 42.0).clamp(112.0, 300.0).toDouble();
    final top = (position.dy - height - 6).clamp(12.0, overlay.size.height - height - 12).toDouble();
    final selected = await showGeneralDialog<int>(
      context: anchor,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Cerrar selector de página',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 100),
      pageBuilder: (dialogContext, _, _) {
        String search = '';
        return Stack(children: [
          Positioned(left: left, top: top, width: width, height: height,
            child: Material(
              color: Colors.white,
              elevation: 7,
              shadowColor: Colors.black26,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  border: Border.all(color: _accent, width: 1.2),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: StatefulBuilder(builder: (context, update) {
                  final matches = search.isEmpty ? null : List<int>.generate(pages, (i) => i + 1)
                      .where((n) => '$n'.contains(search)).toList();
                  return Column(children: [
                    SizedBox(height: 40, child: TextField(
                      keyboardType: TextInputType.number,
                      cursorColor: _accent,
                      onChanged: (value) => update(() => search = value.trim()),
                      decoration: InputDecoration(
                        hintText: 'Buscar página...',
                        hintStyle: const TextStyle(fontSize: 13),
                        prefixIcon: const Icon(Icons.search, color: _accent, size: 19),
                        contentPadding: EdgeInsets.zero,
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), 
                        borderSide: const BorderSide(color: _borderGrey)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), 
                        borderSide: const BorderSide(color: _accent)),
                      ),
                    )),
                    const SizedBox(height: 4),
                    Expanded(child: matches != null && matches.isEmpty
                      ? const Center(child: Text('Sin resultados'))
                      : ListView.builder(
                        padding: EdgeInsets.zero,
                        itemCount: matches?.length ?? pages,
                        itemBuilder: (context, index) {
                          final number = matches?[index] ?? index + 1;
                          final active = number == page + 1;
                          return InkWell(
                            onTap: () => Navigator.of(dialogContext, rootNavigator: true).pop(number - 1),
                            child: SizedBox(height: 42, child: Row(children: [
                              Icon(active ? Icons.check_circle : Icons.radio_button_unchecked,
                                color: active ? _accent : _borderGrey, size: 25),
                              const SizedBox(width: 10),
                              Text('$number', style: const TextStyle(fontSize: 14)),
                            ])),
                          );
                        },
                      )),
                  ]);
                }),
              ),
            ),
          ),
        ]);
      },
    );
    if (mounted && selected != null) setState(() => _page = selected);
  }

  Widget _pagination(int total, int pages, int page, int count) {
    const maxVisible = 5;
    final first = (page - 2).clamp(0, pages > maxVisible ? pages - maxVisible : 0).toInt();
    final last = (first + maxVisible).clamp(0, pages).toInt();
    void go(int target) => setState(() => _page = target);
    final summary = Text(
      total == 0 ? 'Mostrando 0 ventas' : 
      'Mostrando ${page * _pageSize + 1} - ${page * _pageSize + count} de $total ventas',
      style: const TextStyle(color: _muted, fontSize: 14),
    );
    final controls = Row(mainAxisSize: MainAxisSize.min, children: [
      _pageButton('‹', onTap: page > 0 ? () => go(page - 1) : null),
      for (var i = first; i < last; i++)
        Padding(padding: const EdgeInsets.only(left: 4), child: Builder(builder: (anchor) =>
          _pageButton('${i + 1}', selected: i == page,
            onTap: i == page ? () => _selectPage(anchor, pages, page) : () => go(i)))),
      const SizedBox(width: 4),
      _pageButton('›', onTap: page + 1 < pages ? () => go(page + 1) : null),
    ]);
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 550) {
        return Column(mainAxisSize: MainAxisSize.min, children: [
          summary, const SizedBox(height: 8), controls,
        ]);
      }
      return Row(children: [summary, const Spacer(), controls]);
    });
  }

  Widget _employeeHistory() {
    final userId = Session.user?.idUser ?? '';
    if (userId.isEmpty) return const Center(child: Text('Usuario no identificado.'));
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('cash_closures')
          .where('id_users', isEqualTo: userId)
          .where('status_closing', isEqualTo: false).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Text('Error al consultar caja: ${snapshot.error}'));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator(color: _accent));
        final closures = snapshot.data!.docs.where((doc) =>
            _canSeeBranch(saleBranchId(doc.data()))).toList();
        closures.sort((a, b) => (saleDate(b.data()['opening_date']) ?? DateTime(1970))
            .compareTo(saleDate(a.data()['opening_date']) ?? DateTime(1970)));
        if (closures.isEmpty) return const Center(child: Text('No tienes una caja abierta.'));
        return _historyView(closureId: closures.first.id, closureBranch: saleBranchId(closures.first.data()));
      },
    );
  }

  Widget _historyView({String? closureId, String? closureBranch}) {
    final allowed = _authorizedBranches;
    if (allowed != null && allowed.isEmpty) {
      return const Center(
        child: Text(
          'No tienes sucursales asignadas para consultar ventas.',
        ),
      );
    }
    Query<Map<String, dynamic>> query = FirebaseFirestore.instance.collection('sales');
    if (_employee) {
      query = query.where('id_cash_closures', isEqualTo: closureId)
          .where('id_users', isEqualTo: Session.user!.idUser)
          .where('id_branch', isEqualTo: closureBranch);
    }
    if (_from != null) {
      query = query.where('sale_data', isGreaterThanOrEqualTo: Timestamp.fromDate(_from!));
    }
    if (_to != null) {
      final end = DateTime(_to!.year, _to!.month, _to!.day + 1);
      query = query.where('sale_data', isLessThan: Timestamp.fromDate(end));
    }
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: query.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text(
              'Error al cargar ventas: ${snapshot.error}',
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: _accent),
          );
        }
        final authorizedDocs = snapshot.data!.docs.where((doc) => _canSeeSale(doc.data())).toList();
        final branchIds = authorizedDocs
            .map((doc) => saleBranchId(doc.data()))
            .toSet();
        if (allowed != null) branchIds.addAll(allowed);
        final branchOptions = _branchNames.entries.where((entry) {
          return _canSeeBranch(entry.key) &&
              (allowed == null || branchIds.contains(entry.key));
        }).toList()
          ..sort(
            (a, b) => a.value
                .toLowerCase()
                .compareTo(b.value.toLowerCase()),
          );
        final effectiveBranch =
            _selectedBranch.isEmpty ||
                    !_canSeeBranch(_selectedBranch)
                ? ''
                : _selectedBranch;
        final docs = authorizedDocs.where((doc) {
          final data = doc.data();
          final branchId = saleBranchId(data);
          final date = saleDate(data['sale_data']);
          if (effectiveBranch.isNotEmpty &&
              branchId != effectiveBranch) {
            return false;
          }
          if (date == null) return false;
          if (_from != null && date.isBefore(_from!)) {
            return false;
          }
          if (_to != null &&
              !date.isBefore(
                DateTime(_to!.year, _to!.month, _to!.day + 1),
              )) {
            return false;
          }
          final query = _search.trim().toLowerCase();
          if (query.isEmpty) return true;
          final products = data['products'];
          final names = products is List
              ? products.map((product) {
                  return product is Map
                      ? '${product['name_product'] ?? ''}'
                      : '';
                }).join(' ')
              : '';
          return doc.id.toLowerCase().contains(query) ||
              (_branchNames[branchId] ?? '')
                  .toLowerCase()
                  .contains(query) ||
              names.toLowerCase().contains(query);
        }).toList();
        docs.sort((a, b) {
          final dateA =
              saleDate(a.data()['sale_data']) ?? DateTime(1970);
          final dateB =
              saleDate(b.data()['sale_data']) ?? DateTime(1970);
          return dateB.compareTo(dateA);
        });
        final active = docs
            .where((doc) => doc.data()['sale_status'] != false)
            .toList();
        final totalDocs = _employee
            ? authorizedDocs.where((doc) => doc.data()['sale_status'] == true)
            : active;
        final periodTotal = totalDocs.fold<int>(0,
            (total, doc) => total + saleTotalCents(doc.data()),
          ) / 100;
        final periodLabel = _employee ? 'de tu caja abierta' : _period == 'Hoy' ? 'de hoy'
            : _period == 'Esta semana' ? 'de esta semana'
            : _period == 'Este mes' ? 'de este mes'
            : _period == 'Este año' ? 'de este año'
            : 'del periodo seleccionado';
        final filteredDocs = docs.where((doc) {
          final canceledSale = doc.data()['sale_status'] == false;
          if (_cardFilter == 'realizadas') return !canceledSale;
          if (_cardFilter == 'total') return !canceledSale;
          return true;
        }).toList();
        void selectCard(String filter) {
          setState(() {
            _cardFilter = _cardFilter == filter ? 'ninguna' : filter;
            _page = 0;
          });
        }
        final pages = (filteredDocs.length / _pageSize).ceil();
        final page = pages == 0
            ? 0
            : _page.clamp(0, pages - 1).toInt();
        final visible = filteredDocs
            .skip(page * _pageSize)
            .take(_pageSize)
            .toList();
        final branchValue = branchOptions.any(
          (entry) => entry.key == effectiveBranch,
        )
            ? effectiveBranch
            : '';
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(
                      top: 20,
                      bottom: 12,
                    ),
                    children: [
                      const Text(
                        'Historial de ventas',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        _admin
                            ? 'Consulta las ventas de todas las sucursales.'
                            : _supervisor
                                ? 'Consulta las ventas de tus sucursales asignadas.'
                                : 'Consulta las ventas de tu caja abierta.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14,
                          color: _muted,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Search(
                        controller: _searchCtrl,
                        hintText: 'Buscar por folio, sucursal o producto...',
                        primaryColor: _accent,
                        backgroundColor: const Color(0xFFF8F8F8),
                        borderColor: _borderGrey,
                        height: 48,
                        borderRadius: 28,
                        fontSize: 15,
                        hintFontSize: 14,
                        onChanged: (value) {
                          setState(() {
                            _search = value;
                            _page = 0;
                          });
                        },
                      ),
                      const SizedBox(height: 14),
                      if (!_employee) LayoutBuilder(
                        builder: (context, box) {
                          final period = _periodSelector();
                          final from = _dateField('Desde', _from, true);
                          final to = _dateField('Hasta', _to, false);
                          final payments = _paymentButton();
                          final branch = _branchSelector(branchValue, branchOptions);
                          if (box.maxWidth < 1070) {
                            return Column(children: [
                              period,
                              const SizedBox(height: 12),
                              Row(children: [Expanded(child: from),
                               const SizedBox(width: 10), Expanded(child: to)]),
                              const SizedBox(height: 12),
                              Row(children: [Expanded(child: payments), 
                              const SizedBox(width: 10), Expanded(child: branch)]),
                              if (_admin) ...[
                                const SizedBox(height: 12),
                                SizedBox(width: double.infinity, child: _compareButton()),
                              ],
                            ]);
                          }
                          return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Expanded(flex: 20, child: period),
                            const SizedBox(width: 12),
                            Expanded(flex: 11, child: from),
                            const SizedBox(width: 10),
                            Expanded(flex: 11, child: to),
                            const SizedBox(width: 10),
                            Expanded(flex: 10, child: payments),
                            const SizedBox(width: 10),
                            Expanded(flex: 15, child: branch),
                            if (_admin) ...[const SizedBox(width: 10), SizedBox(width: 150, child: _compareButton())],
                          ]);
                        },
                      ),
                      const SizedBox(height: 20),
                      LayoutBuilder(
                        builder: (context, box) {
                          final width = box.maxWidth;
                          final cardWidth = width >= 720
                              ? (width - 24) / 3
                              : width;
                          return Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              SizedBox(
                                width: cardWidth,
                                child: _metric(
                                  'Ventas registradas',
                                  '${docs.length}',
                                  const Color(0xFF1565C0),
                                  _employee ? 'en tu caja abierta' : 'en el periodo',
                                  onTap: () => selectCard('todas'),
                                  selected: _cardFilter == 'todas',
                                ),
                              ),
                              SizedBox(
                                width: cardWidth,
                                child: _metric(
                                  'Ventas realizadas',
                                  '${active.length}',
                                  _green,
                                  'vigentes',
                                  onTap: () => selectCard('realizadas'),
                                  selected: _cardFilter == 'realizadas',
                                ),
                              ),
                              SizedBox(
                                width: cardWidth,
                                child: _metric(
                                  'Total vendido',
                                  saleMoney(periodTotal),
                                  const Color(0xFF158AA4),
                                  periodLabel,
                                  onTap: () => selectCard('total'),
                                  selected: _cardFilter == 'total',
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 20),
                      if (filteredDocs.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(28),
                          child: Center(
                            child: Text(
                              'No hay ventas para los filtros seleccionados.',
                            ),
                          ),
                        )
                      else
                        ...visible.map(_saleCard),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(
                    top: 8,
                    bottom: 14,
                  ),
                  child: _pagination(
                    filteredDocs.length,
                    pages,
                    page,
                    visible.length,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: const AppHeader(currentRoute: '/ventas'),
      drawer: const AppDrawer(currentRoute: '/ventas'),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width < 550 ? 12 : 20),
          child: Column(children: [
            if (_employee) _backButton(),
            Expanded(child: _employee ? _employeeHistory() : _historyView()),
          ]),
        ),
      ),
    );
  }
}
class _PressableSaleCard extends StatefulWidget {
  final VoidCallback onTap;
  final Widget child;
  const _PressableSaleCard({
    required this.onTap,
    required this.child,
  });
  @override
  State<_PressableSaleCard> createState() =>
      _PressableSaleCardState();
}
class _PressableSaleCardState extends State<_PressableSaleCard> {
  bool _pressed = false;
  void _set(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }
  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _pressed ? _accent : _borderGrey,
              width: _pressed ? 1.5 : 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0F000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
class _BranchPaymentMethodsMenu extends StatefulWidget {
  final String branchId;
  final String branchName;
  const _BranchPaymentMethodsMenu({required this.branchId, required this.branchName});
  @override
  State<_BranchPaymentMethodsMenu> createState() => _BranchPaymentMethodsMenuState();
}
class _BranchPaymentMethodsMenuState extends State<_BranchPaymentMethodsMenu> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  String? _busy;
  bool _creating = false;
  static const Color _greenSwitch = Color(0xFF188038);
  CollectionReference<Map<String, dynamic>> get _methods =>
      FirebaseFirestore.instance.collection('payment_methods');

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }
  void _message(String text) {
    if (!mounted) return;
    _showSaleAlert(context, text, error: text.toLowerCase()
    .contains('error') || text.toLowerCase().contains('existe') || text.toLowerCase().contains('escribe')); 
  }

  Future<void> _toggle(String id, bool enable) async {
    if (widget.branchId.isEmpty || _busy != null) return;
    setState(() => _busy = id);
    try {
      await FirebaseFirestore.instance.collection('branches').doc(widget.branchId).set({
        'disabled_payment_methods': enable
            ? FieldValue.arrayRemove([id])
            : FieldValue.arrayUnion([id]),
        'enabled_payment_methods': enable
            ? FieldValue.arrayUnion([id])
            : FieldValue.arrayRemove([id]),
      }, SetOptions(merge: true));
    } catch (e) {
      _message('No se pudo actualizar la forma de pago: $e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

    Future<void> _create() async {
      if (_creating) return;
      final input = _search.text.trim();
      if (input.isEmpty) return;
      final name = input[0].toUpperCase() + input.substring(1);
      if (name.length > 60) {
        _message('El nombre no puede superar los 60 caracteres.');
        return;
      }
      setState(() => _creating = true);
      try {
        final existing = await _methods.get();
        final duplicate = existing.docs.any((doc) =>
            (doc.data()['payment_methods_name'] ?? '')
                .toString()
                .trim()
                .toLowerCase() == name.toLowerCase());
        if (duplicate) {
          _message('Esta forma de pago ya existe.');
          return;
        }
        await _methods.add({
          'payment_methods_name': name,
          'payment_methods_status': true,
        });
        if (!mounted) return;
        _search.clear();
        setState(() => _query = '');
        _message('Forma de pago "$name" creada.');
      } catch (e) {
        _message('No se pudo crear la forma de pago: $e');
      } finally {
        if (mounted) setState(() => _creating = false);
      }
    }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _search,
          maxLength: 60,
          buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
          onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
          decoration: InputDecoration(
            hintText: 'Buscar o crear forma de pago...',
            hintStyle: const TextStyle(fontSize: 13),
            prefixIcon: const Icon(Icons.search_rounded, color: _accent),
            filled: true,
            fillColor: const Color(0xFFF7F8F9),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFE0E0E0), width: 1.5)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _accent, width: 1.5)),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _methods.snapshots(),
          builder: (context, methodSnap) {
            if (methodSnap.hasError) return Center(child: Text('Error: ${methodSnap.error}'));
            if (!methodSnap.hasData) return const Center(child: CircularProgressIndicator(color: _accent));
            Widget buildMethods(Set<String> disabled, Set<String> enabled, bool hasBranch) {
                final all = methodSnap.data!.docs.toList()
                  ..sort((a, b) =>
                    (a.data()['payment_methods_name'] ?? '').toString().toLowerCase().compareTo(
                    (b.data()['payment_methods_name'] ?? '').toString().toLowerCase()));
                final exact = all.any((doc) =>
                    (doc.data()['payment_methods_name'] ?? '').toString().trim().toLowerCase() == _query);
                final matches = all.where((doc) =>
                    (doc.data()['payment_methods_name'] ?? '').toString().toLowerCase().contains(_query)).toList();
                return Column(children: [
                  if (_query.isNotEmpty && !exact)
                    Padding(padding: const EdgeInsets.only(bottom: 7),
                      child: SizedBox(width: double.infinity, height: 39,
                        child: OutlinedButton.icon(
                          onPressed: _creating ? null : _create,
                          icon: _creating ? const SizedBox(width: 16, height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: _accent))
                              : const Icon(Icons.add_rounded, size: 19),
                          label: Text('Crear "${_search.text.trim()}"',
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _dark,
                            backgroundColor: _accent.withValues(alpha: 0.12),
                            side: const BorderSide(color: _accent, width: 1.5),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                          ),
                        ),
                      ),
                    ),
                  Expanded(child: matches.isEmpty
                    ? Center(child: Text(_query.isEmpty
                        ? 'No hay formas de pago registradas.'
                        : 'No hay formas de pago que coincidan.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13, color: _muted)))
                    : ListView.builder(
                        padding: EdgeInsets.zero,
                        itemCount: matches.length,
                        itemBuilder: (context, index) {
                          final doc = matches[index];
                          final name = (doc.data()['payment_methods_name'] ?? '').toString();
                          final globallyActive = doc.data()['payment_methods_status'] != false;
                          final active = enabled.contains(doc.id) ||
                              (globallyActive && !disabled.contains(doc.id));
                          return SizedBox(height: 46, child: Row(children: [
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(name, maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 14,
                                  color: active ? _dark : _muted)),
                            ),
                            if (hasBranch) ...[
                            const SizedBox(width: 5),
                            Icon(
                              active ? Icons.check_circle_outline : Icons.cancel_outlined,
                              size: 16,
                              color: active ? _greenSwitch.withValues(alpha: 0.55)
                                  : const Color(0xFFFF8A78),
                            ),
                            const SizedBox(width: 4),
                            SizedBox(
                              width: 76,
                              child: Text(active ? 'Activado' : 'Desactivado',
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(fontSize: 11,
                                  color: active ? _dark : const Color(0xFFF4512A))),
                            ),
                            SizedBox(
                              width: 53,
                              child: Transform.scale(scale: 0.78, child: Switch(
                                value: active,
                                activeTrackColor: _greenSwitch,
                                inactiveTrackColor: const Color(0xFFF4512A),
                                activeThumbColor: Colors.white,
                                inactiveThumbColor: Colors.white,
                                trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
                                onChanged: _busy != null || _creating
                                    ? null : (value) => _toggle(doc.id, value),
                              )),
                            ),
                            ],
                          ]));
                        },
                      )),
                ]);
            }
            if (widget.branchId.isEmpty) {
              return buildMethods(<String>{}, <String>{}, false);
            }
            return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance.collection('branches')
                  .doc(widget.branchId).snapshots(),
              builder: (context, branchSnap) {
                if (branchSnap.hasError) return Center(child: Text('Error: ${branchSnap.error}'));
                if (!branchSnap.hasData) return const Center(child: CircularProgressIndicator(color: _accent));
                final disabled = Set<String>.from(
                    (branchSnap.data?.data()?['disabled_payment_methods'] as List?) ?? const []);
                final enabled = Set<String>.from(
                    (branchSnap.data?.data()?['enabled_payment_methods'] as List?) ?? const []);
                return buildMethods(disabled, enabled, true);
              },
            );
          },
        )),
      ]),
    );
  }
}
class _BranchSearchMenu extends StatefulWidget {
  final List<MapEntry<String, String>> entries;
  final String selected;
  final ValueChanged<String> onSelect;
  const _BranchSearchMenu({
    required this.entries,
    required this.selected,
    required this.onSelect,
  });

  @override
  State<_BranchSearchMenu> createState() => _BranchSearchMenuState();
}
class _BranchSearchMenuState extends State<_BranchSearchMenu> {
  String _query = '';
  Widget _circuloSeleccion(bool selected) {
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? _accent : Colors.white,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries.where((entry) {
      return entry.value.toLowerCase().contains(_query);
    }).toList();
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 46,
            child: TextField(
              cursorColor: _accent,
              onChanged: (value) {
                setState(() {
                  _query = value.trim().toLowerCase();
                });
              },
              decoration: InputDecoration(
                hintText: 'Buscar...',
                hintStyle: const TextStyle(
                  fontSize: 13,
                  color: _muted,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: _accent,
                  size: 21,
                ),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 10,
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
                    color: _accent,
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: entries.isEmpty
                ? const Center(
                    child: Text(
                      'No se encontraron sucursales.',
                      style: TextStyle(
                        color: _muted,
                        fontSize: 13,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final selected =
                          entry.key == widget.selected;
                      return InkWell(
                        onTap: () => widget.onSelect(entry.key),
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          height: 48,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                            ),
                            child: Row(
                              children: [
                                _circuloSeleccion(selected),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    entry.value,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      color: _dark,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _SalesCalendarDialog extends StatefulWidget {
  final DateTime initialDate;
  const _SalesCalendarDialog({required this.initialDate});

  @override
  State<_SalesCalendarDialog> createState() => _SalesCalendarDialogState();
}

class _SalesCalendarDialogState extends State<_SalesCalendarDialog> {
  static const _months = [
    'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
    'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
  ];
  late DateTime _selected;
  late DateTime _visible;

  @override
  void initState() {
    super.initState();
    _selected = DateTime(widget.initialDate.year, widget.initialDate.month,
        widget.initialDate.day);
    _visible = DateTime(_selected.year, _selected.month);
  }

  void _moveMonth(int offset) => setState(() {
    _visible = DateTime(_visible.year, _visible.month + offset);
  });

  Future<void> _chooseMonthYear() async {
    int month = _visible.month;
    int year = _visible.year;
    final result = await showDialog<DateTime>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Seleccionar mes y año'),
          content: Row(mainAxisSize: MainAxisSize.min, children: [
            Expanded(child: DropdownButton<int>(
              isExpanded: true, value: month,
              items: List.generate(12, (i) => DropdownMenuItem(
                value: i + 1, child: Text(_months[i]),
              )),
              onChanged: (v) { if (v != null) update(() => month = v); },
            )),
            const SizedBox(width: 12),
            DropdownButton<int>(
              value: year,
              items: List.generate(81, (i) => 2020 + i).map((y) =>
                DropdownMenuItem(value: y, child: Text('$y'))).toList(),
              onChanged: (v) { if (v != null) update(() => year = v); },
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar')),
            TextButton(onPressed: () => Navigator.pop(context, DateTime(year, month)),
              child: const Text('Aceptar')),
          ],
        ),
      ),
    );
    if (result != null && mounted) setState(() => _visible = result);
  }

  @override
  Widget build(BuildContext context) {
    final first = DateTime(_visible.year, _visible.month, 1);
    final days = DateTime(_visible.year, _visible.month + 1, 0).day;
    // Domingo = primera columna, como en la referencia.
    final leading = first.weekday % 7;
    final rows = ((leading + days) / 7).ceil();
    final now = DateTime.now();
    final screen = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(23)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 400, maxHeight: screen.height - 32),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(child: InkWell(
                onTap: _chooseMonthYear,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(child: Text('${_months[_visible.month - 1]} de ${_visible.year}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 16))),
                    const SizedBox(width: 7),
                    const Icon(Icons.arrow_drop_down, color: _muted, size: 22),
                  ]),
                ),
              )),
              IconButton(onPressed: () => _moveMonth(-1),
                icon: const Icon(Icons.chevron_left, color: _muted)),
              IconButton(onPressed: () => _moveMonth(1),
                icon: const Icon(Icons.chevron_right, color: _muted)),
            ]),
            const SizedBox(height: 12),
            Row(children: ['D', 'L', 'M', 'M', 'J', 'V', 'S'].map((day) =>
              Expanded(child: Center(child: Text(day,
                style: const TextStyle(fontSize: 15, color: _dark))))).toList()),
            const SizedBox(height: 8),
            ...List.generate(rows, (row) => Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(children: List.generate(7, (column) {
                final day = row * 7 + column - leading + 1;
                if (day < 1 || day > days) return const Expanded(child: SizedBox(height: 43));
                final date = DateTime(_visible.year, _visible.month, day);
                final selected = date.year == _selected.year &&
                    date.month == _selected.month && date.day == _selected.day;
                final today = date.year == now.year &&
                    date.month == now.month && date.day == now.day;
                return Expanded(child: Center(child: InkWell(
                  onTap: () => setState(() => _selected = date),
                  borderRadius: BorderRadius.circular(28),
                  child: Container(
                    height: 43, width: 43,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? _accent : Colors.transparent,
                      shape: BoxShape.circle,
                      border: today && !selected ? Border.all(color: _accent) : null,
                    ),
                    child: Text('$day', style: TextStyle(
                      fontSize: 16,
                      color: selected ? Colors.white : today ? _accent : _dark,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                    )),
                  ),
                )));
              })),
            )),
            const SizedBox(height: 24),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _red,
                  side: const BorderSide(color: _red, width: 1.4),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                ),
                child: const Text('Cancelar', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: () => Navigator.pop(context, _selected),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _dark,
                  backgroundColor: _accent.withValues(alpha: 0.13),
                  side: const BorderSide(color: _accent, width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                ),
                child: const Text('Aceptar', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
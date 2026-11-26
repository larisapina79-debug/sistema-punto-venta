import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'live_code_camera.dart';
import '../../services/auth_service.dart';
import '../../services/sale_service.dart';
import '../../widgets/app_header.dart';
import 'sale_history_screen.dart';
import '../products/product_screen.dart';
import 'ticket_sale_screen.dart';
import '../../widgets/cancel.dart';

const Color _accent = Color(0xFF63B7C4);
const Color _pale = Color(0xFFEAF5F7);

final ButtonStyle _saleAcceptStyle = OutlinedButton.styleFrom(
  foregroundColor: Colors.black,
  backgroundColor: _accent.withValues(alpha: 0.12),
  side: const BorderSide(color: _accent, width: 1.5),
  minimumSize: const Size(0, 48),
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  ),
  textStyle: const TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
  ),
);

class _SaleThousandsFormatter extends TextInputFormatter {
  const _SaleThousandsFormatter();
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text.replaceAll(',', '');
    if (!RegExp(r'^\d*(\.\d{0,2})?$').hasMatch(raw)) return oldValue;
    final pieces = raw.split('.');
    final whole = pieces.first.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    final result = pieces.length == 2 ? '$whole.${pieces[1]}' : whole;
    final before = newValue.text
        .substring(
          0,
          newValue.selection.baseOffset.clamp(0, newValue.text.length),
        )
        .replaceAll(',', '')
        .length;
    int seen = 0, offset = 0;
    while (offset < result.length && seen < before) {
      if (result[offset] != ',') seen++;
      offset++;
    }
    return TextEditingValue(
      text: result,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}
class SaveScreen extends StatefulWidget {
  final Set<String>? allowedBranchIds;
  const SaveScreen({super.key, this.allowedBranchIds});

  @override
  State<SaveScreen> createState() => _SaveScreenState();
}
class _SaveScreenState extends State<SaveScreen> {
  final SaleService _saleService = SaleService();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _cartScroll = ScrollController();
  final Map<String, int> _cart = {};
  final Map<String, Map<String, dynamic>> _cartProducts = {};
  final Map<String, Map<String, dynamic>> _chosenTypes = {};
  final Map<String, String> _cartProductIds = {};
  final Map<String, Map<String, dynamic>> _cartTypes = {};
  final List<Map<String, dynamic>> _heldSales = [];
  int _nextHeldSale = 1;

  String _cartKey(String productId, Map<String, dynamic> type) {
    final typeId = _id(type['id_type']);
    final suffix = typeId.isEmpty ? (type['name_type'] ?? 'base') : typeId;
    return '$productId|$suffix';
  }

  String _realProductId(String key) =>
      _cartProductIds[key] ?? key.split('|').first;

  final GlobalKey _categoryKey = GlobalKey();
  final GlobalKey _typeKey = GlobalKey();
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _products = [];
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _inventory = [];
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _branches = [];
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _categories = [];
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _productTypes = [];
  StreamSubscription? _productsSub;
  StreamSubscription? _inventorySub;
  StreamSubscription? _branchesSub;
  StreamSubscription? _categoriesSub;
  StreamSubscription? _productTypesSub;
  String _search = '';
  int _productPage = 0;
  static const int _productsPerPage = 12;
  String? _selectedBranch;
  String? _selectedCategory;
  String? _selectedType;
  bool _loading = true;
  bool _busy = false;
  String? _alertText;
  bool _alertSuccess = false;
  Timer? _alertTimer;
  final StringBuffer _scanBuffer = StringBuffer();
  DateTime _lastKey = DateTime.fromMillisecondsSinceEpoch(0);
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _sales = [];
  StreamSubscription? _salesSub;

  String get _role => (Session.user?.roleUser ?? '').trim().toLowerCase();
  bool get _admin => _role == 'administrador';
  bool get _employee => _role == 'empleado';

  Set<String> get _assignedBranches => (Session.user?.idBranches ?? [])
      .map((item) => item.id)
      .where((id) => id.isNotEmpty)
      .toSet();

  Set<String> get _inactiveBranches => _branches
      .where((doc) => doc.data()['branch_status'] == false)
      .map((doc) => doc.id)
      .toSet();

  Set<String> get _permittedBranches {
    final allowed = widget.allowedBranchIds;
    final inactive = _inactiveBranches;
    if (_admin) {
      final all = _branches.map((doc) => doc.id).toSet().difference(inactive);
      return allowed == null ? all : all.intersection(allowed);
    }
    final assigned = _assignedBranches.difference(inactive);
    return allowed == null ? assigned : assigned.intersection(allowed);
  }

  String _id(dynamic value) {
    if (value is DocumentReference) return value.id;
    return '${value ?? ''}'.trim();
  }
  double _number(dynamic value) => SaleService.number(value);
  String _money(double value) {
    final fixed = value.toStringAsFixed(2).split('.');
    final digits = fixed[0];
    final result = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) result.write(',');
      result.write(digits[i]);
    }
    return '\$${result.toString()}.${fixed[1]}';
  }
  String _productName(Map<String, dynamic> data) =>
      '${data['name_product'] ?? 'Producto'}';
  String _categoryName(String id) {
    for (final doc in _categories) {
      if (doc.id == id) {
        final data = doc.data();
        return '${data['name_category'] ?? data['category_name'] ?? 'Categoría'}';
      }
    }
    return 'Sin categoría';
  }
  bool _categoryActive(String id) {
    for (final doc in _categories) {
      if (doc.id == id) {
        return doc.data()['status_category'] == true;
      }
    }
    return false;
  }
  bool _typeActive(String id) {
    for (final doc in _productTypes) {
      if (doc.id == id) {
        return doc.data()['status_type'] == true;
      }
    }
    return false;
  }

  List<Map<String, dynamic>> _saleTypes(Map<String, dynamic> product) {
    final raw = product['sale_types'];
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) => item['status'] != false)
        .toList();
  }

  Map<String, dynamic> _typeFor(
    String productId,
    Map<String, dynamic> product,
  ) {
    if (_cartTypes.containsKey(productId)) return _cartTypes[productId]!;
    if (_chosenTypes.containsKey(productId)) return _chosenTypes[productId]!;
    final types = _saleTypes(product);
    return types.isEmpty ? {} : types.first;
  }

  double _price(String productId, Map<String, dynamic> product) {
    final type = _typeFor(productId, product);
    return _number(type['price'] ?? product['prince'] ?? product['price'] ?? 0);
  }

  double _units(String productId, Map<String, dynamic> product) {
    final type = _typeFor(productId, product);
    final units = _number(type['units_per_sale'] ?? 1);
    return units > 0 ? units : 1;
  }

  String _typeName(String productId, Map<String, dynamic> product) {
    final type = _typeFor(productId, product);
    return '${type['name_type'] ?? product['base_unit'] ?? 'Unidad'}';
  }

  double _stock(String productId, {String? branchId}) {
    double total = 0;
    for (final doc in _inventory) {
      final data = doc.data();
      final inventoryProduct = _id(data['id_products']);
      final inventoryBranch = _id(data['id_branches']);
      if (inventoryProduct != productId) continue;
      if (data['inventory_status'] != true) continue;
      if (!_permittedBranches.contains(inventoryBranch)) continue;
      if (branchId != null && inventoryBranch != branchId) continue;
      if (branchId == null &&
          _selectedBranch != null &&
          inventoryBranch != _selectedBranch) {
        continue;
      }
      total += _number(data['stock']);
    }
    return total;
  }

  Set<String> get _visibleProductIds {
    final ids = <String>{};
    for (final doc in _inventory) {
      final data = doc.data();
      final branch = _id(data['id_branches']);
      final product = _id(data['id_products']);
      if (data['inventory_status'] != true) continue;
      if (!_permittedBranches.contains(branch)) continue;
      if (_selectedBranch != null && branch != _selectedBranch) continue;
      ids.add(product);
    }
    return ids;
  }

  double _discount(String key, Map<String, dynamic> product, int quantity) =>
      SaleService.promotionDiscount(
        _typeFor(key, product)['promotion'],
        quantity.toDouble(),
        _price(key, product),
      );

  double _lineTotal(String key, Map<String, dynamic> product, int quantity) =>
      SaleService.roundMoney(
        SaleService.roundMoney(_price(key, product) * quantity) -
            _discount(key, product, quantity),
      );

  int get _count => _cart.values.fold(0, (total, quantity) => total + quantity);

  double get _total {
    double total = 0;
    for (final entry in _cart.entries) {
      final product = _cartProducts[entry.key];
      if (product == null) continue;
      total += _lineTotal(entry.key, product, entry.value);
    }
    return SaleService.roundMoney(total);
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    if (_employee && _assignedBranches.length == 1) {
      _selectedBranch = _assignedBranches.first;
    }
    final db = FirebaseFirestore.instance;
    _productsSub = db.collection('products').snapshots().listen(
      (snapshot) {
        if (!mounted) return;
        setState(() {
          _products = snapshot.docs;
          _loading = false;
        });
      },
      onError: (Object error) {
        if (mounted) {
          setState(() => _loading = false);
          _message('Error al cargar productos: $error');
        }
      },
    );
    _salesSub = db.collection('sales').snapshots().listen(
      (snapshot) {
        if (mounted) setState(() => _sales = snapshot.docs);
      },
      onError: (Object error) {
        debugPrint('No se pudo cargar el ranking de ventas: $error');
      },
    );
    _inventorySub = db.collection('inventory').snapshots().listen(
      (snapshot) {
        if (!mounted) return;
        setState(() => _inventory = snapshot.docs);
      },
      onError: (Object error) {
        if (mounted) _message('Error de inventario: $error');
      },
    );
    _branchesSub = db.collection('branches').snapshots().listen((snapshot) {
      if (!mounted) return;
      setState(() {
        _branches = snapshot.docs;
        if (_selectedBranch != null &&
            !_permittedBranches.contains(_selectedBranch)) {
          _selectedBranch = null;
          _clearCart();
        }
      });
    });
    _categoriesSub = db.collection('categories').snapshots().listen((snapshot) {
      if (mounted) setState(() => _categories = snapshot.docs);
    });
    _productTypesSub =
        db.collection('product_types').snapshots().listen((snapshot) {
      if (!mounted) return;
      setState(() => _productTypes = snapshot.docs);
    });
  }

  @override
  void dispose() {
    _productsSub?.cancel();
    _salesSub?.cancel();
    _inventorySub?.cancel();
    _branchesSub?.cancel();
    _categoriesSub?.cancel();
    _productTypesSub?.cancel();
    _alertTimer?.cancel();
    _searchController.dispose();
    _cartScroll.dispose();
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    super.dispose();
  }

  void _message(String text, {bool success = false}) {
    if (!mounted) return;
    _alertTimer?.cancel();
    setState(() {
      _alertText = text;
      _alertSuccess = success;
    });
    _alertTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _alertText = null);
    });
  }

  Widget _messages() {
    if (_alertText == null) return const SizedBox.shrink();
    final color =
        _alertSuccess ? const Color(0xFF188038) : const Color(0xFFD11A1A);
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
        decoration: BoxDecoration(
          color:
              _alertSuccess ? const Color(0xFFE8F5E9) : const Color(0xFFFDECEC),
          borderRadius: BorderRadius.circular(17),
          border: Border.all(
            color: _alertSuccess
                ? const Color(0xFFA5D6A7)
                : const Color(0xFFFFAAA5),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _alertSuccess
                  ? Icons.check_circle_outline_rounded
                  : Icons.error_outline_rounded,
              color: color,
              size: 24,
            ),
            const SizedBox(width: 16),
            Flexible(
              child: Text(
                _alertText!,
                style: TextStyle(
                  color: color,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _clearCart() {
    _cart.clear();
    _cartProducts.clear();
    _chosenTypes.clear();
    _cartProductIds.clear();
    _cartTypes.clear();
  }

  void _addProduct(
    String id,
    Map<String, dynamic> product, {
    Map<String, dynamic>? type,
  }) {
    if (!_visibleProductIds.contains(id)) {
      _message('Producto no disponible en esta sucursal.');
      return;
    }
    final saleType = type ?? _typeFor(id, product);
    final key = _cartKey(id, saleType);
    final units = _number(saleType['units_per_sale'] ?? 1);
    final required = (_cart[key] ?? 0) + 1;
    double used = 0;
    for (final entry in _cart.entries) {
      if (_realProductId(entry.key) == id) {
        used += entry.value * _units(entry.key, _cartProducts[entry.key]!);
      }
    }
    if (used + (units > 0 ? units : 1) > _stock(id) + 0.000001) {
      _message('Existencias insuficientes. Actualiza tu inventario.');
    }
    setState(() {
      _cart[key] = required;
      _cartProducts[key] = product;
      _cartProductIds[key] = id;
      _cartTypes[key] = Map<String, dynamic>.from(saleType);
    });
  }

  void _removeProduct(String id) {
    setState(() {
      final quantity = _cart[id] ?? 0;
      if (quantity > 1) _cart[id] = quantity - 1;
    });
  }

  void _deleteProduct(String id) {
    setState(() {
      _cart.remove(id);
      _cartProducts.remove(id);
      _cartProductIds.remove(id);
      _cartTypes.remove(id);
    });
  }

  Future<String?> _menu(
    GlobalKey? key,
    List<MapEntry<String, String>> choices,
    String? selected, {
    bool matchWidth = false,
    BuildContext? anchor,
    bool branchStyle = false,
    bool productStyle = false,
    bool pageStyle = false,
  }) async {
    final render = (anchor ?? key?.currentContext)?.findRenderObject();
    if (render is! RenderBox) return null;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final offset = render.localToGlobal(Offset.zero, ancestor: overlay);
    final width = pageStyle ? 190.0 : render.size.width;
    String search = '';
    final left = pageStyle
        ? (offset.dx + render.size.width - width)
            .clamp(0.0, overlay.size.width - width)
            .toDouble()
        : offset.dx;
    final listHeight = (choices.length * 42.0).clamp(42.0, 245.0).toDouble();
    final menuHeight = 71.0 + listHeight;
    final top = pageStyle
        ? (offset.dy - menuHeight - 5).clamp(8.0, double.infinity).toDouble()
        : offset.dy + render.size.height + 5;
    return showMenu<String>(
      context: context,
      color: Colors.white,
      elevation: 6,
      position: RelativeRect.fromLTRB(
        left,
        top,
        overlay.size.width - left - width,
        overlay.size.height - top,
      ),
      constraints: BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: 340,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: _accent),
      ),
      items: [
        PopupMenuItem<String>(
          enabled: true,
          padding: EdgeInsets.zero,
          height: 0,
          child: StatefulBuilder(
            builder: (menuContext, refresh) {
              final filtered = choices
                  .where(
                    (item) => item.value
                        .toLowerCase()
                        .contains(search.toLowerCase()),
                  )
                  .toList();
              return SizedBox(
                width: width,
                child: Padding(
                  padding: EdgeInsets.all(productStyle ? 6 : 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!productStyle) ...[
                        SizedBox(
                          height: 42,
                          child: TextField(
                            autofocus: false,
                            onChanged: (value) => refresh(() => search = value),
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              hintText: pageStyle
                                  ? 'Buscar página...'
                                  : branchStyle
                                      ? 'Buscar sucursal...'
                                      : 'Buscar...',
                              hintStyle: const TextStyle(fontSize: 12),
                              prefixIcon: const Icon(
                                Icons.search,
                                color: _accent,
                                size: 20,
                              ),
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 8),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(11),
                                borderSide: const BorderSide(
                                  color: Color(0xFFDDDDDD),
                                  width: 1.4,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(11),
                                borderSide: const BorderSide(
                                  color: _accent,
                                  width: 1.6,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                      ],
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: branchStyle
                              ? 310
                              : productStyle
                                  ? 240
                                  : 245,
                        ),
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              for (final item in filtered)
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () =>
                                      Navigator.pop(menuContext, item.key),
                                  child: SizedBox(
                                    height: branchStyle
                                        ? 48
                                        : productStyle
                                            ? 36
                                            : 42,
                                    child: Row(
                                      children: [
                                        if (!branchStyle) ...[
                                          Container(
                                            width: productStyle ? 20 : 24,
                                            height: productStyle ? 20 : 24,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: item.key == (selected ?? '')
                                                  ? const Color(0xFF56B3C1)
                                                  : Colors.white,
                                              border: Border.all(
                                                color:
                                                    item.key == (selected ?? '')
                                                        ? const Color(0xFF56B3C1)
                                                        : const Color(
                                                            0xFFD9D9D9,
                                                          ),
                                                width: 2,
                                              ),
                                            ),
                                            child: item.key == (selected ?? '')
                                                ? const Icon(
                                                    Icons.check_rounded,
                                                    size: 17,
                                                    color: Colors.white,
                                                  )
                                                : null,
                                          ),
                                          const SizedBox(width: 10),
                                        ],
                                        Expanded(
                                          child: Text(
                                            item.value,
                                            softWrap: true,
                                            style: TextStyle(
                                              fontSize: productStyle ? 12 : 14,
                                              color: Colors.black87,
                                            ),
                                          ),
                                        ),
                                        if (branchStyle &&
                                            item.key == (selected ?? ''))
                                          const Icon(
                                            Icons.check_rounded,
                                            size: 23,
                                            color: Color(0xFF159BB3),
                                            weight: 700,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (filtered.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Text(
                                    'Sin resultados',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _filterButton(GlobalKey key, String title, VoidCallback onPressed) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        key: key,
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: _pale,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _accent, width: 1.5),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Color(0xFF329CAF),
              size: 26,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _filterItems() {
    final categoryIds = <String>{};
    final typeNames = <String, String>{};
    for (final doc in _products) {
      if (!_visibleProductIds.contains(doc.id)) continue;
      final data = doc.data();
      if (data['status_product'] == false) continue;
      final categoryId = _id(data['id_categories']);
      if (categoryId.isNotEmpty && _categoryActive(categoryId)) {
        categoryIds.add(categoryId);
      }
      for (final type in _saleTypes(data)) {
        final typeId = _id(type['id_type']);
        if (typeId.isNotEmpty && _typeActive(typeId)) {
          typeNames[typeId] = '${type['name_type'] ?? typeId}';
        }
      }
    }
    final categoryChoices = <MapEntry<String, String>>[
      const MapEntry('', 'Todas'),
      ...categoryIds.map(
        (id) => MapEntry(id, _categoryName(id)),
      ),
    ];
    final typeChoices = <MapEntry<String, String>>[
      const MapEntry('', 'Todas'),
      ...typeNames.entries,
    ];
    return <Widget>[
      _filterButton(
        _categoryKey,
        _selectedCategory == null || !categoryIds.contains(_selectedCategory)
            ? 'Categoría'
            : _categoryName(_selectedCategory!),
        () async {
          final selected = await _menu(
            _categoryKey,
            categoryChoices,
            categoryIds.contains(_selectedCategory) ? _selectedCategory : null,
          );
          if (selected == null || !mounted) return;
          setState(() {
            _selectedCategory = selected.isEmpty ? null : selected;
            _productPage = 0;
          });
        },
      ),
      _filterButton(
        _typeKey,
        _selectedType == null || !typeNames.containsKey(_selectedType)
            ? 'Formas de venta'
            : typeNames[_selectedType]!,
        () async {
          final selected = await _menu(
            _typeKey,
            typeChoices,
            typeNames.containsKey(_selectedType) ? _selectedType : null,
          );
          if (selected == null || !mounted) return;
          setState(() {
            _selectedType = selected.isEmpty ? null : selected;
            _productPage = 0;
          });
        },
      ),
    ];
  }

  Set<String> get _lowStockProductIds {
    final ids = <String>{};
    for (final doc in _products) {
      if (doc.data()['status_product'] == false) continue;
      final stock = _stock(doc.id);
      if (_visibleProductIds.contains(doc.id) && stock <= 10) ids.add(doc.id);
    }
    return ids;
  }

  Widget _productImage(Map<String, dynamic> product) {
    final url = '${product['image_url'] ?? ''}'.trim();
    Widget placeholder() => const Icon(
          Icons.inventory_2_outlined,
          color: _accent,
          size: 32,
        );
    Widget image;
    if (url.isEmpty) {
      image = placeholder();
    } else if (url.startsWith('data:image')) {
      try {
        image = Image.memory(
          base64Decode(url.split(',').last),
          width: double.infinity,
          height: double.infinity,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) {
            debugPrint('ERROR IMAGEN PRODUCTO: $error');
            return placeholder();
          },
        );
      } catch (error) {
        debugPrint('ERROR BASE64 IMAGEN PRODUCTO: $error');
        image = placeholder();
      }
    } else {
      image = Image.network(
        url,
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return const Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: _accent,
              ),
            ),
          );
        },
        errorBuilder: (context, error, stackTrace) {
          debugPrint('ERROR IMAGEN PRODUCTO: $error');
          debugPrint('URL IMAGEN PRODUCTO: $url');
          return placeholder();
        },
      );
    }
    return Container(
      width: 66,
      height: 66,
      decoration: BoxDecoration(
        color: const Color(0xFFF5F7F8),
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: image,
    );
  }

  Widget _productCard(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final stock = _stock(doc.id).clamp(0.0, double.infinity).toDouble();
    final types = _saleTypes(data);
    final selected = _typeFor(doc.id, data);
    final selectedIndex = types.indexWhere(
      (t) => _id(t['id_type']) == _id(selected['id_type']),
    );
    return Builder(
      builder: (cardContext) => Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: _accent, width: 1.2),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                const ExcludeSemantics(
                  child: Opacity(
                    opacity: 0,
                    child: Text(
                      'A\nA',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
                Text(
                  _productName(data),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _money(_price(doc.id, data)),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Existencias: ${stock.toStringAsFixed(stock == stock.roundToDouble() ? 0 : 2)}',
                        style: TextStyle(
                          color: stock <= 0
                              ? Colors.red.shade700
                              : stock <= 10
                                  ? Colors.orange.shade800
                                  : Colors.blueGrey,
                          fontSize: 12,
                        ),
                      ),
                      Visibility(
                        visible: stock <= 0,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: Text(
                          'Actualiza tu inventario',
                          style: TextStyle(
                            color: Colors.red.shade700,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                _quantityButton(Icons.add, () => _addProduct(doc.id, data)),
              ],
            ),
            if (types.isNotEmpty) ...[
              const SizedBox(height: 4),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () async {
                  final choice = await _menu(
                    null,
                    [
                      for (var i = 0; i < types.length; i++)
                        MapEntry(
                          '$i',
                          '${types[i]['name_type'] ?? 'Unidad'} · ${_money(_number(types[i]['price']))}',
                        ),
                    ],
                    selectedIndex < 0 ? null : '$selectedIndex',
                    matchWidth: true,
                    anchor: cardContext,
                    productStyle: true,
                  );
                  if (choice == null || !mounted) return;
                  setState(
                    () => _chosenTypes[doc.id] = types[int.parse(choice)],
                  );
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_typeName(doc.id, data)} · ${_money(_price(doc.id, data))}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 36,
                      child: Center(
                        child: Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF329CAF),
                              width: 1.5,
                            ),
                          ),
                          child: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: Color(0xFF329CAF),
                            size: 17,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _searchField() {
    return SizedBox(
      height: 48,
      child: TextField(
        controller: _searchController,
        onChanged: (value) => setState(() {
          _search = value;
          _productPage = 0;
        }),
        onSubmitted: (value) {
          final code = value.trim();
          if (code.isEmpty) return;
          _addByBarcode(
            code,
            notifyNotFound: RegExp(r'^\d{4,}$').hasMatch(code),
          );
        },
        style: const TextStyle(fontSize: 15, color: Colors.black),
        cursorColor: _accent,
        decoration: InputDecoration(
          hintText: 'Buscar por nombre, código o categoría...',
          hintStyle: const TextStyle(color: Colors.grey, fontSize: 14),
          filled: true,
          fillColor: const Color(0xFFF5F5F5),
          prefixIcon: const Icon(Icons.search, color: _accent),
          suffixIcon: _search.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Limpiar búsqueda',
                  icon: const Icon(
                    Icons.close_rounded,
                    color: _accent,
                    size: 20,
                  ),
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _search = '';
                      _productPage = 0;
                    });
                  },
                ),
          contentPadding: EdgeInsets.zero,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: const BorderSide(color: Color(0xFFBDBDBD)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: const BorderSide(color: _accent, width: 1.5),
          ),
        ),
      ),
    );
  }

  Map<String, double> _soldQuantities() {
    final totals = <String, double>{};
    for (final sale in _sales) {
      final data = sale.data();
      if (data['status_sale'] == false ||
          data['sale_status'] == false ||
          data['status'] == 'cancelada' ||
          data['status'] == 'cancelled') {
        continue;
      }
      final branch = _id(
        data['id_branches'] ??
            data['id_branch'] ??
            data['branch_id'] ??
            data['branchId'],
      );
      if (branch.isEmpty || !_permittedBranches.contains(branch)) continue;
      if (_selectedBranch != null && branch != _selectedBranch) continue;
      final raw = data['items'] ??
          data['products'] ??
          data['sale_items'] ??
          data['details'];
      if (raw is! List) continue;
      for (final entry in raw) {
        if (entry is! Map) continue;
        final item = Map<String, dynamic>.from(entry);
        final productId = _id(
          item['id_products'] ??
              item['id_product'] ??
              item['product_id'] ??
              item['productId'],
        );
        if (productId.isEmpty) continue;
        final quantity = _number(
          item['quantity_product'] ?? item['quantity'] ?? item['qty'] ?? 0,
        );
        final units = _number(item['units_per_sale'] ?? 1);
        if (quantity <= 0) continue;
        totals[productId] =
            (totals[productId] ?? 0) + quantity * (units > 0 ? units : 1);
      }
    }
    return totals;
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _filteredProducts() {
    final visibleIds = _visibleProductIds;
    final filtered = _products.where((doc) {
      final data = doc.data();
      if (data['status_product'] == false) return false;
      if (!visibleIds.contains(doc.id)) return false;
      if (_selectedCategory != null &&
          _categoryActive(_selectedCategory!) &&
          _id(data['id_categories']) != _selectedCategory) {
        return false;
      }
      if (_selectedType != null &&
          _typeActive(_selectedType!) &&
          !_saleTypes(data).any(
            (type) => _id(type['id_type']) == _selectedType,
          )) {
        return false;
      }

      final search = _search.trim().toLowerCase();
      if (search.isEmpty) return true;
      return _productName(data).toLowerCase().contains(search) ||
          '${data['barcode'] ?? ''}'.toLowerCase().contains(search) ||
          doc.id.toLowerCase().contains(search) ||
          _categoryName(_id(data['id_categories']))
              .toLowerCase()
              .contains(search);
    }).toList();
    final sold = _soldQuantities();
    if (_search.trim().isEmpty) {
      filtered.removeWhere((doc) => (sold[doc.id] ?? 0) <= 0);
    }
    filtered.sort((a, b) {
      final bySales = (sold[b.id] ?? 0).compareTo(sold[a.id] ?? 0);
      if (bySales != 0) return bySales;
      return _productName(a.data())
          .toLowerCase()
          .compareTo(_productName(b.data()).toLowerCase());
    });
    return filtered;
  }

  Widget _pageButton(
    String label,
    int? page, {
    bool selected = false,
    int pages = 1,
    IconData? icon,
  }) {
    return Builder(
      builder: (anchor) => SizedBox(
        height: 35,
        child: OutlinedButton(
          onPressed: page == null
              ? null
              : () async {
                  if (!selected) {
                    setState(() => _productPage = page);
                    return;
                  }
                  final choice = await _menu(
                    null,
                    List.generate(
                      pages,
                      (i) => MapEntry('$i', '${i + 1}'),
                    ),
                    '$page',
                    anchor: anchor,
                    pageStyle: true,
                  );
                  if (choice != null && mounted) {
                    setState(() => _productPage = int.parse(choice));
                  }
                },
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(34, 35),
            backgroundColor: selected ? _pale : Colors.white,
            foregroundColor: Colors.black87,
            side: BorderSide(
              color: selected
                  ? _accent
                  : icon != null
                      ? const Color(0xFFDDDDDD)
                      : Colors.transparent,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          child: icon != null
              ? Icon(icon, size: 19)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (selected)
                      const Icon(
                        Icons.keyboard_arrow_up_rounded,
                        color: _accent,
                        size: 16,
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _catalog() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: _accent),
      );
    }
    final filtered = _filteredProducts();
    final pages = (filtered.length / _productsPerPage).ceil();
    final current = pages == 0 ? 0 : _productPage.clamp(0, pages - 1).toInt();
    final start = current * _productsPerPage;
    final end = (start + _productsPerPage).clamp(0, filtered.length).toInt();
    final displayed = filtered.sublist(start, end);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _search.trim().isEmpty ? 'Más vendidos' : 'Productos',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              '${filtered.length} productos',
              style: const TextStyle(color: Colors.blueGrey),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (displayed.isEmpty)
          Padding(
            padding: const EdgeInsets.all(25),
            child: Center(
              child: Text(
                _search.trim().isEmpty
                    ? 'Busca un producto para comenzar. Aquí aparecerán los más vendidos.'
                    : 'No hay productos disponibles para los filtros seleccionados.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 510
                  ? 3
                  : constraints.maxWidth >= 340
                      ? 2
                      : 1;
              final cardWidth =
                  (constraints.maxWidth - (columns - 1) * 10) / columns;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final product in displayed)
                    SizedBox(
                      width: cardWidth,
                      child: _productCard(product),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _catalogPagination() {
    final filtered = _filteredProducts();
    final pages = (filtered.length / _productsPerPage).ceil();
    if (_loading || pages == 0) return const SizedBox.shrink();
    final current = _productPage.clamp(0, pages - 1).toInt();
    final start = current * _productsPerPage;
    final end = (start + _productsPerPage).clamp(0, filtered.length).toInt();
    final firstPage =
        (current - 2).clamp(0, (pages - 5).clamp(0, pages).toInt()).toInt();
    return SafeArea(
      top: false,
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth >= 1050
                    ? (constraints.maxWidth - 14) / 2
                    : constraints.maxWidth;
                return Align(
                  alignment: Alignment.centerLeft,
                  heightFactor: 1,
                  child: SizedBox(
                    width: width,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 8,
                          children: [
                            _pageButton(
                              '',
                              current > 0 ? current - 1 : null,
                              icon: Icons.chevron_left,
                            ),
                            for (int i = firstPage;
                                i < pages && i < firstPage + 5;
                                i++)
                              _pageButton(
                                '${i + 1}',
                                i,
                                selected: i == current,
                                pages: pages,
                              ),
                            _pageButton(
                              '',
                              current < pages - 1 ? current + 1 : null,
                              icon: Icons.chevron_right,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${start + 1}–$end de ${filtered.length} productos',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.blueGrey,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _quantityButton(IconData icon, VoidCallback? action) => SizedBox(
        width: 36,
        height: 36,
        child: OutlinedButton(
          onPressed: action,
          style: OutlinedButton.styleFrom(
            padding: EdgeInsets.zero,
            side: BorderSide(
              color: action == null
                  ? const Color(0xFFE1E4E5)
                  : const Color(0xFFD3E4E6),
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Icon(
            icon,
            size: 20,
            color: action == null ? Colors.grey.shade400 : _accent,
          ),
        ),
      );

  Widget _quantityControl(
    String id,
    Map<String, dynamic> product,
    int quantity,
  ) {
    return SizedBox(
      width: 112,
      child: Row(
        children: [
          _quantityButton(
            Icons.remove,
            quantity > 1 ? () => _removeProduct(id) : null,
          ),
          Expanded(
            child: _SaleQuantityField(
              key: ValueKey(id),
              quantity: quantity,
              enabled: !_busy,
              onChanged: (value) => _setTypedQuantity(id, value),
            ),
          ),
          _quantityButton(
            Icons.add,
            () => _addProduct(
              _realProductId(id),
              product,
              type: _cartTypes[id],
            ),
          ),
        ],
      ),
    );
  }

  void _setTypedQuantity(String id, int result) {
    if (!mounted || _busy || !_cart.containsKey(id) || _cart[id] == result) {
      return;
    }
    final productId = _realProductId(id);
    if (!_visibleProductIds.contains(productId)) {
      _message('Producto no disponible en esta sucursal.');
      return;
    }
    double required = result * _units(id, _cartProducts[id]!);
    for (final entry in _cart.entries) {
      if (entry.key != id && _realProductId(entry.key) == productId) {
        required += entry.value * _units(entry.key, _cartProducts[entry.key]!);
      }
    }
    setState(() => _cart[id] = result);
    if (required > _stock(productId) + 0.000001) {
      _message('Existencias insuficientes. Actualiza tu inventario.');
    }
  }

  bool _onHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    final focus = FocusManager.instance.primaryFocus;
    if (focus?.debugLabel == 'saleQuantity' ||
        focus?.context?.findAncestorWidgetOfExactType<EditableText>() !=
            null) {
      return false;
    }
    final now = DateTime.now();
    if (now.difference(_lastKey) > const Duration(milliseconds: 120)) {
      _scanBuffer.clear();
    }
    _lastKey = now;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final code = _scanBuffer.toString();
      _scanBuffer.clear();
      if (code.length >= 3) {
        _addByBarcode(code);
        return true;
      }
      return false;
    }
    final char = event.character;
    if (char != null && char.length == 1 && char.trim().isNotEmpty) {
      _scanBuffer.write(char);
    }
    return false;
  }

  QueryDocumentSnapshot<Map<String, dynamic>>? _productByBarcode(String code) {
    final wanted = code.trim().toLowerCase();
    if (wanted.isEmpty) return null;
    for (final doc in _products) {
      final data = doc.data();
      if (data['status_product'] == false) continue;
      if (_id(data['barcode']).toLowerCase() == wanted) return doc;
    }
    return null;
  }

  bool _addByBarcode(
    String barcode, {
    bool notifyNotFound = true,
    bool announce = true,
  }) {
    final code = barcode.trim();
    if (code.isEmpty) return false;
    final doc = _productByBarcode(code);
    if (doc == null) {
      if (notifyNotFound) {
        _message('No se encontró el producto con código $code.');
      }
      return false;
    }
    final before = _count;
    _addProduct(doc.id, doc.data());
    final added = _count > before;
    if (added) {
      _searchController.clear();
      setState(() => _search = '');
      if (announce) {
        _message(
          '${_productName(doc.data())} agregado a la venta.',
          success: true,
        );
      }
    }
    return added;
  }

  Future<void> _scanBarcode() async {
    final status = ValueNotifier<String>(
      'Apunta la cámara a un código o número del producto.',
    );
    var done = false;
    try {
      await showDialog<void>(
        context: context,
        barrierColor: Colors.black54,
        builder: (dialogContext) => Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Escanear código o número',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Los códigos de barras, QR y números reconocidos se agregan automáticamente.',
                    style: TextStyle(fontSize: 14, color: Colors.black54),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    height: 280,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      border: Border.all(color: _accent, width: 1.5),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: LiveCodeCamera(
                      onCandidates: (codes) {
                        if (done) return;
                        for (final code in codes) {
                          final doc = _productByBarcode(code);
                          if (doc == null) continue;
                          final added = _addByBarcode(
                            code,
                            notifyNotFound: false,
                            announce: false,
                          );
                          if (added) {
                            done = true;
                            HapticFeedback.mediumImpact();
                            Navigator.of(dialogContext).pop();
                            _message(
                              '${_productName(doc.data())} agregado a la venta.',
                              success: true,
                            );
                          } else {
                            status.value =
                                'No disponible: ${_productName(doc.data())}';
                          }
                          return;
                        }
                      },
                      onError: (error) => status.value = error,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ValueListenableBuilder<String>(
                    valueListenable: status,
                    builder: (_, message, _) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _pale,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } finally {
      Future.delayed(const Duration(milliseconds: 500), status.dispose);
    }
  }

  Widget _panel({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFDDDDDD)),
        borderRadius: BorderRadius.circular(15),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            color: _pale,
            child: Row(
              children: [
                Icon(icon, color: _accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 17,
                    ),
                  ),
                ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }

  Widget _cartPanel() {
    return _panel(
      title: 'Productos en la venta ($_count)',
      icon: Icons.shopping_cart_outlined,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_cart.isNotEmpty) ...[
              const Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: _accent,
                    size: 17,
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'La venta en curso se perderá al salir de esta pantalla.',
                      style: TextStyle(
                        color: Color(0xFF367D89),
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (_cart.isNotEmpty)
              LayoutBuilder(
                builder: (context, constraints) => constraints.maxWidth < 420
                    ? const SizedBox.shrink()
                    : const Row(
                        children: [
                          Expanded(flex: 4, child: Text('Producto')),
                          Expanded(
                            flex: 2,
                            child: Text('Precio', textAlign: TextAlign.center),
                          ),
                          SizedBox(
                            width: 112,
                            child: Text(
                              'Cantidad',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text('Total', textAlign: TextAlign.center),
                          ),
                          SizedBox(width: 28),
                        ],
                      ),
              ),
            SizedBox(
              height: 230,
              child: _cart.isEmpty
                  ? const Center(
                      child: Text(
                        'Agrega productos para comenzar.',
                        style: TextStyle(color: Colors.blueGrey),
                      ),
                    )
                  : Scrollbar(
                      controller: _cartScroll,
                      thumbVisibility: true,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final cardWidth = constraints.maxWidth;
                          final entries = _cart.entries.toList();
                          return ListView.separated(
                            controller: _cartScroll,
                            itemCount: entries.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, row) {
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: cardWidth,
                                    child: _cartProductCard(
                                      entries[row].key,
                                      entries[row].value,
                                    ),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                      ),
                    ),
            ),
            const SizedBox(height: 12),
            _cartTotalAndPay(),
          ],
        ),
      ),
    );
  }

  Widget _cartProductCard(String id, int quantity) {
    final product = _cartProducts[id]!;
    final price = _price(id, product);
    final discount = _discount(id, product, quantity);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 420) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 42,
                        height: 48,
                        child: _productImage(product),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _productName(product),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${_typeName(id, product)} · ${_money(price)} c/u',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.blueGrey,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    _money(price),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                _quantityControl(id, product, quantity),
                Expanded(
                  flex: 2,
                  child: Column(
                    children: [
                      Text(
                        _money(_lineTotal(id, product, quantity)),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                      if (discount > 0)
                        Text(
                          '-${_money(discount)}',
                          style: const TextStyle(
                            color: Colors.green,
                            fontSize: 10,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28),
                  onPressed: () => _deleteProduct(id),
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.red,
                    size: 20,
                  ),
                ),
              ],
            ),
          );
        }
        return Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _accent, width: 1.2),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _productImage(product),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _productName(product),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_typeName(id, product)} · ${_money(price)} c/u',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.blueGrey,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () => _deleteProduct(id),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(
                        Icons.delete_outline,
                        color: Colors.red,
                        size: 21,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (discount > 0)
                Text(
                  'Descuento: -${_money(discount)}',
                  style: const TextStyle(color: Colors.green, fontSize: 12),
                ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Subtotal: ${_money(_lineTotal(id, product, quantity))}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  _quantityControl(id, product, quantity),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _cartTotalAndPay() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const Text(
            'Total:',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _money(_total),
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          SizedBox(
            width: 125,
            child: _actionButton(
              'Pagar',
              Icons.payments_outlined,
              _count == 0 || _busy ? null : _checkout,
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionButton(String title, IconData icon, VoidCallback? onPressed) {
    return SizedBox(
      height: 52,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: _pale,
          foregroundColor: Colors.black,
          side: const BorderSide(color: _accent, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        icon: Icon(icon, color: _accent),
        label: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _cancelActionButton() {
    return SizedBox(
      height: 52,
      child: OutlinedButton(
        onPressed: _cart.isEmpty || _busy ? null : _cancelSale,
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFFF5722),
          backgroundColor: Colors.white,
          disabledForegroundColor: const Color(0xFFFF5722),
          side: const BorderSide(color: Color(0xFFFF5722), width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        child: const Text(
          'Cancelar',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Future<void> _cancelSale() async {
    if (_cart.isEmpty) return;
    final confirm = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: _accent.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.cancel_outlined,
                    color: _accent,
                    size: 32,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Cancelar venta',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF212121),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  '¿Estás seguro de que deseas cancelar la venta y quitar todos los productos del carrito?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    color: Color(0xFF212121),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                   Expanded(
                      child: CancelButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        style: _saleAcceptStyle,
                        child: const Text('Aceptar'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirm == true && mounted) setState(_clearCart);
  }

  Future<void> _checkout() async {
    if (_busy || _count == 0) return;
    if (!_employee) {
      _message('Solo los empleados pueden registrar ventas.');
      return;
    }
    final branchId = _selectedBranch ??
        (_permittedBranches.isNotEmpty ? _permittedBranches.first : null);
    if (branchId == null || !_permittedBranches.contains(branchId)) {
      _message('No tienes una sucursal activa asignada para vender.');
      return;
    }
    final targetBranch = branchId;
    final requiredByProduct = <String, double>{};
    for (final entry in _cart.entries) {
      if (entry.value <= 0) continue;
      final product = _cartProducts[entry.key]!;
      final id = _realProductId(entry.key);
      requiredByProduct[id] = (requiredByProduct[id] ?? 0) +
          entry.value * _units(entry.key, product);
    }
    final needsInventoryUpdate = requiredByProduct.entries.any(
      (entry) => _stock(entry.key, branchId: targetBranch) < entry.value,
    );
    if (needsInventoryUpdate) {
      _message('Existencias insuficientes. Actualiza tu inventario.');
    }
    setState(() => _busy = true);
    final Map<String, dynamic>? paymentResult;
    try {
      paymentResult = await _paymentDialog();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (paymentResult == null || !mounted) return;
    final showTicket = paymentResult['show_ticket'] == true;
    final payments = (paymentResult['payments'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (payments.isEmpty) return;
    setState(() => _busy = true);
    try {
      final items = _cart.entries.where((entry) => entry.value > 0).map((entry) {
        final product = _cartProducts[entry.key]!;
        final type = _typeFor(entry.key, product);
        return <String, dynamic>{
          'id_products': _realProductId(entry.key),
          'name_product': _productName(product),
          'quantity_product': entry.value,
          'unitPrince_product': _price(entry.key, product),
          'discount_amount': _discount(entry.key, product, entry.value),
          'id_type': _id(type['id_type']),
          'name_type': _typeName(entry.key, product),
          'units_per_sale': _units(entry.key, product),
        };
      }).toList();
      final saleId = await _saleService.registerSale(
        items: items,
        payments: payments,
        allowedBranchIds: {targetBranch},
        selectedBranchId: targetBranch,
        cashReceived: (paymentResult['cash_received'] as num).toDouble(),
        change: (paymentResult['change'] as num).toDouble(),
      );
      if (!mounted) return;
      setState(_clearCart);
      if (showTicket && mounted) {
        await SaleTicket.printNow(context, saleId: saleId);
      }
      if (mounted) {
        if (needsInventoryUpdate) {
          _message('Venta registrada. Actualiza tu inventario.');
        } else if (!showTicket) {
          _message('¡Venta registrada correctamente!', success: true);
        }
      }
    } catch (error) {
      _message(
        'No se pudo registrar la venta: ${'$error'.replaceFirst('Bad state: ', '')}',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Map<String, dynamic>?> _paymentDialog() async {
    final snapshot =
        await FirebaseFirestore.instance.collection('payment_methods').get();
    if (!mounted) return null;
    final methods = snapshot.docs.where((doc) {
      final data = doc.data();
      return data['payment_methods_satatus'] == true ||
          data['payment_methods_status'] == true;
    }).toList();
    if (methods.isEmpty) {
      _message('No hay formas de pago activas en la base de datos.');
      return null;
    }
    final controllers = <String, TextEditingController>{
      for (final doc in methods) doc.id: TextEditingController(text: '0.00'),
    };
    final selected = <String>{};
    String query = '';
    String? error;
    bool expanded = true;
    double amount(String id) {
      final raw = controllers[id]!
          .text
          .replaceAll(',', '')
          .replaceAll(r'$', '')
          .trim();
      return double.tryParse(raw) ?? 0;
    }
    String formatted(double value) {
      final parts = value.toStringAsFixed(2).split('.');
      final whole = parts[0].replaceAllMapped(
        RegExp(r'\B(?=(\d{3})+(?!\d))'),
        (_) => ',',
      );
      return '$whole.${parts[1]}';
    }

    void changeAmount(String id, double value) {
      final next = formatted(value.isFinite && value > 0 ? value : 0);
      controllers[id]!.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }

    void confirmPayment(
      BuildContext dialogContext,
      void Function(void Function()) refresh,
      bool withTicket,
      List<String> cashIds,
      double cashReceived,
    ) {
      if (selected.isEmpty ||
          selected.any((id) => !amount(id).isFinite || amount(id) < 0)) {
        refresh(
          () => error = 'Selecciona una forma de pago e ingresa importes válidos.',
        );
        return;
      }
      final totalCents = (_total * 100).round();
      final paidCents = selected.fold<int>(
        0,
        (total, id) => total + (amount(id) * 100).round(),
      );
      final changeCents = paidCents > totalCents ? paidCents - totalCents : 0;
      final cashCents = (cashReceived * 100).round();
      if (paidCents < totalCents) {
        refresh(
          () => error =
              'Faltan ${_money((totalCents - paidCents) / 100)} para completar el pago.',
        );
        return;
      }
      if (changeCents > cashCents) {
        refresh(
          () => error =
              'El excedente debe recibirse en efectivo para poder dar cambio.',
        );
        return;
      }
      var remainingChange = changeCents;
      final payments = <Map<String, dynamic>>[];
      for (final id in selected) {
        var cents = (amount(id) * 100).round();
        if (cashIds.contains(id) && remainingChange > 0) {
          final discount = cents < remainingChange ? cents : remainingChange;
          cents -= discount;
          remainingChange -= discount;
        }
        if (cents > 0) {
          payments.add({
            'id_payment_methods': id,
            'amount': (cents / 100).toStringAsFixed(2),
          });
        }
      }
      Navigator.pop(dialogContext, <String, dynamic>{
        'payments': payments,
        'cash_received': cashCents / 100,
        'change': changeCents / 100,
        'show_ticket': withTicket,
      });
    }
    try {
      return await showDialog<Map<String, dynamic>>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, refresh) {
            final paid = selected.fold<double>(
              0,
              (total, id) => total + amount(id),
            );
            final change = paid > _total ? paid - _total : 0.0;
            final cashIds = selected
                .where(
                  (id) => methods.any(
                    (doc) =>
                        doc.id == id &&
                        '${doc.data()['payment_methods_name'] ?? ''}'
                                .trim()
                                .toLowerCase() ==
                            'efectivo',
                  ),
                )
                .toList();
            final cashReceived = cashIds.fold<double>(
              0,
              (total, id) => total + amount(id),
            );
            final filtered = methods
                .where(
                  (doc) => '${doc.data()['payment_methods_name'] ?? ''}'
                      .toLowerCase()
                      .contains(query.toLowerCase()),
                )
                .toList();
            return Dialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 20,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 550,
                  maxHeight: MediaQuery.sizeOf(context).height - 40,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 22, 20, 10),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Registrar pago de venta',
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            icon: const Icon(Icons.close_rounded, size: 25),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 6, 24, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFAFCFC),
                                border: Border.all(
                                  color: const Color(0xFFBDBDBD),
                                ),
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  InkWell(
                                    onTap: () =>
                                        refresh(() => expanded = !expanded),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text(
                                                'Seleccionar forma de pago',
                                                style: TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                selected.isEmpty
                                                    ? 'Selecciona una o varias formas de pago'
                                                    : '${selected.length} forma(s) agregada(s)',
                                                style: const TextStyle(
                                                  color: _accent,
                                                  fontSize: 14,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          expanded
                                              ? Icons.keyboard_arrow_up_rounded
                                              : Icons
                                                  .keyboard_arrow_down_rounded,
                                          color: _accent,
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (expanded) ...[
                                    const SizedBox(height: 12),
                                    SizedBox(
                                      height: 54,
                                      child: TextField(
                                        onChanged: (value) =>
                                            refresh(() => query = value),
                                        decoration: InputDecoration(
                                          hintText: 'Buscar forma de pago...',
                                          prefixIcon: const Icon(
                                            Icons.search,
                                            color: _accent,
                                          ),
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                            vertical: 12,
                                          ),
                                          border: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            borderSide: const BorderSide(
                                              color: _accent,
                                              width: 1.5,
                                            ),
                                          ),
                                          enabledBorder: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            borderSide: const BorderSide(
                                              color: Color(0xFFBDBDBD),
                                            ),
                                          ),
                                          focusedBorder: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            borderSide: const BorderSide(
                                              color: _accent,
                                              width: 1.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    for (final doc in filtered)
                                      ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        leading: Icon(
                                          selected.contains(doc.id)
                                              ? Icons.check_circle_rounded
                                              : Icons
                                                  .radio_button_unchecked_rounded,
                                          color: selected.contains(doc.id)
                                              ? _accent
                                              : const Color(0xFFBDBDBD),
                                          size: 31,
                                        ),
                                        title: Text(
                                          '${doc.data()['payment_methods_name'] ?? 'Forma de pago'}',
                                        ),
                                        onTap: () => refresh(() {
                                          error = null;
                                          if (selected.remove(doc.id)) {
                                            changeAmount(doc.id, 0);
                                          } else {
                                            selected.add(doc.id);
                                            if (selected.length == 1) {
                                              changeAmount(doc.id, _total);
                                            }
                                          }
                                        }),
                                      ),
                                    if (filtered.isEmpty)
                                      const Padding(
                                        padding: EdgeInsets.all(12),
                                        child: Text(
                                          'No se encontraron formas de pago.',
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 24),
                            const Text(
                              'Importes por forma de pago',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 12),
                            for (final doc in methods)
                              if (selected.contains(doc.id)) ...[
                                Container(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFAFAFA),
                                    border: Border.all(
                                      color: const Color(0xFFE0E0E0),
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${doc.data()['payment_methods_name'] ?? 'Forma de pago'}',
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 14),
                                      TextField(
                                        controller: controllers[doc.id],
                                        keyboardType:
                                            const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                        inputFormatters: const [
                                          _SaleThousandsFormatter(),
                                        ],
                                        onTapOutside: (_) => refresh(
                                          () => changeAmount(
                                            doc.id,
                                            amount(doc.id),
                                          ),
                                        ),
                                        onChanged: (_) =>
                                            refresh(() => error = null),
                                        onEditingComplete: () => refresh(
                                          () => changeAmount(
                                            doc.id,
                                            amount(doc.id),
                                          ),
                                        ),
                                        decoration: InputDecoration(
                                          labelText: 'Cantidad recibida',
                                          floatingLabelBehavior:
                                              FloatingLabelBehavior.always,
                                          prefixText: r'$ ',
                                          filled: true,
                                          fillColor: const Color(0xFFF5F5F5),
                                          border: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            borderSide: const BorderSide(
                                              color: Color(0xFFE0E0E0),
                                            ),
                                          ),
                                          enabledBorder: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            borderSide: const BorderSide(
                                              color: Color(0xFFE0E0E0),
                                            ),
                                          ),
                                          focusedBorder: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            borderSide: const BorderSide(
                                              color: _accent,
                                              width: 1.5,
                                            ),
                                          ),
                                          suffixIconConstraints:
                                              const BoxConstraints(
                                            minWidth: 44,
                                            minHeight: 56,
                                          ),
                                          suffixIcon: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              InkWell(
                                                onTap: () => refresh(
                                                  () => changeAmount(
                                                    doc.id,
                                                    amount(doc.id) + 1,
                                                  ),
                                                ),
                                                child: const SizedBox(
                                                  width: 44,
                                                  height: 27,
                                                  child: Icon(
                                                    Icons
                                                        .keyboard_arrow_up_rounded,
                                                    color: _accent,
                                                  ),
                                                ),
                                              ),
                                              InkWell(
                                                onTap: () => refresh(
                                                  () => changeAmount(
                                                    doc.id,
                                                    amount(doc.id) - 1,
                                                  ),
                                                ),
                                                child: const SizedBox(
                                                  width: 44,
                                                  height: 27,
                                                  child: Icon(
                                                    Icons
                                                        .keyboard_arrow_down_rounded,
                                                    color: _accent,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFAFAFA),
                                border: Border.all(
                                  color: const Color(0xFFE0E0E0),
                                ),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Column(
                                children: [
                                  _paymentSummaryLine(
                                    'Total a cobrar',
                                    _money(_total),
                                  ),
                                  const Divider(height: 18),
                                  _paymentSummaryLine(
                                    'Total de este pago',
                                    _money(paid),
                                  ),
                                  const Divider(height: 18),
                                  _paymentSummaryLine(
                                    'Cambio',
                                    _money(change),
                                  ),
                                ],
                              ),
                            ),
                            if (error != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Text(
                                  error!,
                                  style: const TextStyle(color: Colors.red),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          Widget action(String label, bool withTicket) =>
                              SizedBox(
                                height: 54,
                                child: OutlinedButton(
                                  onPressed: () => confirmPayment(
                                    dialogContext,
                                    refresh,
                                    withTicket,
                                    cashIds,
                                    cashReceived,
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.black,
                                    backgroundColor: _pale,
                                    side: const BorderSide(
                                      color: _accent,
                                      width: 1.5,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  child: Text(
                                    label,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              );
                          if (constraints.maxWidth < 440) {
                            return Column(
                              children: [
                                action('Confirmar venta', false),
                                const SizedBox(height: 10),
                                action('Confirmar venta con ticket', true),
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(
                                child: action('Confirmar venta', false),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: action(
                                  'Confirmar venta con ticket',
                                  true,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    } finally {
      Future.delayed(const Duration(milliseconds: 500), () {
        for (final controller in controllers.values) {
          controller.dispose();
        }
      });
    }
  }

  Widget _paymentSummaryLine(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );
  void _holdCurrentSale() {
    if (_cart.isEmpty) {
      _message('Agrega productos antes de poner en espera.');
      return;
    }
    setState(() {
      _heldSales.add({
        'number': _nextHeldSale++,
        'branch': _selectedBranch,
        'cart': Map<String, int>.from(_cart),
        'products': Map<String, Map<String, dynamic>>.from(_cartProducts),
        'ids': Map<String, String>.from(_cartProductIds),
        'types': Map<String, Map<String, dynamic>>.from(_cartTypes),
      });
      _clearCart();
    });
    _message('Venta guardada en espera. Puedes atender a otro cliente.');
  }

  Future<void> _resumeSale() async {
    if (_heldSales.isEmpty) return;
    final index = await showDialog<int>(
      context: context,
      barrierColor: Colors.black54,
      builder: (dialogContext) => _choiceDialog(
        dialogContext: dialogContext,
        title: 'Ventas en espera',
        subtitle: 'Elige la venta que quieres retomar.',
        items: [
          for (var i = 0; i < _heldSales.length; i++)
            _choiceTile(
              icon: Icons.pause_circle_outline,
              title: 'Venta ${_heldSales[i]['number']}',
              subtitle: _heldSummary(_heldSales[i]),
              onTap: () => Navigator.pop(dialogContext, i),
            ),
        ],
      ),
    );
    if (index == null || !mounted) return;
    if (_cart.isNotEmpty) _holdCurrentSale();
    setState(() {
      final sale = _heldSales.removeAt(index);
      _clearCart();
      _selectedBranch = sale['branch'] as String?;
      _cart.addAll(sale['cart'] as Map<String, int>);
      _cartProducts.addAll(
        sale['products'] as Map<String, Map<String, dynamic>>,
      );
      _cartProductIds.addAll(sale['ids'] as Map<String, String>);
      _cartTypes.addAll(
        sale['types'] as Map<String, Map<String, dynamic>>,
      );
    });
  }

  Widget _choiceDialog({
    required BuildContext dialogContext,
    required String title,
    String? subtitle,
    required List<Widget> items,
  }) {
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: MediaQuery.sizeOf(dialogContext).height - 48,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 14, color: Colors.black54),
                ),
              ],
              const SizedBox(height: 16),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: items,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFF5722),
                    backgroundColor: Colors.white,
                    side: const BorderSide(
                      color: Color(0xFFFF5722),
                      width: 1.4,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  child: const Text(
                    'Cancelar',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _choiceTile({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _accent, width: 1.2),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _pale,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: _accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.blueGrey,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: _accent),
            ],
          ),
        ),
      ),
    );
  }

  String _heldSummary(Map<String, dynamic> sale) {
    final cart = sale['cart'] as Map<String, int>;
    final products = sale['products'] as Map<String, Map<String, dynamic>>;
    final types = sale['types'] as Map<String, Map<String, dynamic>>;
    int pieces = 0;
    double total = 0;
    cart.forEach((key, quantity) {
      if (quantity <= 0) return;
      final product = products[key];
      if (product == null) return;
      final type = types[key] ?? const <String, dynamic>{};
      pieces += quantity;
      total += quantity *
          _number(type['price'] ?? product['prince'] ?? product['price'] ?? 0);
    });
    final label = pieces == 1 ? '1 producto' : '$pieces productos';
    return '$label · ${_money(total)}';
  }

  Widget _toolbar() {
    final salesHistory = SizedBox(
      height: 56,
      child: OutlinedButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SaleHistoryScreen(
              allowedBranchIds: widget.allowedBranchIds,
            ),
          ),
        ),
        style: OutlinedButton.styleFrom(
          backgroundColor: _pale,
          foregroundColor: Colors.black,
          side: const BorderSide(color: _accent, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: const Text(
          'Ver ventas',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    );
    final alertCount = _lowStockProductIds.length;
    final lowStockMessage = alertCount == 0
        ? null
        : InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ProductScreen(
                  initialBranchId: _selectedBranch,
                  initialStockFilter: 'agotados',
                ),
              ),
            ),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8EB),
                border: Border.all(color: const Color(0xFFFFD8A3)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xFFE65100),
                    size: 18,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      'Revisar inventario ($alertCount)',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF9C4B00),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
    final buttons = <Widget>[
      ..._filterItems(),
      SizedBox(
        height: 52,
        child: OutlinedButton(
          onPressed: _busy ? null : _holdCurrentSale,
          style: OutlinedButton.styleFrom(
            backgroundColor: _pale,
            foregroundColor: Colors.black,
            side: const BorderSide(color: _accent, width: 1.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          child: const Text(
            'Nueva venta',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ),
      SizedBox(
        height: 52,
        child: OutlinedButton(
          onPressed: _heldSales.isEmpty || _busy ? null : _resumeSale,
          style: OutlinedButton.styleFrom(
            backgroundColor: _pale,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            side: const BorderSide(color: _accent, width: 1.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.pause_circle_outline,
                color: _accent,
                size: 18,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Ventas en espera (${_heldSales.length})',
                    maxLines: 1,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      _cancelActionButton(),
      ?lowStockMessage,
      salesHistory,
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        if (constraints.maxWidth >= 800) {
          final weights = lowStockMessage == null
              ? const <int>[125, 155, 105, 165, 110, 105]
              : const <int>[125, 155, 105, 165, 110, 170, 105];
          return Row(
            children: [
              for (var i = 0; i < buttons.length; i++) ...[
                if (i > 0) const SizedBox(width: gap),
                Expanded(
                  flex: weights[i],
                  child: SizedBox(height: 56, child: buttons[i]),
                ),
              ],
            ],
          );
        }
        final itemWidth = (constraints.maxWidth - gap) / 2;
        final mobileButtons = <Widget>[
          ..._filterItems(),
          buttons[2],
          buttons[3],
          _cancelActionButton(),
          if (lowStockMessage != null) lowStockMessage else salesHistory,
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final button in mobileButtons)
                  SizedBox(width: itemWidth, height: 56, child: button),
              ],
            ),
            if (lowStockMessage != null) ...[
              const SizedBox(height: gap),
              SizedBox(width: double.infinity, height: 56, child: salesHistory),
            ],
          ],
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
      bottomNavigationBar: _catalogPagination(),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Ventas',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w600,
                    color: Colors.black,
                  ),
                ),
                const SizedBox(height: 7),
                const Text(
                  'Busca o escanea productos, prepara la venta y registra el cobro.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54, fontSize: 15),
                ),
                const SizedBox(height: 26),
                _messages(),
                Row(
                  children: [
                    Expanded(child: _searchField()),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: OutlinedButton(
                        onPressed: _scanBarcode,
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          backgroundColor: _pale,
                          foregroundColor: _accent,
                          side: const BorderSide(color: _accent, width: 1.5),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Icon(Icons.qr_code_scanner, size: 24),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _toolbar(),
                const SizedBox(height: 18),
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth < 1050) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _catalog(),
                          const SizedBox(height: 18),
                          _cartPanel(),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: _catalog()),
                        const SizedBox(width: 14),
                        Expanded(flex: 5, child: _cartPanel()),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SaleQuantityField extends StatefulWidget {
  final int quantity;
  final bool enabled;
  final ValueChanged<int> onChanged;
  const _SaleQuantityField({
    super.key,
    required this.quantity,
    required this.enabled,
    required this.onChanged,
  });

  @override
  State<_SaleQuantityField> createState() => _SaleQuantityFieldState();
}

class _SaleQuantityFieldState extends State<_SaleQuantityField> {
  late final TextEditingController _controller;
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.quantity}');
    _focus = FocusNode(debugLabel: 'saleQuantity')..addListener(_onFocus);
  }

  void _sync() {
    final text = '${widget.quantity}';
    if (_controller.text != text) {
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  void _onFocus() {
    if (!_focus.hasFocus) _sync();
  }

  @override
  void didUpdateWidget(covariant _SaleQuantityField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.quantity != widget.quantity || !widget.enabled) _sync();
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        enabled: widget.enabled,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        textAlignVertical: TextAlignVertical.center,
        expands: true,
        maxLines: null,
        minLines: null,
        cursorColor: _accent,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(16),
        ],
        onTap: () {
          _controller.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _controller.text.length,
          );
        },
        onChanged: (text) {
          final value =
              (int.tryParse(text) ?? 1).clamp(1, 9007199254740991).toInt();
          widget.onChanged(value);
        },
        onSubmitted: (_) {
          _sync();
          _focus.unfocus();
        },
        onTapOutside: (_) => _focus.unfocus(),
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        decoration: const InputDecoration(
          isDense: true,
          isCollapsed: true,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    );
  }
}
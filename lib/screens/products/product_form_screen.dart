import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../services/auth_service.dart';
import '../../services/product_service.dart';
import '../../widgets/primary_button.dart';
import 'dart:async';
import 'dart:ui' as ui;

const Color _green = Color(0xFF0F6B1F);
const Color _borderGrey = Color(0xFFBDBDBD);
const Color _hintGrey = Color(0xFF9E9E9E);
const Color _textDark = Color(0xFF212121);
const Color _teal = Color(0xFF63B7C4);
const Color _red = Color(0xFFF4512A);
const Color _cancel = Color(0xFFFF5722);
class PrimeraLetraMayusculaFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final texto = newValue.text;
    if (texto.isEmpty) return newValue;
    final posicion = texto.indexOf(RegExp(r'[a-záéíóúñü]', caseSensitive: false));
    if (posicion == -1) return newValue;
    final nuevoTexto = texto.replaceRange(
      posicion,
      posicion + 1,
      texto[posicion].toUpperCase(),
    );
    return newValue.copyWith(text: nuevoTexto);
  }
}
class ProductFormScreen extends StatefulWidget {
  const ProductFormScreen({super.key});
  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final ProductService _productService = ProductService();
  final ImagePicker _picker = ImagePicker();
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _barcodeController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _newCategoryController =TextEditingController();
  final TextEditingController _newTypeController = TextEditingController();
  final TextEditingController _stockController =  TextEditingController(text: '0');
  final Map<String, TextEditingController> _priceControllers = {};
  final Map<String, TextEditingController> _unitsControllers = {};
  List<Map<String, dynamic>> _branches = [];
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _types = [];
  final Set<String> _selectedBranchIds = {};
  final Map<String, TextEditingController> _stockControllersByBranch = {};
  String? _selectedCategoryId;
  final List<Map<String, dynamic>> _saleTypes = [];
  DateTime _entryDate = DateTime.now();
  DateTime? _expiryDate;
  XFile? _image;
  Uint8List? _imageBytes;
  bool _saving = false;
  bool _loadingOptions = true;
  bool _creatingCategory = false;
  bool _creatingType = false;
  bool _categoriaAbierta = false;
  bool _sucursalAbierta = false;
  bool _tiposAbiertos = false;
  String _typeQuery = '';
  String? _errorMessage;
  String? _successMessage;
  Timer? _messageTimer;
  bool get _esEmpleado =>
      (Session.user?.roleUser ?? '').trim().toLowerCase() == 'empleado';
   bool get _puedeModificarPrecios {
    final rol = (Session.user?.roleUser ?? '').trim().toLowerCase();
    return rol == 'administrador' ||
        rol == 'supervisor' ||
        rol == 'empleado';
  }
  bool get _puedeUsarCamara =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  String _capitalizar(String texto) {
  final t = texto.trim();
  if (t.isEmpty) return t;
  return t[0].toUpperCase() + t.substring(1);
}
  String _normalizar(String texto) {
    const con = 'áàäâéèëêíìïîóòöôúùüûñ';
    const sin = 'aaaaeeeeiiiioooouuuun';
    var s = texto.toLowerCase().trim();
    for (var i = 0; i < con.length; i++) {
      s = s.replaceAll(con[i], sin[i]);
    }
    return s.replaceAll(RegExp(r'\s+'), ' ');
  }

  Future<String?> _buscarDuplicado({
    required String name,
    required String description,
    required String barcode,
    required Iterable<String> branchIds,
    String? excluirProductId,
  }) async {
    final claveNombre = _normalizar('$name $description');
    final codigo = barcode.trim().toLowerCase();
    final productos = await _db.collection('products').get();
    final motivos = <String, String>{}; // idProducto -> motivo
    for (final doc in productos.docs) {
      if (doc.id == excluirProductId) continue;
      final d = doc.data();
      final mismoCodigo =
          (d['barcode'] ?? '').toString().trim().toLowerCase() == codigo;
      final mismoNombre = _normalizar(
            '${d['name_product'] ?? ''} ${d['description_product'] ?? ''}',
          ) ==
          claveNombre;
      if (mismoCodigo) {
        motivos[doc.id] = 'código de barras';
      } else if (mismoNombre) {
        motivos[doc.id] = 'nombre y descripción';
      }
    }
    if (motivos.isEmpty) return null;
    for (final branchId in branchIds) {
      final inv = await _db
          .collection('inventory')
          .where('id_branches', isEqualTo: branchId)
          .get();
      for (final doc in inv.docs) {
        final idProducto = (doc.data()['id_products'] ?? '').toString();
        if (motivos.containsKey(idProducto)) {
          final sucursal = _branches.firstWhere(
            (b) => b['id'].toString() == branchId,
            orElse: () => <String, dynamic>{},
          );
          final nombreSucursal =
              (sucursal['branch_name'] ?? 'esta sucursal').toString();
          return 'Ya existe un producto con el mismo ${motivos[idProducto]} en $nombreSucursal.';
        }
      }
    }
    return null;
  }

  Widget _promotionSection(Map<String, dynamic> item, {required bool locked}) {
    final promo = item['promotion'] is Map
        ? Map<String, dynamic>.from(item['promotion'] as Map)
        : <String, dynamic>{};
    final enabled = promo['enabled'] == true;
    final minQty = (promo['min_quantity'] as num?)?.toInt() ?? 1;
    final discount = (promo['discount_value'] as num?)?.toDouble() ?? 0;
    final percentage = promo['discount_type'] != 'amount';
    final label = enabled
        ? 'Desde $minQty unidades: ${percentage ? '${discount.toStringAsFixed(discount == discount.roundToDouble() ? 0 : 2)}%' : '\$${_promotionMoney(discount)}'} de descuento'
        : 'Sin promoción';
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _teal.withValues(alpha: 0.07),
        border: Border.all(color: _teal, width: 1.2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.local_offer_outlined, color: _teal, size: 21),
          const SizedBox(width: 8),
          const Expanded(child: Text('Promoción / descuento',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _textDark))),
          if (!locked)
            OutlinedButton(
              onPressed: () => _editPromotion(item),
              style: OutlinedButton.styleFrom(
                foregroundColor: _textDark,
                backgroundColor: _teal.withValues(alpha: 0.12),
                side: const BorderSide(color: _teal, width: 1.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(enabled ? 'Editar' : 'Agregar',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          if (enabled && !locked)
            IconButton(
              tooltip: 'Eliminar promoción',
              onPressed: () => setState(() => item.remove('promotion')),
              icon: const Icon(Icons.delete_outline, color: _red),
            ),
        ]),
        Text(label, style: const TextStyle(color: _hintGrey, fontSize: 13)),
      ]),
    );
  }
  String _promotionMoney(double value) {
    final parts = value.toStringAsFixed(2).split('.');
    final whole = parts[0].replaceAllMapped(
        RegExp(r'\B(?=(\d{3})+(?!\d))'), (match) => ',');
    return '$whole.${parts[1]}';
  }

  Future<void> _editPromotion(Map<String, dynamic> item) async {
    final current = item['promotion'] is Map
        ? Map<String, dynamic>.from(item['promotion'] as Map)
        : <String, dynamic>{};
    final quantityController = TextEditingController(
        text: ((current['min_quantity'] as num?)?.toInt() ?? 6).toString());
    final initialDiscount = (current['discount_value'] as num?)?.toDouble() ?? 10;
    final initialType = current['discount_type'] == 'amount' ? 'amount' : 'percent';
    final valueController = TextEditingController(
      text: initialType == 'percent'
          ? initialDiscount.toStringAsFixed(0)
          : _promotionMoney(initialDiscount),
    );
    var type = current['discount_type'] == 'amount' ? 'amount' : 'percent';
    String? error;
    bool discountExpanded = false;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, updateDialog) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: _teal, width: 1.5)),
          title: const Text('Promoción', style: TextStyle(fontSize: 18, color: _textDark)),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Cantidad mínima de esta forma de venta',
                    style: TextStyle(color: _textDark, fontSize: 13)),
                const SizedBox(height: 7),
                TextField(
                  controller: quantityController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    hintText: 'Ejemplo: 6',
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: _borderGrey)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: _teal, width: 1.5)),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Tipo de descuento', style: TextStyle(color: _textDark, fontSize: 13)),
                const SizedBox(height: 7),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: discountExpanded ? _teal : _borderGrey,
                      width: discountExpanded ? 1.5 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => updateDialog(
                          () => discountExpanded = !discountExpanded,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 15, vertical: 16,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  type == 'percent'
                                      ? 'Porcentaje (%)'
                                      : 'Cantidad fija (\$)',
                                  style: const TextStyle(
                                    color: _textDark, fontSize: 14,
                                  ),
                                ),
                              ),
                              Icon(
                                discountExpanded
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                color: _teal,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (discountExpanded) ...[
                        const Divider(height: 1, color: _borderGrey),
                        for (final option in const [
                          ('percent', 'Porcentaje (%)'),
                          ('amount', 'Cantidad fija (\$)'),
                        ])
                          InkWell(
                            onTap: () => updateDialog(() {
                              if (type != option.$1) {
                                final raw = double.tryParse(
                                  valueController.text.replaceAll(',', ''),
                                ) ?? 0;
                                type = option.$1;
                                valueController.value = TextEditingValue(
                                  text: type == 'percent'
                                      ? raw.round().toString()
                                      : _promotionMoney(raw),
                                );
                              }
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 15, vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    type == option.$1
                                        ? Icons.check_circle_rounded
                                        : Icons.radio_button_unchecked_rounded,
                                    color: type == option.$1
                                        ? _teal : _borderGrey,
                                    size: 23,
                                  ),
                                  const SizedBox(width: 12),
                                  Text(option.$2, style: const TextStyle(
                                    color: _textDark, fontSize: 14,
                                  )),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(type == 'percent' ? 'Descuento (%)' : 'Descuento (\$)',
                    style: const TextStyle(color: _textDark, fontSize: 13)),
                const SizedBox(height: 7),
                TextField(
                  controller: valueController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    TextInputFormatter.withFunction((oldValue, newValue) {
                      final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
                      if (digits.isEmpty) {
                        return const TextEditingValue(text: '');
                      }
                      final number = int.tryParse(digits) ?? 0;
                      final formatted = type == 'percent'
                          ? number.toString()
                          : _promotionMoney(number.toDouble());
                      return TextEditingValue(
                        text: formatted,
                        selection: TextSelection.collapsed(
                          offset: formatted.length,
                        ),
                      );
                    }),
                  ],
                  decoration: InputDecoration(
                    hintText: type == 'percent' ? 'Ejemplo: 10' : 'Ejemplo: 50.00',
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: 40, minHeight: 50,
                    ),
                    suffixIcon: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () => updateDialog(() {
                            final currentValue = double.tryParse(
                              valueController.text.replaceAll(',', ''),
                            ) ?? 0;
                            final next = type == 'percent'
                                ? (currentValue + 1).clamp(0, 100).toDouble()
                                : currentValue + 1;
                            final formatted = type == 'percent'
                                ? next.toInt().toString()
                                : _promotionMoney(next);
                            valueController.value = TextEditingValue(
                              text: formatted,
                              selection: TextSelection.collapsed(
                                offset: formatted.length,
                              ),
                            );
                          }),
                          child: const Icon(Icons.keyboard_arrow_up_rounded,
                            color: _teal, size: 22),
                        ),
                        InkWell(
                          onTap: () => updateDialog(() {
                            final currentValue = double.tryParse(
                              valueController.text.replaceAll(',', ''),
                            ) ?? 0;
                            final next = (currentValue - 1).clamp(0, double.infinity).toDouble();
                            final formatted = type == 'percent'
                                ? next.toInt().toString()
                                : _promotionMoney(next);
                            valueController.value = TextEditingValue(
                              text: formatted,
                              selection: TextSelection.collapsed(
                                offset: formatted.length,
                              ),
                            );
                          }),
                          child: const Icon(Icons.keyboard_arrow_down_rounded,
                            color: _teal, size: 22),
                        ),
                      ],
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _borderGrey),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _teal, width: 1.5),
                    ),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: _red, fontSize: 12)),
                ],
                const SizedBox(height: 10),
                const Text('Opcional. Puedes editar o eliminar esta promoción cuando termine.',
                    style: TextStyle(color: _hintGrey, fontSize: 12)),
              ],
            )),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext),
              style: OutlinedButton.styleFrom(foregroundColor: _red,
                  side: const BorderSide(color: _red),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              child: const Text('Cancelar'),
            ),
            OutlinedButton(
              onPressed: () {
                final q = int.tryParse(quantityController.text.trim());
                final v = double.tryParse(valueController.text.trim().replaceAll(',', ''));
                if (q == null || q < 2 || v == null || !v.isFinite ||
                    v <= 0 || (type == 'percent' && v > 100)) {
                  updateDialog(() => error = 'Ingresa una cantidad mínima de 2 y un descuento válido.');
                  return;
                }
                Navigator.pop(dialogContext, <String, dynamic>{
                  'enabled': true,
                  'min_quantity': q,
                  'discount_type': type,
                  'discount_value': v,
                });
              },
              style: OutlinedButton.styleFrom(
                  foregroundColor: _textDark,
                  backgroundColor: _teal.withValues(alpha: 0.12),
                  side: const BorderSide(color: _teal, width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    quantityController.dispose();
    valueController.dispose();
    if (result != null && mounted) {
      setState(() => item['promotion'] = result);
    }
  }

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _barcodeController.dispose();
    _descriptionController.dispose();
    _newCategoryController.dispose();
    _newTypeController.dispose();
    _stockController.dispose();
    _messageTimer?.cancel();
    for (final controller in _stockControllersByBranch.values) {
      controller.dispose();
    }
    _scrollController.dispose();
    for (final controller in _priceControllers.values) {
      controller.dispose();
    }
    for (final controller in _unitsControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }
  void _agregarIdSucursal(Set<String> ids, dynamic value) {
    if (value == null) return;
    if (value is DocumentReference) {
      ids.add(value.id);
      return;
    }
    if (value is Iterable) {
      for (final item in value) {
        _agregarIdSucursal(ids, item);
      }
      return;
    }
    if (value is Map) {
      final id = value['id'] ??
          value['id_branches'] ??
          value['branch_id'] ??
          value['idBranches'] ??
          value['reference'];
      if (id != null) {
        _agregarIdSucursal(ids, id);
      }
      return;
    }
    final texto = value.toString().trim();
    if (texto.isEmpty || texto == 'null') return;
    final id = texto.contains('/') ? texto.split('/').last : texto;
    if (id.isNotEmpty) {
      ids.add(id);
    }
  }

  Future<void> _loadOptions() async {
    if (mounted) {
      setState(() => _loadingOptions = true);
    }
    try {
      final results = await Future.wait([
        _db.collection('categories').get(),
        _db.collection('product_types').get(),
        _db.collection('branches').get(),
      ]);
      final categories = results[0].docs
          .map((doc) => <String, dynamic>{
                'id': doc.id,
                ...doc.data(),
              })
          .toList()
        ..sort((a, b) => (a['name_category'] ?? '')
            .toString()
            .toLowerCase()
            .compareTo(
              (b['name_category'] ?? '').toString().toLowerCase(),
            ));
      final types = results[1].docs
          .map((doc) => <String, dynamic>{
                'id': doc.id,
                ...doc.data(),
              })
          .toList()
        ..sort((a, b) => (a['name_type'] ?? '')
            .toString()
            .toLowerCase()
            .compareTo(
              (b['name_type'] ?? '').toString().toLowerCase(),
            ));
      final allBranches = results[2].docs
          .where((doc) => doc.data()['branch_status'] != false)
          .map((doc) => <String, dynamic>{
                'id': doc.id,
                ...doc.data(),
              })
          .toList();
      final user = Session.user;
      final role = (user?.roleUser ?? '').trim().toLowerCase();
      final assignedIds = <String>{};
      _agregarIdSucursal(assignedIds, user?.idBranches);
      final branches = allBranches.where((branch) {
        final branchId = branch['id'].toString();
        if (role == 'administrador') {
          return true;
        }
        if (role == 'supervisor' || role == 'empleado') {
          return assignedIds.contains(branchId);
        }
        return false;
      }).toList()
        ..sort((a, b) => (a['branch_name'] ?? '')
            .toString()
            .toLowerCase()
            .compareTo(
              (b['branch_name'] ?? '').toString().toLowerCase(),
            ));
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _types = types;
        _branches = branches;
        if (_esEmpleado) {
          _selectedBranchIds
            ..clear()
            ..addAll(
              branches.isEmpty
                  ? <String>[]
                  : [branches.first['id'].toString()],
            );
        } else {
          _selectedBranchIds.removeWhere(
            (id) => !branches.any(
              (branch) => branch['id'].toString() == id,
            ),
          );
          if (_selectedBranchIds.isEmpty && branches.isNotEmpty) {
            _selectedBranchIds.add(branches.first['id'].toString());
          }
        }
        for (final id in _selectedBranchIds) {
          _stockControllersByBranch.putIfAbsent(
            id,
            () => TextEditingController(text: _stockController.text),
          );
        }
        _loadingOptions = false;
      });
    } catch (e) {
      debugPrint('Error al cargar opciones: $e');
      if (!mounted) return;
      setState(() => _loadingOptions = false);
      _showError('No se pudieron cargar las opciones del formulario.');
    }
  }

  Future<void> _createCategory() async {
    if (_saving || _creatingCategory) return;
    final name = _capitalizar(_newCategoryController.text);
    if (name.isEmpty) {
      _showError('Escribe el nombre de la categoría.');
      return;
    }
    setState(() => _creatingCategory = true);
    try {
      final snapshot = await _db.collection('categories').get();
      final matches = snapshot.docs.where(
        (doc) =>
            (doc.data()['name_category'] ?? '')
                .toString()
                .trim()
                .toLowerCase() ==
            name.toLowerCase(),
      );
      String id;
      if (matches.isNotEmpty) {
        final existing = matches.first;
        id = existing.id;
        if (existing.data()['status_category'] == false) {
          await existing.reference.update({
            'status_category': true,
          });
        }
      } else {
        final doc = await _db.collection('categories').add({
          'name_category': name,
          'status_category': true,
          'created_at': FieldValue.serverTimestamp(),
        });
        id = doc.id;
      }
      await _loadOptions();
      if (!mounted) return;
      setState(() {
        _selectedCategoryId = id;
        _categoriaAbierta = false;
      });
      _newCategoryController.clear();
      _showSuccess('Categoría seleccionada correctamente.');
    } catch (e) {
      debugPrint('Error al crear categoría: $e');
      _showError('No se pudo crear la categoría.');
    } finally {
      if (mounted) {
        setState(() => _creatingCategory = false);
      }
    }
  }

  Future<void> _createType() async {
    if (_saving || _creatingType) return;
    final name = _capitalizar(_newTypeController.text);
    if (name.isEmpty) {
      _showError('Escribe el nombre de la forma de venta.');
      return;
    }
    setState(() => _creatingType = true);
    try {
      final snapshot = await _db.collection('product_types').get();
      final matches = snapshot.docs.where(
        (doc) =>
            (doc.data()['name_type'] ?? '')
                .toString()
                .trim()
                .toLowerCase() ==
            name.toLowerCase(),
      );
      String id;
      if (matches.isNotEmpty) {
        final existing = matches.first;
        id = existing.id;
        if (existing.data()['status_type'] == false) {
          await existing.reference.update({
            'status_type': true,
          });
        }
      } else {
        final doc = await _db.collection('product_types').add({
          'name_type': name,
          'status_type': true,
          'created_at': FieldValue.serverTimestamp(),
        });
        id = doc.id;
      }
      await _loadOptions();
      if (!mounted) return;
      final type = _types.where(
        (item) => item['id'].toString() == id,
      );
      if (type.isNotEmpty) {
        _toggleSaleType(type.first, true);
      }
      setState(() {
        _tiposAbiertos = true;
        _typeQuery = '';
      });
      _newTypeController.clear();
      _showSuccess('Forma de venta agregada al producto.');
    } catch (e) {
      debugPrint('Error al crear forma de venta: $e');
      _showError('No se pudo crear la forma de venta.');
    } finally {
      if (mounted) {
        setState(() => _creatingType = false);
      }
    }
  }
  bool _typeIsSelected(String id) {
    return _saleTypes.any(
      (item) => item['id_type'].toString() == id,
    );
  }
  void _toggleSaleType(Map<String, dynamic> type, bool selected) {
    if (_saving) return;
    final id = type['id'].toString();
    if (selected && !_typeIsSelected(id)) {
      final name = (type['name_type'] ?? '').toString();
      setState(() {
        _priceControllers[id] = TextEditingController(text: '0.00');
        _unitsControllers[id] = TextEditingController(text: '1');
        _saleTypes.add({
          'id_type': id,
          'name_type': name,
          'price': 0.0,
          'allows_decimal': true,
          'status': true,
          'units_per_sale': 1.0,
        });
        _errorMessage = null;
        _successMessage = null;
      });
    } else if (!selected && _typeIsSelected(id)) {
      setState(() {
        _saleTypes.removeWhere(
          (item) => item['id_type'].toString() == id,
        );
        _priceControllers.remove(id)?.dispose();
        _unitsControllers.remove(id)?.dispose();
        _errorMessage = null;
        _successMessage = null;
      });
    }
  }
  void _updateSalePrice(String id, String value) {
    if (!_puedeModificarPrecios) return;
   final normalized = value.replaceAll(',', '');
    final price = double.tryParse(normalized);
    final index = _saleTypes.indexWhere(
      (item) => item['id_type'].toString() == id,
    );
    if (index < 0) return;
    _saleTypes[index]['price'] =
        price != null && price.isFinite && price >= 0 ? price : 0.0;
    if (_errorMessage != null || _successMessage != null) {
      setState(() {
        _errorMessage = null;
        _successMessage = null;
      });
    }
  }
  void _changeSalePrice(String id, double change) {
    if (_saving || !_puedeModificarPrecios) return;
    final controller = _priceControllers[id];
    if (controller == null) return;
    final actual = double.tryParse(
          controller.text.trim().replaceAll(',', ''),
        ) ??
        0;
    final next = (actual + change).clamp(0.0, 999999999.0);
    final parts = next.toStringAsFixed(2).split('.');
    final entero = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => ',',
    );
    final text = '$entero.${parts[1]}';
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _updateSalePrice(id, text);
    setState(() {});
  }

  Widget _priceField(String id, String typeName) {
    final controller = _priceControllers[id];
    if (controller == null) {
      return const SizedBox.shrink();
    }
    void normalizarPrecio() {
  final valor = double.tryParse(
    controller.text.replaceAll(',', ''),
  ) ?? 0.0;
  final precio = valor.isFinite && valor >= 0 ? valor : 0.0;
  final partes = precio.toStringAsFixed(2).split('.');
  final entero = partes[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (match) => ',',
  );
  final texto = '$entero.${partes[1]}';
  controller.value = TextEditingValue(
    text: texto,
    selection: TextSelection.collapsed(offset: texto.length),
  );
  _updateSalePrice(id, texto);
}
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Precio por $typeName',
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          enabled: !_saving && _puedeModificarPrecios,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
          ),
            onTapOutside: (_) {
            normalizarPrecio();
            FocusManager.instance.primaryFocus?.unfocus();
          },
          onEditingComplete: () {
            normalizarPrecio();
            FocusManager.instance.primaryFocus?.unfocus();
          },
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
            LengthLimitingTextInputFormatter(15),
          ],
          onChanged: (value) => _updateSalePrice(id, value),
          style: const TextStyle(
            fontSize: 15,
            color: _textDark,
          ),
          decoration: InputDecoration(
            hintText: 'Ej. 25.00',
            hintStyle: const TextStyle(
              color: _hintGrey,
              fontSize: 14,
            ),
            prefixText: '\$ ',
            filled: true,
            fillColor: _puedeModificarPrecios
                ? Colors.white
                : const Color(0xFFF7F8F9),
            suffixIcon: SizedBox(
              width: 40,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  InkWell(
                    onTap: _saving || !_puedeModificarPrecios
                        ? null
                        : () => _changeSalePrice(id, 1),
                    child: const SizedBox(
                      width: 38,
                      height: 22,
                      child: Icon(
                        Icons.keyboard_arrow_up_rounded,
                        color: _teal,
                        size: 28,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: _saving || !_puedeModificarPrecios
                        ? null
                        : () => _changeSalePrice(id, -1),
                    child: const SizedBox(
                      width: 38,
                      height: 22,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: _teal,
                        size: 28,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _borderGrey),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _borderGrey),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(
                color: _teal,
                width: 1.6,
              ),
            ),
          ),
        ),
      ],
    );
  }
  void _updateUnitsPerSale(String clave, String value) {
    final n = double.tryParse(value.trim().replaceAll(',', '.'));
    final index = _saleTypes.indexWhere(
      (item) => item['id_type'].toString() == clave,
    );
    if (index < 0) return;
    _saleTypes[index]['units_per_sale'] =
        n != null && n.isFinite && n > 0 ? n : 1.0;
  }
  void _changeUnitsPerSale(String clave, double change) {
    if (_saving) return;
    final controller = _unitsControllers[clave];
    if (controller == null) return;
    final actual = double.tryParse(
          controller.text.trim().replaceAll(',', '.'),
        ) ??
        1;
    final next = (actual + change).clamp(1.0, 999999.0);
    final text = next == next.roundToDouble()
        ? next.toInt().toString()
        : next.toString();
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _updateUnitsPerSale(clave, text);
    setState(() {});
  }

  Widget _unitsField(String clave, String typeName, {bool compacto = false}) {
    final controller = _unitsControllers[clave];
    if (controller == null) {
      return const SizedBox.shrink();
    }
    void normalizarUnidades() {
    final valor = double.tryParse(
      controller.text.replaceAll(',', '.'),
    ) ?? 1.0;

    final unidades = valor.isFinite && valor >= 1
        ? valor
        : 1.0;

    final texto = unidades == unidades.roundToDouble()
        ? unidades.toInt().toString()
        : unidades.toString();

    controller.value = TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: texto.length),
    );

    _updateUnitsPerSale(clave, texto);
    setState(() {});
  }
    final cantidad = double.tryParse(
          controller.text.trim().replaceAll(',', '.'),
        ) ??
        1;
    final cantidadTexto = cantidad == cantidad.roundToDouble()
        ? cantidad.toInt().toString()
        : cantidad.toString();
    const unidad = 'unidades';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Unidades que incluye',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: _textDark,
          ),
        ),
        if (!compacto) ...[
        const SizedBox(height: 4),
        Text(
          'Escribe cuántas unidades del inventario se descuentan cada vez '
          'que vendes 1 $typeName. Si vendes por pieza, déjalo en 1. '
          'Si vendes una caja de 12, pon 12.',
          style: const TextStyle(
            color: _hintGrey,
            fontSize: 12,
            height: 1.4,
          ),
        ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
          ),
          onTapOutside: (_) {
          normalizarUnidades();
          FocusManager.instance.primaryFocus?.unfocus();
          },
          onEditingComplete: () {
            normalizarUnidades();
            FocusManager.instance.primaryFocus?.unfocus();
          },
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
            LengthLimitingTextInputFormatter(10),
          ],
          onChanged: (value) {
            _updateUnitsPerSale(clave, value);
            setState(() {
              _errorMessage = null;
              _successMessage = null;
            });
          },
          style: const TextStyle(
            fontSize: 15,
            color: _textDark,
          ),
          decoration: InputDecoration(
            hintText: 'Ej. 12',
            hintStyle: const TextStyle(
              color: _hintGrey,
              fontSize: 14,
            ),
            filled: true,
            fillColor: Colors.white,
            suffixIcon: SizedBox(
              width: 40,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  InkWell(
                    onTap: _saving
                        ? null
                        : () => _changeUnitsPerSale(clave, 1),
                    child: const SizedBox(
                      width: 38,
                      height: 22,
                      child: Icon(
                        Icons.keyboard_arrow_up_rounded,
                        color: _teal,
                        size: 21,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: _saving
                        ? null
                        : () => _changeUnitsPerSale(clave, -1),
                    child: const SizedBox(
                      width: 38,
                      height: 22,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: _teal,
                        size: 21,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _borderGrey),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _borderGrey),
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _borderGrey),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(
                color: _teal,
                width: 1.6,
              ),
            ),
          ),
        ),
        if (!compacto) ...[
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 9,
          ),
          decoration: BoxDecoration(
            color: _teal.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                color: Color(0xFF757575),
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Al vender 1 $typeName se descontarán $cantidadTexto '
                  '$unidad del inventario.',
                  style: const TextStyle(
                    color: _textDark,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),        ],
      ],
    );
  }

  Widget _campoModalidades() {
    final options = _types.where((item) {
      final name = (item['name_type'] ?? '').toString().toLowerCase();
      return item['status_type'] != false && name.contains(_typeQuery);
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Formas de venta y precios',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          'Selecciona todas las formas de venta que necesites. Cada una tendrá su propio precio.',
          style: TextStyle(
            color: _hintGrey,
            fontSize: 13,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFFAFCFC),
            border: Border.all(color: _borderGrey),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              ListTile(
                title: const Text(
                  'Seleccionar formas de venta',
                  style: TextStyle(
                    color: _textDark,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                trailing: Icon(
                  _tiposAbiertos
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: _teal,
                ),
                onTap: _saving
                    ? null
                    : () => setState(
                          () => _tiposAbiertos = !_tiposAbiertos,
                        ),
              ),
              if (_tiposAbiertos) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: TextField(
                    controller: _newTypeController,
                    enabled: !_saving && !_creatingType,
                    textCapitalization: TextCapitalization.sentences,
                    inputFormatters: [
                      PrimeraLetraMayusculaFormatter(),
                    ],
                    onChanged: (value) => setState(
                      () => _typeQuery = value.trim().toLowerCase(),
                    ),
                    decoration: InputDecoration(
                      hintText: 'Buscar o crear forma de venta...',
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: _teal,
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: _borderGrey),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(
                          color: _teal,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_typeQuery.isNotEmpty &&
                    !options.any(
                      (item) =>
                          (item['name_type'] ?? '')
                              .toString()
                              .trim()
                              .toLowerCase() ==
                          _typeQuery,
                    ))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed:
                            _saving || _creatingType ? null : _createType,
                        icon: _creatingType
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: _teal,
                                ),
                              )
                            : const Icon(Icons.add_rounded),
                        label: Text('Crear "${_capitalizar(_typeQuery)}"'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.black,
                          backgroundColor: _teal.withValues(alpha: 0.12),
                          side: const BorderSide(
                            color: _teal,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (options.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'No hay formas de venta activas que coincidan.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _hintGrey),
                    ),
                  )
                                else
                  ...options.map((type) {
                    final id = type['id'].toString();
                    final selected = _typeIsSelected(id);
                    return ListTile(
                      minLeadingWidth: 0,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      leading: Container(
                        width: 27,
                        height: 27,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: selected ? _teal : Colors.white,
                          border: selected
                              ? null
                              : Border.all(
                                  color: const Color(0xFFBDBDBD),
                                  width: 2.7,
                                ),
                        ),
                        child: selected
                            ? const Icon(
                                Icons.check_rounded,
                                size: 20,
                                color: Colors.white,
                              )
                            : null,
                      ),
                      title: Text(
                        (type['name_type'] ?? '').toString(),
                        style: const TextStyle(
                          color: _textDark,
                          fontSize: 15,
                        ),
                      ),
                      onTap: _saving
                          ? null
                          : () => _toggleSaleType(type, !selected),
                    );
                  }),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_saleTypes.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFAFCFC),
              border: Border.all(color: _borderGrey),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              'Todavía no seleccionas formas de venta. Marca una o varias casillas para asignar sus precios.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _hintGrey,
                height: 1.4,
              ),
            ),
          )
        else
          ..._saleTypes.map((item) {
            final id = item['id_type'].toString();
            final name = (item['name_type'] ?? '').toString();
            final active = item['status'] == true;
            return Container(
              key: ValueKey(id),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: _teal, width: 1.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: _teal.withValues(alpha: 0.13),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.sell_outlined, color: _teal),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          name,
                          style: const TextStyle(
                            color: _textDark,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth < 320) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _priceField(id, name),
                            const SizedBox(height: 10),
                            _unitsField(id, name, compacto: true),
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _priceField(id, name)),
                          const SizedBox(width: 12),
                          Expanded(child: _unitsField(id, name, compacto: true)),
                        ],
                      );
                    },
                  ),
                  _promotionSection(item, locked: _saving),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        active
                            ? Icons.check_circle_outline
                            : Icons.pause_circle_outline,
                        color: active ? _teal : _hintGrey,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          active ? 'Disponible para vender' : 'No disponible',
                          style: TextStyle(
                            color: active ? _textDark : _hintGrey,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
        if (_saleTypes.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: _teal.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, color: _hintGrey, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Las unidades que incluye cada forma de venta se descontarán del inventario al vender.',
                    style: TextStyle(color: _textDark, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _selectImage() async {
    if (_saving) return;
    if (!_puedeUsarCamara) {
      await _pickImage(ImageSource.gallery);
      return;
    }
    final ImageSource? source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Imagen del producto',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: _textDark,
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading:
                    const Icon(Icons.photo_camera_outlined, color: _teal),
                title: const Text('Tomar foto'),
                onTap: () =>
                    Navigator.pop(sheetContext, ImageSource.camera),
              ),
              ListTile(
                leading:
                    const Icon(Icons.photo_library_outlined, color: _teal),
                title: const Text('Subir foto'),
                onTap: () =>
                    Navigator.pop(sheetContext, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;
    await _pickImage(source);
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final selected = await _picker.pickImage(
        source: source,
        maxWidth: 800,
        maxHeight: 800,
      );
      if (selected == null || !mounted) return;
      final XFile imageToProcess = selected;
      Uint8List bytes = await imageToProcess.readAsBytes();
      if (!mounted) return;
      const signature = [137, 80, 78, 71, 13, 10, 26, 10];
      final isPng = bytes.length >= signature.length &&
          List<int>.generate(
            signature.length,
            (i) => bytes[i],
          ).toString() ==
              signature.toString();
      XFile finalImage = imageToProcess;
      if (!isPng) {
        try {
          bytes = await _toPng(bytes);
        } catch (_) {
          _showError('El archivo seleccionado no es una imagen válida.');
          return;
        }
        if (!mounted) return;
        finalImage = XFile.fromData(
          bytes,
          name: 'producto.png',
          mimeType: 'image/png',
        );
      }
      setState(() {
        _image = finalImage;
        _imageBytes = bytes;
      });
    } catch (e) {
      debugPrint('Error al seleccionar imagen: $e');
      _showError(
        source == ImageSource.camera
            ? 'No se pudo abrir la cámara.'
            : 'No se pudo seleccionar la imagen.',
      );
    }
  }

  Future<Uint8List> _toPng(Uint8List bytes) async {
    final ui.Codec codec = await ui.instantiateImageCodec(bytes);
    final ui.FrameInfo frame = await codec.getNextFrame();
    final ByteData? data =
        await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    codec.dispose();
    if (data == null) {
      throw Exception('No se pudo convertir la imagen.');
    }
    return data.buffer.asUint8List();
  }
  void _removeImage() {
    if (_saving) return;
    setState(() {
      _image = null;
      _imageBytes = null;
    });
  }

  Widget _campoImagen() {
    final hasImage = _imageBytes != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Imagen del producto (opcional)',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 9),
        CustomPaint(
          foregroundPainter: const _DashedBorderPainter(color: _teal),
          child: Container(
            width: double.infinity,
            height: 210,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasImage)
                      Container(
                        color: Colors.white,
                        padding: const EdgeInsets.all(12),
                        alignment: Alignment.center,
                        child: Image.memory(
                          _imageBytes!,
                          width: double.infinity,
                          height: double.infinity,
                          fit: BoxFit.contain,
                          alignment: Alignment.center,
                          filterQuality: FilterQuality.high,
                          gaplessPlayback: true,
                        ),
                      )
                  else
                    ColoredBox(
                      color: const Color(0xFFFAFCFC),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.add_photo_alternate_outlined,
                            color: _teal,
                            size: 35,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Agregar imagen',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: _textDark,
                            ),
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            'Añade imágenes en PNG',
                            style: TextStyle(
                              color: _hintGrey,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: _saving ? null : _selectImage,
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  if (hasImage)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Material(
                        color: Colors.white,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: 'Eliminar imagen',
                          onPressed: _saving ? null : _removeImage,
                          icon: const Icon(
                            Icons.delete_outline,
                            color: _red,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 9),
        const Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 17, color: _hintGrey),
            SizedBox(width: 7),
            Text('Formato permitido: PNG', style: TextStyle(color: _hintGrey, fontSize: 12)),
          ],
        ),
      ],
    );
  }

  Widget _campo({
    required String titulo,
    required TextEditingController controller,
    required String hint,
    TextCapitalization capitalization = TextCapitalization.sentences,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    int maxLines = 1,
    Widget? suffixIcon,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 9),
        TextField(
          controller: controller,
          enabled: !_saving,
          maxLines: maxLines,
          textCapitalization: TextCapitalization.sentences,
          keyboardType: keyboardType,
          inputFormatters: [
            PrimeraLetraMayusculaFormatter(),
            ...?inputFormatters,
          ],
          onChanged: (_) => _clearMessages(),
          style: const TextStyle(
            fontSize: 15,
            color: _textDark,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(
              color: _hintGrey,
              fontSize: 14,
            ),
            filled: true,
            fillColor: Colors.white,
            suffixIcon: suffixIcon,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 16,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _borderGrey),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _borderGrey),
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _borderGrey),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(
                color: _teal,
                width: 1.6,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _selectorLista({
    required String titulo,
    required String? textoSeleccionado,
    required String placeholder,
    required bool abierto,
    required VoidCallback onToggle,
    required TextEditingController controller,
    required String hint,
    required List<Map<String, dynamic>> options,
    required String Function(Map<String, dynamic>) nameOf,
    required String Function(Map<String, dynamic>) idOf,
    required String? selectedId,
    required String query,
    required bool exacta,
    required bool creando,
    required Future<void> Function() onCreate,
    required String createLabel,
    required void Function(Map<String, dynamic>) onSelect,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 9),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _saving ? null : onToggle,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 16,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(
                color: abierto ? _teal : _borderGrey,
                width: abierto ? 1.6 : 1,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    textoSeleccionado ?? placeholder,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textoSeleccionado == null
                          ? _hintGrey
                          : _textDark,
                      fontSize: 14,
                    ),
                  ),
                ),
                Icon(
                  abierto
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: abierto ? _teal : _hintGrey,
                ),
              ],
            ),
          ),
        ),
        if (abierto) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFAFCFC),
              border: Border.all(color: _borderGrey),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [               
                TextField(
                  controller: controller,
                  enabled: !_saving && !creando,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: [
                    PrimeraLetraMayusculaFormatter(),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: hint,
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: _teal,
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _borderGrey),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(
                        color: _teal,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
                if (query.isNotEmpty && !exacta) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _saving || creando ? null : onCreate,
                      icon: creando
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: _teal,
                              ),
                            )
                          : const Icon(Icons.add_rounded),
                     label: Text('$createLabel "${_capitalizar(query)}"'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.black,
                        backgroundColor: _teal.withValues(alpha: 0.12),
                        side: const BorderSide(
                          color: _teal,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                if (options.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'No hay registros activos que coincidan.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _hintGrey),
                    ),
                  )
                else
                  ...options.map((item) {
                    final selected = idOf(item) == selectedId;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? _teal : const Color(0xFFE2E8E8),
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: ListTile(
                        dense: true,
                        title: Text(
                          nameOf(item),
                          style: const TextStyle(color: _textDark),
                        ),
                        trailing: selected
                            ? const Icon(
                                Icons.check_circle_rounded,
                                color: _teal,
                              )
                            : const Icon(
                                Icons.chevron_right_rounded,
                                color: _hintGrey,
                              ),
                        onTap: _saving ? null : () => onSelect(item),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _campoCategoria() {
    final query = _newCategoryController.text.trim().toLowerCase();
    final options = _categories.where((item) {
      return item['status_category'] != false &&
          (item['name_category'] ?? '')
              .toString()
              .toLowerCase()
              .contains(query);
    }).toList();
    final exacta = _categories.any(
      (item) =>
          (item['name_category'] ?? '').toString().trim().toLowerCase() ==
              query &&
          query.isNotEmpty &&
          item['status_category'] != false,
    );
    final matches = _categories.where(
      (item) => item['id'] == _selectedCategoryId,
    );
    return _selectorLista(
      titulo: 'Categoría',
      textoSeleccionado: matches.isEmpty
          ? null
          : (matches.first['name_category'] ?? '').toString(),
      placeholder: 'Selecciona una categoría',
      abierto: _categoriaAbierta,
      onToggle: () => setState(
        () => _categoriaAbierta = !_categoriaAbierta,
      ),
      controller: _newCategoryController,
      hint: 'Buscar categoría o crear nueva...',
      options: options,
      nameOf: (item) => (item['name_category'] ?? '').toString(),
      idOf: (item) => item['id'].toString(),
      selectedId: _selectedCategoryId,
      query: query,
      exacta: exacta,
      creando: _creatingCategory,
      onCreate: _createCategory,
      createLabel: 'Crear categoría',
      onSelect: (item) {
        setState(() {
          _selectedCategoryId = item['id'].toString();
          _categoriaAbierta = false;
          _newCategoryController.clear();
        });
        _clearMessages();
      },
    );
  }

  Future<DateTime?> _mostrarCalendario({
    required DateTime fechaInicial,
    required DateTime fechaMinima,
    required DateTime fechaMaxima,
  }) async {
    DateTime normalizar(DateTime d) => DateTime(d.year, d.month, d.day);
    final primera = normalizar(fechaMinima);
    final ultima = normalizar(fechaMaxima);
    var inicial = normalizar(fechaInicial);
    if (inicial.isBefore(primera)) inicial = primera;
    if (inicial.isAfter(ultima)) inicial = ultima;
    DateTime seleccion = inicial;
    return showDialog<DateTime>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 24,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 350,
                child: Theme(
                  data: Theme.of(dialogContext).copyWith(
                    colorScheme: Theme.of(dialogContext).colorScheme.copyWith(
                          primary: _teal,
                          onPrimary: _textDark,
                          surface: Colors.white,
                          onSurface: _textDark,
                        ),
                  ),
                  child: CalendarDatePicker(
                    initialDate: inicial,
                    firstDate: primera,
                    lastDate: ultima,
                    onDateChanged: (date) => seleccion = date,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _cancel,
                        side: const BorderSide(color: _cancel),
                      ),
                      child: const Text('Cancelar'),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: () =>
                          Navigator.of(dialogContext).pop(seleccion),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.black,
                        backgroundColor: _teal.withValues(alpha: 0.12),
                        side: const BorderSide(
                          color: _teal,
                          width: 1.5,
                        ),
                      ),
                      child: const Text('Aceptar'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dateField({
    required String label,
    required DateTime? value,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) {
    String format(DateTime date) =>
        '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: _textDark,
          ),
        ),
        const SizedBox(height: 8),
        InkWell(
          onTap: _saving ? null : onTap,
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              suffixIcon: onClear == null
                  ? const Icon(
                      Icons.calendar_month_outlined,
                      color: _teal,
                    )
                  : IconButton(
                      icon: const Icon(
                        Icons.close,
                        color: _hintGrey,
                      ),
                      onPressed: _saving ? null : onClear,
                    ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _borderGrey),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              value == null ? 'Selecciona una fecha' : format(value),
              style: TextStyle(
                color: value == null ? _hintGrey : _textDark,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ],
    );
  }
  void _cambiarExistenciasSucursal(String branchId, double cambio) {
    if (_saving) return;
    final controller = _stockControllersByBranch.putIfAbsent(
      branchId,
      () => TextEditingController(text: '0'),
    );
    final actual = double.tryParse(
          controller.text.trim().replaceAll(',', '.'),
        ) ??
        0;
    final nuevo = (actual + cambio).clamp(0.0, 999999999.0);
    final texto = nuevo == nuevo.roundToDouble()
        ? nuevo.toInt().toString()
        : nuevo.toStringAsFixed(2).replaceFirst(
              RegExp(r'0+$'),
              '',
            );
    controller.value = TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: texto.length),
    );
    _clearMessages();
  }

  Widget _campoInventario() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Inventario',
          style: TextStyle(
            color: _textDark,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 16),
        if (!_esEmpleado) ...[
          const Text(
            'Sucursales del producto',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: _textDark,
            ),
          ),
          const SizedBox(height: 8),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _saving
                ? null
                : () => setState(
                      () => _sucursalAbierta = !_sucursalAbierta,
                    ),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 14,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _teal,
                  width: 1.5,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _selectedBranchIds.isEmpty
                          ? 'Selecciona una o varias sucursales'
                          : '${_selectedBranchIds.length} sucursal(es) seleccionada(s)',
                      style: const TextStyle(
                        color: _textDark,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Icon(
                    _sucursalAbierta
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: _teal,
                  ),
                ],
              ),
            ),
          ),
          if (_sucursalAbierta)
            Container(
              margin: const EdgeInsets.only(top: 6),
              constraints: const BoxConstraints(maxHeight: 220),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: _teal, width: 1.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: ListView(
                shrinkWrap: true,
                children: _branches.map((branch) {
                  final id = branch['id'].toString();
                  final selected = _selectedBranchIds.contains(id);
                  return ListTile(
                  dense: true,
                  minLeadingWidth: 0,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                  leading: Container(
                    width: 27,
                    height: 27,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? _teal : Colors.white,
                      border: selected
                          ? null
                          : Border.all(
                              color: const Color(0xFFBDBDBD),
                              width: 2.7,
                            ),
                    ),
                    child: selected
                        ? const Icon(
                            Icons.check_rounded,
                            size: 20,
                            color: Colors.white,
                          )
                        : null,
                  ),
                  title: Text(
                    (branch['branch_name'] ?? 'Sucursal').toString(),
                    style: const TextStyle(
                      color: _textDark,
                      fontSize: 15,
                    ),
                  ),
                  onTap: _saving
                      ? null
                      : () {
                          setState(() {
                            if (!selected) {
                              _selectedBranchIds.add(id);
                              _stockControllersByBranch.putIfAbsent(
                                id,
                                () => TextEditingController(text: '0'),
                              );
                            } else if (_selectedBranchIds.length > 1) {
                              _selectedBranchIds.remove(id);
                            }
                          });
                          _clearMessages();
                        },
                );
                }).toList(),
              ),
            ),
        ],
        const SizedBox(height: 16),
        ..._selectedBranchIds.map((id) {
          final branch = _branches.firstWhere(
            (b) => b['id'].toString() == id,
            orElse: () => <String, dynamic>{},
          );
          final branchName = (branch['branch_name'] ?? 'Sucursal').toString();
          final controller = _stockControllersByBranch.putIfAbsent(
            id,
            () => TextEditingController(text: '0'),
          );
          final label = 'Stock inicial - $branchName';
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _campo(
              titulo: label,
              controller: controller,
              hint: 'Ej. 1.5',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                LengthLimitingTextInputFormatter(15),
              ],
              suffixIcon: SizedBox(
                width: 38,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    InkWell(
                      onTap: _saving
                          ? null
                          : () => _cambiarExistenciasSucursal(id, 1),
                      child: const SizedBox(
                        height: 23,
                        width: 36,
                        child: Icon(
                          Icons.keyboard_arrow_up_rounded,
                          color: _teal,
                          size: 21,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: _saving
                          ? null
                          : () => _cambiarExistenciasSucursal(id, -1),
                      child: const SizedBox(
                        height: 23,
                        width: 36,
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: _teal,
                          size: 21,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
        Text(
          'Indica las existencias iniciales de cada sucursal.',
          style: const TextStyle(
            color: _hintGrey,
            fontSize: 12,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 16),
        _dateField(
          label: 'Fecha de entrada',
          value: _entryDate,
          onTap: () async {
            if (_saving) return;
            final date = await _mostrarCalendario(
              fechaInicial: _entryDate,
              fechaMinima: DateTime(2000),
              fechaMaxima: DateTime(2100),
            );
            if (date == null || !mounted) return;
            setState(() {
              _entryDate = date;
              if (_expiryDate != null &&
                  _expiryDate!.isBefore(
                    DateTime(date.year, date.month, date.day),
                  )) {
                _expiryDate = null;
              }
            });
            _clearMessages();
          },
        ),
        const SizedBox(height: 16),
        _dateField(
          label: 'Fecha de caducidad (opcional)',
          value: _expiryDate,
          onTap: () async {
            if (_saving) return;
            final date = await _mostrarCalendario(
              fechaInicial: _expiryDate ?? _entryDate,
              fechaMinima: DateTime(
                _entryDate.year,
                _entryDate.month,
                _entryDate.day,
              ),
              fechaMaxima: DateTime(2100),
            );
            if (date == null || !mounted) return;
            setState(() => _expiryDate = date);
            _clearMessages();
          },
          onClear: _expiryDate == null
              ? null
              : () {
                  setState(() => _expiryDate = null);
                  _clearMessages();
                },
        ),
      ],
    );
  }

Future<bool> _confirmRegistration(String name) async {
  final result = await showDialog<bool>(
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
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: _teal.withValues(alpha: 0.13),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.inventory_2_outlined,
                  color: _teal,
                  size: 34,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Confirmar registro',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _textDark,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Text.rich(
                TextSpan(
                  style: const TextStyle(
                    color: _textDark,
                    fontSize: 15,
                    height: 1.5,
                  ),
                  children: [
                    const TextSpan(
                      text: '¿Estás seguro de que deseas registrar el producto ',
                    ),
                    TextSpan(
                      text: '"$name"',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const TextSpan(text: '?'),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 26),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          Navigator.of(dialogContext).pop(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _cancel,
                        side: const BorderSide(color: _cancel),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          Navigator.of(dialogContext).pop(true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.black,
                        backgroundColor: _teal.withValues(alpha: 0.12),
                        side: const BorderSide(
                          color: _teal,
                          width: 1.5,
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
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

  return result == true;
}


  Future<void> _saveProduct() async {
    if (_saving) return;
    final name = _capitalizar(_nameController.text);
    final barcode = _barcodeController.text.trim();
    final description = _capitalizar(_descriptionController.text);
    if (name.isEmpty) {
      _showError('Ingresa el nombre del producto.');
      return;
    }
    if (barcode.isEmpty) {
      _showError('Ingresa el código de barras.');
      return;
    }
    if (_selectedCategoryId == null ||
        !_categories.any((c) => c['id'] == _selectedCategoryId)) {
      _showError('Selecciona una categoría válida.');
      return;
    }
    if (_saleTypes.isEmpty) {
      _showError('Selecciona al menos una forma de venta.');
      return;
    }
    for (final item in _saleTypes) {
      final id = item['id_type'].toString();
      final price = double.tryParse(
        (_priceControllers[id]?.text ?? '')
            .trim()
            .replaceAll(',', '')
            .replaceAll(' ', ''),
      );
      if (price == null || !price.isFinite || price < 0) {
        _showError('Ingresa un precio válido para "${item['name_type']}".');
        return;
      }
      if (_puedeModificarPrecios) {
        item['price'] = price;
      }
      final ups = double.tryParse(
        (_unitsControllers[id]?.text ?? '')
            .trim()
            .replaceAll(',', '.'),
      );
      if (ups == null || !ups.isFinite || ups <= 0) {
        _showError(
          'Las unidades por venta de "${item['name_type']}" deben ser mayores a 0.',
        );
        return;
      }
      item['units_per_sale'] = ups;
    }
    if (!_saleTypes.any((item) => item['status'] == true)) {
      _showError('Activa al menos una forma de venta.');
      return;
    }
    if (_selectedBranchIds.isEmpty ||
        _selectedBranchIds.any(
          (id) => !_branches.any((b) => b['id'].toString() == id),
        )) {
      _showError('Selecciona al menos una sucursal válida.');
      return;
    }
    final role = (Session.user?.roleUser ?? '').trim().toLowerCase();
    if (role != 'administrador' &&
        role != 'supervisor' &&
        role != 'empleado') {
      _showError('No tienes permisos para registrar productos.');
      return;
    }
    final stocksByBranch = <String, double>{};
    for (final id in _selectedBranchIds) {
      final value = double.tryParse(
        (_stockControllersByBranch[id]?.text ?? '0')
            .trim()
            .replaceAll(',', '.'),
      );
      if (value == null || !value.isFinite || value < 0) {
        final branch = _branches.firstWhere(
          (b) => b['id'].toString() == id,
          orElse: () => <String, dynamic>{},
        );
        final branchName =
            (branch['branch_name'] ?? 'sucursal').toString();
        _showError('Ingresa un stock válido para $branchName.');
        return;
      }
      stocksByBranch[id] = value;
    }
    if (_expiryDate != null &&
        _expiryDate!.isBefore(
          DateTime(
            _entryDate.year,
            _entryDate.month,
            _entryDate.day,
          ),
        )) {
      _showError(
        'La fecha de caducidad no puede ser anterior a la fecha de entrada.',
      );
      return;
    }
    final duplicado = await _buscarDuplicado(
      name: name,
      description: description,
      barcode: barcode,
      branchIds: _selectedBranchIds,
    );
    if (duplicado != null) {
      _showError(duplicado);
      return;
    }
    if (!mounted) return;
    final confirmed = await _confirmRegistration(name);
    if (!confirmed || !mounted) return;
    setState(() {
      _saving = true;
      _errorMessage = null;
      _successMessage = null;
    });
    try {
      String imageUrl = '';
      if (_image != null && _imageBytes != null) {
        imageUrl = await _productService.prepareImage(
          _image!,
          imageBytes: _imageBytes,
        );
      }
      final primeraModalidad = _saleTypes.firstWhere(
        (item) => item['status'] == true,
      );
      final productRef = _db.collection('products').doc();
      final batch = _db.batch();
      batch.set(productRef, {
        'name_product': name,
        'barcode': barcode,
        'description_product': description,
        'id_categories': _selectedCategoryId,
        'prince': primeraModalidad['price'],
        'typeProduct': primeraModalidad['name_type'],
        'sale_types': _saleTypes.map((item) {
          return <String, dynamic>{
            'id_type': item['id_type'],
            'name_type': item['name_type'],
            'price': item['price'],
            'allows_decimal': true,
            'status': item['status'] != false,
            'units_per_sale': item['units_per_sale'] ?? 1,
            if (item['promotion'] is Map) 'promotion': item['promotion'],
          };
        }).toList(),
        'image_url': imageUrl,
        'status_product': true,
        'created_at': FieldValue.serverTimestamp(),
      });
      for (final entry in stocksByBranch.entries) {
        final inventoryRef = _db.collection('inventory').doc();
        batch.set(inventoryRef, {
          'id_products': productRef.id,
          'id_branches': entry.key,
          'stock': entry.value,
          'entry_date': Timestamp.fromDate(
            DateTime(
              _entryDate.year,
              _entryDate.month,
              _entryDate.day,
            ),
          ),
          'expiry_date': _expiryDate == null
              ? null
              : Timestamp.fromDate(
                  DateTime(
                    _expiryDate!.year,
                    _expiryDate!.month,
                    _expiryDate!.day,
                  ),
                ),
          'inventory_status': true,
          'created_at': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      Navigator.of(context).pop(true);
    } catch (e, stackTrace) {
      debugPrint('Error al registrar producto: $e');
      debugPrint('$stackTrace');
      if (!mounted) return;
      _showError(
        'No se pudo registrar el producto. Verifica Firebase y Storage.',
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }
   void _showMessage(
    String message, {
    required bool success,
    bool autoHide = true,
  }) {
    if (!mounted) return;
    _messageTimer?.cancel();
    setState(() {
      _errorMessage = success ? null : message;
      _successMessage = success ? message : null;
    });
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
    if (!autoHide) return;
    _messageTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _errorMessage = null;
        _successMessage = null;
      });
    });
  }
  void _showError(String message) => _showMessage(message, success: false);
  void _showSuccess(String message, {bool autoHide = true}) =>
      _showMessage(message, success: true, autoHide: autoHide);
  void _clearMessages() {
    if (_errorMessage == null && _successMessage == null) return;
    _messageTimer?.cancel();
    setState(() {
      _errorMessage = null;
      _successMessage = null;
    });
  }

  Widget _messages() {
    final message = _errorMessage ?? _successMessage;
    if (message == null) return const SizedBox.shrink();
    final success = _successMessage != null;
    final color = success ? const Color(0xFF188038) : const Color(0xFFD11A1A);
    final background =
        success ? const Color(0xFFE8F5E9) : const Color(0xFFFDECEC);
    final outline =
        success ? const Color(0xFFA5D6A7) : const Color(0xFFFFAAA5);
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: outline, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              success
                  ? Icons.check_circle_outline_rounded
                  : Icons.error_outline_rounded,
              color: color,
              size: 24,
            ),
            const SizedBox(width: 16),
            Flexible(
              child: Text(
                message,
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
  Widget _botonVolver() {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: _saving ? null : () => Navigator.of(context).pop(),
        style: TextButton.styleFrom(
          foregroundColor: _teal,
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
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _formularioCampos() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _campo(
          titulo: 'Nombre del producto',
          controller: _nameController,
          hint: 'Ej. Café de olla',
          capitalization: TextCapitalization.words,
        ),
        const SizedBox(height: 20),
        _campo(
          titulo: 'Código de barras',
          controller: _barcodeController,
          hint: 'Escanea o escribe el código',
          capitalization: TextCapitalization.none,
        ),
        const SizedBox(height: 20),
        _campo(
          titulo: 'Descripción',
          controller: _descriptionController,
          hint: 'Descripción del producto',
          maxLines: 3,
        ),
        const SizedBox(height: 20),
        _campoCategoria(),
        const SizedBox(height: 25),
        _campoModalidades(),
        const SizedBox(height: 25),
        _campoImagen(),
        const SizedBox(height: 24),
        _campoInventario(),
      ],
    );
  }

  Widget _formularioDesktop() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _campo(
                titulo: 'Nombre del producto',
                controller: _nameController,
                hint: 'Ej. Café de olla',
                capitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 25),
              _campo(
                titulo: 'Código de barras',
                controller: _barcodeController,
                hint: 'Escanea o escribe el código',
                capitalization: TextCapitalization.none,
              ),
              const SizedBox(height: 25),
              _campo(
                titulo: 'Descripción',
                controller: _descriptionController,
                hint: 'Descripción del producto',
                maxLines: 3,
              ),
              const SizedBox(height: 25),
              _campoCategoria(),
              const SizedBox(height: 25),
              _campoModalidades(),
            ],
          ),
        ),
        const SizedBox(width: 48),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _campoImagen(),
              const SizedBox(height: 24),
              _campoInventario(),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isMobile = width < 700;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 20 : 40,
            vertical: 24,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _messages(),
                  _botonVolver(),
                  const SizedBox(height: 12),
                  Text(
                    'Registrar producto',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: isMobile ? 25 : 32,
                      fontWeight: FontWeight.w600,
                      color: _textDark,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Completa los datos del nuevo producto',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Color(0xFF8A8A8A),
                    ),
                  ),
                  const SizedBox(height: 34),
                  if (_loadingOptions)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 20),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: _teal,
                        ),
                      ),
                    )
                  else if (isMobile)
                    _formularioCampos()
                  else
                    _formularioDesktop(),
                  const SizedBox(height: 36),
                  Center(
                    child: SizedBox(
                      width: isMobile ? double.infinity : 420,
                      height: 52,
                      child: PrimaryButton(
                        text: _saving
                            ? 'Registrando...'
                            : 'Registrar producto',
                        onPressed: _saving || _loadingOptions
                            ? null
                            : _saveProduct,
                      ),
                    ),
                  ),
                  if (_saving) ...[
                    const SizedBox(height: 16),
                    const Center(
                      child: Column(
                        children: [
                          CircularProgressIndicator(color: _green),
                          SizedBox(height: 10),
                          Text(
                            'Guardando producto, espera un momento...',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
class _DashedBorderPainter extends CustomPainter {
  final Color color;
  const _DashedBorderPainter({required this.color});
  @override
  void paint(Canvas canvas, Size size) {
    const radius = 12.0;
    const dashWidth = 7.0;
    const dashSpace = 5.0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            0.75,
            0.75,
            size.width - 1.5,
            size.height - 1.5,
          ),
          const Radius.circular(radius),
        ),
      );
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final end = (distance + dashWidth).clamp(
          0.0,
          metric.length,
        );
        canvas.drawPath(
          metric.extractPath(distance, end),
          paint,
        );
        distance += dashWidth + dashSpace;
      }
    }
  }
  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
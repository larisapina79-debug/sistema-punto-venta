import '../../widgets/app_header.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show NetworkAssetBundle;
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

const Color _accent = Color.fromARGB(255, 99, 183, 196);
const PdfColor _ink = PdfColors.black;

const String _storeSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
    '<path fill="#2B2F33" d="M20 4H4v2h16V4zm1 10v-2l-1-5H4l-1 5v2h1v6h10v-6h4v6h2v-6h1zm-9 4H6v-4h6v4z"/>'
    '</svg>';
const double _ticketWidth = 80 * PdfPageFormat.mm;
final PdfPageFormat _ticketFormat = PdfPageFormat(
  _ticketWidth,
  double.infinity,
  marginAll: 0,
);
class SaleTicket {
  static Future<_TicketData> _load(
    String saleId,
    Map<String, dynamic>? sale,
  ) async {
    final db = FirebaseFirestore.instance;
    var saleData = sale ?? <String, dynamic>{};
    if (saleData.isEmpty) {
      final doc = await db.collection('sales').doc(saleId).get();
      saleData = doc.data() ?? <String, dynamic>{};
    }
    if (saleData.isEmpty) {
      throw Exception('Venta no encontrada');
    }
    final branchId = _refId(saleData['id_branch']);
    var branch = <String, dynamic>{};
    if (branchId.isNotEmpty) {
      final doc = await db.collection('branches').doc(branchId).get();
      branch = doc.data() ?? <String, dynamic>{};
    }
    final methods = await db.collection('payment_methods').get();
    final names = {
      for (final doc in methods.docs)
        doc.id: _text(doc.data()['payment_methods_name'])
    };
    return _TicketData.from(saleData, branch, names, saleId);
  }

  static Future<void> show(
    BuildContext context, {
    required String saleId,
    Map<String, dynamic>? sale,
  }) async {
    _TicketData? data;
    try {
      data = await _load(saleId, sale);
    } catch (error) {
      debugPrint('Error consultando datos del ticket de venta: $error');
    }
    if (!context.mounted) return;
    if (data == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo generar el ticket.'),
        ),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _TicketViewerScreen(data: data!),
      ),
    );
  }

  static Future<void> printNow(
    BuildContext context, {
    required String saleId,
    Map<String, dynamic>? sale,
  }) async {
    try {
      final data = await _load(saleId, sale);
      final bytes = await _buildPdf(data);

      await Printing.layoutPdf(
        name: data.fileName,
        format: _ticketFormat,
        dynamicLayout: false,
        usePrinterSettings: false,
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      debugPrint('Error al imprimir: $error');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo imprimir el ticket.'),
          ),
        );
      }
    }
  }
}

String _text(dynamic value) => (value ?? '').toString().trim();

String _refId(dynamic value) {
  if (value == null) return '';
  if (value is DocumentReference) {
    return value.id;
  }
  if (value is Map) {
    return _refId(
      value['id'] ?? value['id_branch'] ?? value['id_sucursal'],
    );
  }
  final text = _text(value);
  if (text.contains('/')) {
    return text.split('/').last;
  }
  return text;
}

double _num(dynamic value) {
  if (value is num) return value.toDouble();
  final parsed = double.tryParse(
    _text(value).replaceAll(',', ''),
  );
  return parsed ?? 0;
}

String _money(num value) {
  final fixed = value.abs().toStringAsFixed(2);
  final parts = fixed.split('.');
  final integer = parts[0];
  final formattedInteger = integer.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final sign = value < 0 ? '-' : '';
  return '$sign\$$formattedInteger.${parts[1]}';
}

String _qty(dynamic value) {
  final d = _num(value);
  return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
}

DateTime? _date(dynamic value) {
  DateTime? date;
  if (value is Timestamp) {
    date = value.toDate();
  } else if (value is DateTime) {
    date = value;
  } else if (value is String) {
    date = DateTime.tryParse(value);
  }
  if (date == null) return null;
  return date.toUtc().subtract(const Duration(hours: 6));
}

String _two(int n) => n.toString().padLeft(2, '0');
String _fmtDate(DateTime? d) {
  return d == null ? '—' : '${_two(d.day)}/${_two(d.month)}/${d.year}';
}

String _fmtTime(DateTime d) {
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final suffix = d.hour < 12 ? 'a.m.' : 'p.m.';
  return '$hour:${_two(d.minute)} $suffix';
}

String _paymentName(dynamic value) {
  if (value == null) return '';
  if (value is Map) {
    return _text(
      value['payment_methods_name'] ??
          value['payment_method_name'] ??
          value['method_name'] ??
          value['name'] ??
          value['nombre'] ??
          value['payment_method'],
    );
  }
  return _text(value);
}

class _TicketLine {
  final String name;
  final String detail;
  final String total;
  const _TicketLine({
    required this.name,
    required this.detail,
    required this.total,
  });
}

class _TicketAmount {
  final String label;
  final String value;
  final bool big;
  final String tone;
  const _TicketAmount(
    this.label,
    this.value, {
    this.big = false,
    this.tone = 'normal',
  });
}

class _TicketData {
  final String branchName;
  final String branchLogo;
  final String branchPhone;
  final String fileName;
  final List<MapEntry<String, String>> rows;
  final List<_TicketLine> lines;
  final List<_TicketAmount> amounts;
  final List<MapEntry<String, String>> paymentRows;
  final String footer;
  final String observations;
  const _TicketData({
    required this.branchName,
    required this.branchLogo,
    required this.branchPhone,
    required this.fileName,
    required this.rows,
    required this.lines,
    required this.amounts,
    required this.paymentRows,
    required this.footer,
    required this.observations,
  });

  factory _TicketData.from(Map<String, dynamic> sale, Map<String, dynamic> branch,
      Map<String, String> names, String saleId) {
    final branchName = _text(branch['branch_name']).isEmpty ? 'Sucursal' : _text(branch['branch_name']);
    final lines = <_TicketLine>[];
    final products = sale['products'];
    if (products is List) {
      for (final raw in products.whereType<Map>()) {
        final p = Map<String, dynamic>.from(raw);
        final quantity = _num(p['quantity_product']);
        final price = _num(p['unitPrince_product'] ?? p['unitPrice_product']);
        final subtotal = _num(p['total_detailSale'] ?? p['total_detail_sale']);
        final name = _text(p['name_product']);
        final type = _text(p['name_type']);
        lines.add(_TicketLine(
          name: name.isEmpty ? 'Producto' : name,
          detail: '${_qty(quantity)}${type.isEmpty ? '' : ' $type'} x ${_money(price)}',
          total: _money(subtotal > 0 ? subtotal : quantity * price),
        ));
      }
    }
    final paymentRows = <MapEntry<String, String>>[];
    final rawPayments = sale['payment_method'];
    if (rawPayments is List) {
      final descriptions = <String>[];
      for (final raw in rawPayments.whereType<Map>()) {
        final p = Map<String, dynamic>.from(raw);
        final id = _refId(p['id_payment_methods']);
        final name = names[id] ?? _paymentName(p);
        descriptions.add('${name.isEmpty ? 'Forma de pago' : name} ${_money(_num(p['amount']))}');
      }
      if (descriptions.isNotEmpty) {
        paymentRows.add(MapEntry('PAGO DE VENTA',
          'Importe: ${_money(_num(sale['total_sale']))}\nForma de pago:\n${descriptions.join('\n')}'));
      }
    }
    final amounts = <_TicketAmount>[
      _TicketAmount('TOTAL', _money(_num(sale['total_sale'])), big: true),
      if (sale.containsKey('cash_received'))
        _TicketAmount('EFECTIVO RECIBIDO', _money(_num(sale['cash_received']))),
      if (sale.containsKey('change'))
        _TicketAmount('CAMBIO', _money(_num(sale['change'])), big: true, tone: 'green'),
    ];
    final saleDate = _date(sale['sale_data']) ?? DateTime.now();
    return _TicketData(
      branchName: branchName,
      branchLogo: _text(branch['branch_logo']),
      branchPhone: _text(branch['phone_number']),
      fileName: 'ticket_venta_$saleId.pdf',
      rows: [
        MapEntry('Fecha:', _fmtDate(saleDate)),
        MapEntry('Hora:', _fmtTime(saleDate)),
      ],
      lines: lines,
      amounts: amounts,
      paymentRows: paymentRows,
      footer: '¡Gracias por tu preferencia!',
      observations: '',
    );
  }
}

Future<pw.ImageProvider?> _loadLogo(String logo) async {
  final value = logo.trim();
  if (value.isEmpty) return null;
  try {
    Uint8List bytes;
    if (value.startsWith('data:image')) {
      bytes = base64Decode(value.split(',').last);
    } else {
      final data = await NetworkAssetBundle(Uri.parse(value)).load(value);
      bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return pw.MemoryImage(bytes);
    var work = decoded;
    if (work.width > 480) work = img.copyResize(work, width: 480);
    final gray = img.adjustColor(img.grayscale(work), contrast: 1.4);
    return pw.MemoryImage(Uint8List.fromList(img.encodePng(gray)));
  } catch (error) {
    debugPrint('Error cargando imagen de sucursal: $error');
    return null;
  }
}

Future<Uint8List> _buildPdf(_TicketData data) async {
  final base = pw.Font.helvetica();
  final bold = pw.Font.helveticaBold();
  final logo = await _loadLogo(data.branchLogo);
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(
      base: base,
      bold: bold,
    ),
  );
  pw.Widget line() => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 7),
        child: pw.Divider(
          thickness: 0.6,
          color: _ink,
        ),
      );
  pw.Widget infoRow(String label, String value) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 4),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 5,
              child: pw.Text(
                label,
                style: pw.TextStyle(
                  font: bold,
                  fontSize: 9,
                  color: _ink,
                ),
              ),
            ),
            pw.SizedBox(width: 5),
            pw.Expanded(
              flex: 5,
              child: pw.Text(
                value,
                textAlign: pw.TextAlign.right,
                style: const pw.TextStyle(
                  fontSize: 9,
                  color: _ink,
                ),
              ),
            ),
          ],
        ),
      );

  pw.Widget totalRow(
    String label,
    String value, {
    double size = 10,
    String tone = 'normal',
  }) {
    final color = _ink;
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              label,
              style: pw.TextStyle(
                font: bold,
                fontSize: size,
                color: color,
              ),
            ),
          ),
          pw.Text(
            value,
            style: pw.TextStyle(
              font: bold,
              fontSize: size,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget paymentRow(String label, String value) {
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(bottom: 7),
      padding: const pw.EdgeInsets.all(7),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(
          color: _ink,
          width: 0.6,
        ),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(
              font: bold,
              fontSize: 9,
              color: _ink,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            value,
            style: const pw.TextStyle(
              fontSize: 9,
              lineSpacing: 2,
              color: _ink,
            ),
          ),
        ],
      ),
    );
  }

  doc.addPage(
    pw.Page(
      pageFormat: _ticketFormat,
      margin: const pw.EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 14,
      ),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Center(
            child: logo != null
                ? pw.SizedBox(
                    width: 120,
                    height: 56,
                    child: pw.Image(
                      logo,
                      fit: pw.BoxFit.contain,
                    ),
                  )
                : pw.SizedBox(
                    width: 30,
                    height: 30,
                    child: pw.SvgImage(svg: _storeSvg),
                  ),
          ),
          pw.SizedBox(height: 7),
          pw.Text(
            data.branchName.toUpperCase(),
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              font: bold,
              fontSize: 13,
              color: _ink,
            ),
          ),
          if (data.branchPhone.isNotEmpty) ...[
            pw.SizedBox(height: 4),
            pw.Text(
              'Tel. ${data.branchPhone}',
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(
                fontSize: 9,
                color: _ink,
              ),
            ),
          ],
          pw.SizedBox(height: 6),
          pw.Text(
            'TICKET DE VENTA',
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(
              fontSize: 9,
              color: _ink,
            ),
          ),
          line(),
          for (final row in data.rows) infoRow(row.key, row.value),
          line(),
          pw.Text(
            'PRODUCTOS',
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              font: bold,
              fontSize: 9,
              color: _ink,
            ),
          ),
          pw.SizedBox(height: 4),
          if (data.lines.isEmpty)
            pw.Text(
              'Sin productos',
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(
                fontSize: 8,
                color: _ink,
              ),
            ),
          for (final item in data.lines)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    item.name,
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 9,
                      color: _ink,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Row(
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          item.detail,
                          style: const pw.TextStyle(
                            fontSize: 9,
                            color: _ink,
                          ),
                        ),
                      ),
                      pw.Text(
                        item.total,
                        style: pw.TextStyle(
                          font: bold,
                          fontSize: 9,
                          color: _ink,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          line(),
          if (data.paymentRows.isNotEmpty) ...[
            pw.Text(
              'FORMAS DE PAGO',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                font: bold,
                fontSize: 9,
                color: _ink,
              ),
            ),
            pw.SizedBox(height: 6),
            for (final payment in data.paymentRows)
              paymentRow(payment.key, payment.value),
            line(),
          ],
          for (final amount in data.amounts)
            totalRow(
              amount.label,
              amount.value,
              size: amount.big ? 12 : 10,
              tone: amount.tone,
            ),
          if (data.observations.isNotEmpty) ...[
            line(),
            pw.Text(
              'Observaciones:',
              style: pw.TextStyle(
                font: bold,
                fontSize: 8,
                color: _ink,
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              data.observations,
              style: const pw.TextStyle(fontSize: 8, color: _ink),
            ),
          ],
          line(),
          pw.Text(
            data.footer,
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(
              fontSize: 8,
              color: _ink,
            ),
          ),
          pw.SizedBox(height: 30),
        ],
      ),
    ),
  );
  return doc.save();
}

class _TicketViewerScreen extends StatelessWidget {
  const _TicketViewerScreen({required this.data});
  final _TicketData data;

  @override
  Widget build(BuildContext context) {
    const dark = Color(0xFF28292C);
    return Scaffold(
      backgroundColor: dark,
      appBar: AppBar(
        backgroundColor: dark,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          data.fileName,
          style: const TextStyle(fontSize: 17, color: Colors.white),
        ),
      ),
      body: PdfPreview(
        build: (_) => _buildPdf(data),
        initialPageFormat: _ticketFormat,
        pdfFileName: data.fileName,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        allowSharing: false,
        allowPrinting: true,
        maxPageWidth: 380,
        previewPageMargin: const EdgeInsets.all(16),
        scrollViewDecoration: const BoxDecoration(color: dark),
        loadingWidget: const CircularProgressIndicator(color: _accent),
      ),
    );
  }
}

class TicketSaleScreen extends StatelessWidget {
  final String saleId;
  const TicketSaleScreen({
    super.key,
    required this.saleId,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const AppHeader(currentRoute: '/ventas'),
        body: Center(
          child: OutlinedButton.icon(
            onPressed: () => SaleTicket.printNow(
              context,
              saleId: saleId,
            ),
            icon: const Icon(Icons.print_outlined),
            label: const Text('Imprimir ticket'),
          ),
        ),
      );
}
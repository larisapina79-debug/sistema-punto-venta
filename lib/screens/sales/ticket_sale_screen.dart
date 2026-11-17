import '../../widgets/app_header.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

const Color _accent = Color.fromARGB(255, 99, 183, 196);
const Color _borderGrey = Color(0xFFE0E0E0);
const Color _ink = Color(0xFF2B2F33);
const Color _cancel = Color(0xFFFF5722);
const Color _paidGreen = Color(0xFF2E7D32);
const String _storeSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
    '<path fill="#2B2F33" d="M20 4H4v2h16V4zm1 10v-2l-1-5H4l-1 5v2h1v6h10v-6h4v6h2v-6h1zm-9 4H6v-4h6v4z"/>'
    '</svg>';

class SaleTicket {
  static Future<void> show(
    BuildContext context, {
    required String saleId,
    Map<String, dynamic>? sale,
  }) async {
    _TicketData? data;
    try {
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
      data = _TicketData.from(saleData, branch, names, saleId);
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
    await showDialog<void>(
      context: context,
      builder: (_) => _TicketDialog(data: data!),
    );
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
    if (value.startsWith('data:image')) {
      return pw.MemoryImage(
        base64Decode(value.split(',').last),
      );
    }
    return await networkImage(value);
  } catch (error) {
    debugPrint('Error cargando imagen de sucursal: $error');
    return null;
  }
}

Future<Uint8List> _buildPdf(_TicketData data) async {
  pw.Font base;
  pw.Font bold;
  try {
    base = await PdfGoogleFonts.nunitoRegular();
    bold = await PdfGoogleFonts.nunitoBold();
  } catch (_) {
    base = pw.Font.helvetica();
    bold = pw.Font.helveticaBold();
  }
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
          color: PdfColors.grey500,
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
                  fontSize: 8,
                  color: PdfColors.grey800,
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
                  fontSize: 8,
                  color: PdfColors.black,
                ),
              ),
            ),
          ],
        ),
      );
  pw.Widget totalRow(
    String label,
    String value, {
    double size = 9,
    String tone = 'normal',
  }) {
    final color = tone == 'green'
        ? PdfColors.green700
        : tone == 'red'
            ? PdfColors.red700
            : PdfColors.grey900;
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
          color: PdfColors.grey400,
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
              fontSize: 8,
              color: PdfColors.grey900,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            value,
            style: const pw.TextStyle(
              fontSize: 8,
              lineSpacing: 2,
              color: PdfColors.grey800,
            ),
          ),
        ],
      ),
    );
  }
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.roll80,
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
            ),
          ),
          if (data.branchPhone.isNotEmpty) ...[
            pw.SizedBox(height: 4),
            pw.Text(
              'Tel. ${data.branchPhone}',
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(
                fontSize: 9,
                color: PdfColors.grey800,
              ),
            ),
          ],
          pw.SizedBox(height: 6),
          pw.Text(
            'TICKET DE VENTA',
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(
              fontSize: 9,
              color: PdfColors.grey700,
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
            ),
          ),
          pw.SizedBox(height: 4),
          if (data.lines.isEmpty)
            pw.Text(
              'Sin productos',
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(
                fontSize: 8,
                color: PdfColors.grey700,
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
                      fontSize: 8,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Row(
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          item.detail,
                          style: const pw.TextStyle(
                            fontSize: 8,
                            color: PdfColors.grey800,
                          ),
                        ),
                      ),
                      pw.Text(
                        item.total,
                        style: pw.TextStyle(
                          font: bold,
                          fontSize: 8,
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
              size: amount.big ? 10 : 9,
              tone: amount.tone,
            ),
          if (data.observations.isNotEmpty) ...[
            line(),
            pw.Text(
              'Observaciones:',
              style: pw.TextStyle(
                font: bold,
                fontSize: 8,
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              data.observations,
              style: const pw.TextStyle(fontSize: 8),
            ),
          ],
          line(),
          pw.Text(
            data.footer,
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(
              fontSize: 8,
              color: PdfColors.grey700,
            ),
          ),
          pw.SizedBox(height: 5),
        ],
      ),
    ),
  );
  return doc.save();
}

class _TicketDialog extends StatefulWidget {
  const _TicketDialog({required this.data});
  final _TicketData data;
  @override
  State<_TicketDialog> createState() => _TicketDialogState();
}

class _TicketDialogState extends State<_TicketDialog> {
  bool _busy = false;
  Future<void> _printTicket() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await _buildPdf(widget.data);
      await Printing.layoutPdf(
        name: widget.data.fileName,
        format: PdfPageFormat.roll80,
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      debugPrint('Error con el PDF del ticket de venta: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo generar el ticket.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Widget _logo() {
    const fallback = Icon(
      Icons.storefront_outlined,
      size: 32,
      color: _ink,
    );
    final value = widget.data.branchLogo.trim();
    if (value.isEmpty) return fallback;
    if (value.startsWith('data:image')) {
      try {
        return SizedBox(
          width: 120,
          height: 64,
          child: Image.memory(
            base64Decode(value.split(',').last),
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      } catch (_) {
        return fallback;
      }
    }
    return SizedBox(
      width: 120,
      height: 64,
      child: Image.network(
        value,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }

  Widget _divider() => const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Divider(
          height: 1,
          thickness: 1,
          color: Color(0xFF9E9E9E),
        ),
      );

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Text(
              value,
              textAlign: TextAlign.right,
              softWrap: true,
              style: const TextStyle(
                fontSize: 13,
                color: _ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _totalRow(
    String label,
    String value, {
    double size = 14,
    String tone = 'normal',
  }) {
    final color = tone == 'green'
        ? _paidGreen
        : tone == 'red'
            ? _cancel
            : _ink;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: size,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _paymentCard(String label, String value) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF7FAFB),
        border: Border.all(
          color: _borderGrey,
        ),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              height: 1.4,
              color: _ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ticket() {
    final data = widget.data;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _borderGrey),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        children: [
          _logo(),
          const SizedBox(height: 10),
          Text(
            data.branchName.toUpperCase(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
          if (data.branchPhone.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Tel. ${data.branchPhone}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                color: _ink,
              ),
            ),
          ],
          const SizedBox(height: 8),
          const Text(
            'Ticket de venta',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: _ink,
            ),
          ),
          _divider(),
          for (final row in data.rows) _infoRow(row.key, row.value),
          _divider(),
          const Text(
            'PRODUCTOS',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
          const SizedBox(height: 8),
          if (data.lines.isEmpty)
            const Text(
              'Sin productos',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: _ink,
              ),
            ),
          for (final item in data.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.detail,
                          style: const TextStyle(
                            fontSize: 13,
                            color: _ink,
                          ),
                        ),
                      ),
                      Text(
                        item.total,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _ink,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          _divider(),
          if (data.paymentRows.isNotEmpty) ...[
            const Text(
              'FORMAS DE PAGO',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: _ink,
              ),
            ),
            const SizedBox(height: 9),
            for (final payment in data.paymentRows)
              _paymentCard(payment.key, payment.value),
            _divider(),
          ],
          for (final amount in data.amounts)
            _totalRow(
              amount.label,
              amount.value,
              size: amount.big ? 16 : 14,
              tone: amount.tone,
            ),
          if (data.observations.isNotEmpty) ...[
            _divider(),
            Align(
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Observaciones: ',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextSpan(text: data.observations),
                  ],
                ),
                style: const TextStyle(
                  fontSize: 13,
                  color: _ink,
                ),
              ),
            ),
          ],
          _divider(),
          Text(
            data.footer,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 19),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.black,
          backgroundColor: _accent.withValues(alpha: 0.12),
          side: const BorderSide(
            color: _accent,
            width: 1.5,
          ),
          padding: const EdgeInsets.symmetric(vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 24,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: _ticket(),
                ),
              ),
              const SizedBox(height: 14),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: LinearProgressIndicator(
                    color: _accent,
                    backgroundColor: Color(0xFFE0F4F7),
                    minHeight: 3,
                  ),
                ),
              _actionButton(
                icon: Icons.print_outlined,
                label: 'Imprimir ticket',
                onPressed: _busy ? null : _printTicket,
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _cancel,
                    backgroundColor: Colors.white,
                    side: const BorderSide(
                      color: _cancel,
                      width: 1.2,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 13,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Cerrar',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TicketSaleScreen extends StatelessWidget {
  final String saleId;
  const TicketSaleScreen({super.key, required this.saleId});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const AppHeader(currentRoute: '/ventas'),
    body: Center(child: OutlinedButton.icon(
      onPressed: () => SaleTicket.show(context, saleId: saleId),
      icon: const Icon(Icons.receipt_long_outlined),
      label: const Text('Ver ticket de venta'),
    )),
  );
}
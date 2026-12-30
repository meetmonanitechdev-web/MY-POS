import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/mock_data.dart';
import '../qr/qr_encoder.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/app_toast.dart';
import 'escpos_builder.dart';
import 'qr_image_picker.dart';

/// Bluetooth printer descriptor returned by Android native channel.
class BluetoothPrinterDevice {
  const BluetoothPrinterDevice({
    required this.name,
    required this.address,
    this.isPrinter = false,
    this.paired = true,
    this.transport = 'classic',
  });
  final String name;
  final String address;
  final bool isPrinter;
  final bool paired;
  final String transport;
}

/// Live Android Bluetooth & USB printer detection diagnostics.
class PrinterDiagnostics {
  const PrinterDiagnostics({
    this.bluetoothSupported = false,
    this.bluetoothEnabled = false,
    this.btConnectGranted = true,
    this.btScanGranted = true,
    this.pairedCount = 0,
    this.pairedPrinterCount = 0,
    this.usbHostSupported = true,
    this.usbCount = 0,
    this.usbPrinterCount = 0,
    this.usbSummary = '',
  });

  final bool bluetoothSupported;
  final bool bluetoothEnabled;
  final bool btConnectGranted;
  final bool btScanGranted;
  final int pairedCount;
  final int pairedPrinterCount;
  final bool usbHostSupported;
  final int usbCount;
  final int usbPrinterCount;
  final String usbSummary;
}

/// Attached USB Type-C / OTG printer descriptor returned by Android UsbManager.
class UsbPrinterDevice {
  const UsbPrinterDevice({
    required this.deviceName,
    required this.productName,
    required this.vendorId,
    required this.productId,
    this.isPrinter = true,
  });
  final String deviceName;
  final String productName;
  final int vendorId;
  final int productId;
  final bool isPrinter;
}

/// Restaurant bill & KOT print driver supporting Silent USB-C/Bluetooth/LAN ESC/POS, PC spooler, preview, and opt-in OS PDF dialog.
class ReceiptPrinter {
  static const MethodChannel _channel = MethodChannel('com.liverestro/printer');

  static BluetoothPrinterDevice _parseBtMap(Map<dynamic, dynamic> m) =>
      BluetoothPrinterDevice(
        name: (m['name'] ?? 'Bluetooth Printer').toString(),
        address: (m['address'] ?? '').toString(),
        isPrinter: m['isPrinter'] == true,
        paired: m['paired'] != false,
        transport: (m['transport'] ?? 'classic').toString(),
      );

  static Future<PrinterDiagnostics> getPrinterDiagnostics() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const PrinterDiagnostics();
    }
    try {
      final m = await _channel.invokeMethod<Map<dynamic, dynamic>>('getPrinterDiagnostics');
      if (m == null) return const PrinterDiagnostics();
      return PrinterDiagnostics(
        bluetoothSupported: m['bluetoothSupported'] == true,
        bluetoothEnabled: m['bluetoothEnabled'] == true,
        btConnectGranted: m['btConnectGranted'] != false,
        btScanGranted: m['btScanGranted'] != false,
        pairedCount: (m['pairedCount'] as num?)?.toInt() ?? 0,
        pairedPrinterCount: (m['pairedPrinterCount'] as num?)?.toInt() ?? 0,
        usbHostSupported: m['usbHostSupported'] != false,
        usbCount: (m['usbCount'] as num?)?.toInt() ?? 0,
        usbPrinterCount: (m['usbPrinterCount'] as num?)?.toInt() ?? 0,
        usbSummary: (m['usbSummary'] ?? '').toString(),
      );
    } catch (_) {
      return const PrinterDiagnostics();
    }
  }

  static Future<List<BluetoothPrinterDevice>> listBluetoothPrinters() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('listBluetoothPrinters');
      if (raw == null) return const [];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(_parseBtMap)
          .where((d) => d.address.isNotEmpty)
          .toList();
    } on MissingPluginException {
      return const [];
    } catch (_) {
      rethrow;
    }
  }

  static Future<List<BluetoothPrinterDevice>> scanBluetoothPrinters() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('scanBluetoothPrinters');
      if (raw == null) return const [];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(_parseBtMap)
          .where((d) => d.address.isNotEmpty)
          .toList();
    } on MissingPluginException {
      return const [];
    } catch (_) {
      rethrow;
    }
  }

  static Future<bool> pairBluetoothDevice(String address) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('pairBluetoothDevice', {'address': address}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<UsbPrinterDevice>> listUsbPrinters() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('listUsbPrinters');
      if (raw == null) return const [];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (m) => UsbPrinterDevice(
              deviceName: (m['deviceName'] ?? '').toString(),
              productName: (m['productName'] ?? 'USB Thermal Printer').toString(),
              vendorId: (m['vendorId'] as num?)?.toInt() ?? 0,
              productId: (m['productId'] as num?)?.toInt() ?? 0,
              isPrinter: m['isPrinter'] == true,
            ),
          )
          .where((d) => d.deviceName.isNotEmpty || d.vendorId != 0)
          .toList();
    } on MissingPluginException {
      return const [];
    } catch (_) {
      return const [];
    }
  }

  static String _formatTime(DateTime dt) {
    final h24 = dt.hour;
    final period = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    final mm = dt.minute.toString().padLeft(2, '0');
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year} $h12:$mm $period';
  }

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  /// Generates styled 80mm / 58mm HTML ready for Android PrintManager & Thermal PDFs.
  static String buildBillHtml(
    OrderRecord order, {
    required String restaurantName,
    String restaurantAddress = '',
    String restaurantPhone = '',
    String restaurantGstin = '',
    String restaurantFssai = '',
    String restaurantTagline = '',
    String restaurantFooter = 'Thank You! Visit Again!',
    String paymentQrBase64 = '',
    String merchantUpiId = '',
    required int taxPercent,
    double? cgstPercent,
    double? sgstPercent,
    int paperWidthMm = 80,
  }) {
    final cgstPctNum = cgstPercent ?? (taxPercent / 2.0);
    final sgstPctNum = sgstPercent ?? (taxPercent / 2.0);
    final totalPct = cgstPctNum + sgstPctNum;
    final cgst = totalPct > 0 ? order.tax * (cgstPctNum / totalPct) : order.tax / 2;
    final sgst = order.tax - cgst;
    final cgstStr = cgstPctNum.toStringAsFixed(1);
    final sgstStr = sgstPctNum.toStringAsFixed(1);
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final dt = order.createdAt;
    final dateOnly =
        '${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]} ${dt.year}';
    final timeOnly =
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    final rows = order.items.asMap().entries.map((entry) {
      final idx = entry.key + 1;
      final it = entry.value;
      return '''
<tr class="item-row">
  <td><b>$idx. ${_esc(it.name)}</b></td>
  <td class="c">${it.quantity}</td>
  <td class="r">₹${it.unitPrice.toStringAsFixed(2)}</td>
  <td class="r"><b>₹${it.lineTotal.toStringAsFixed(2)}</b></td>
</tr>''';
    }).join('\n');

    final discRow = order.discount > 0
        ? '<tr><td>DISCOUNT</td><td class="r">-₹${order.discount.toStringAsFixed(2)}</td></tr>'
        : '';

    final ro = BillMath.roundOffPaise(order.total);
    final roSign = ro.roundOff >= 0 ? '+' : '-';
    final roundOffRow =
        '<tr><td>ROUND OFF</td><td class="r">$roSign₹${ro.roundOff.abs().toStringAsFixed(2)}</td></tr>';

    final loyaltyTag =
        order.isLoyalty ? '<div class="badge">LOYALTY MEMBER</div>' : '';

    final splitList = order.splitPayments.isNotEmpty
        ? order.splitPayments
        : <Map<String, dynamic>>[<String, dynamic>{}];
    final pagesHtml = <String>[];
    for (var i = 0; i < splitList.length; i++) {
      final sp = splitList[i];
      final isSplit = order.splitPayments.isNotEmpty;
      final partAmt = (sp['amount'] as num?)?.toDouble();
      final partMethod = (sp['method'] ?? '').toString();
      final splitBadge = isSplit
          ? '<div class="sub"><b>TAX INVOICE (SPLIT ${i + 1} OF ${splitList.length})</b></div>'
          : '';
      final splitRow = (isSplit && partAmt != null)
          ? '<tr class="split-grand"><td>SPLIT ${i + 1}/${splitList.length} (${_esc(partMethod)})</td><td class="r">₹${partAmt.toStringAsFixed(2)}</td></tr>'
          : '';
      final qrPayAmt = partAmt ?? ro.grandTotal;
      final String qrBlock;
      if (merchantUpiId.trim().isNotEmpty) {
        final upiUri = BillMath.buildUpiUri(
          upiId: merchantUpiId,
          merchantName: restaurantName,
          amount: qrPayAmt,
          billNumber: order.billNumber,
        );
        final svgMarkup = QrMatrixEncoder.toSvg(upiUri, sizePx: 148);
        qrBlock = '''
  <div class="qr-box">
    <div class="qr-title">SCAN TO PAY ₹${qrPayAmt.toStringAsFixed(2)}</div>
    $svgMarkup
    <div class="sub">UPI: ${_esc(merchantUpiId.trim())}</div>
  </div>''';
      } else if (paymentQrBase64.trim().isNotEmpty) {
        qrBlock = '''
  <div class="qr-box">
    <div class="qr-title">SCAN TO PAY</div>
    <img src="data:image/png;base64,${paymentQrBase64.trim()}" alt="Payment QR"/>
  </div>''';
      } else {
        qrBlock = '';
      }
      final pageBreakStyle =
          i < splitList.length - 1 ? ' style="page-break-after: always;"' : '';
      pagesHtml.add('''
<div$pageBreakStyle>
  <div class="center">
    <h2>${_esc(restaurantName.toUpperCase())}</h2>
    ${restaurantTagline.trim().isNotEmpty ? '<div class="tagline"><span>${_esc(restaurantTagline.trim().toUpperCase())}</span></div>' : ''}
    ${restaurantAddress.trim().isNotEmpty ? '<div class="sub">${_esc(restaurantAddress.trim())}</div>' : ''}
    ${restaurantPhone.trim().isNotEmpty ? '<div class="sub">Ph: ${_esc(restaurantPhone.trim())}</div>' : ''}
    ${restaurantGstin.trim().isNotEmpty ? '<div class="reg">GSTIN: ${_esc(restaurantGstin.trim())}</div>' : ''}
    ${restaurantFssai.trim().isNotEmpty ? '<div class="reg">FSSAI: ${_esc(restaurantFssai.trim())}</div>' : ''}
    $splitBadge
    $loyaltyTag
  </div>
  <hr/>
  <table class="meta">
    <tr><td class="mk">Bill No.</td><td class="mc">:</td><td class="mv">${_esc(order.billNumber)}</td></tr>
    <tr><td class="mk">Date</td><td class="mc">:</td><td class="mv">$dateOnly</td></tr>
    <tr><td class="mk">Time</td><td class="mc">:</td><td class="mv">$timeOnly</td></tr>
    <tr><td class="mk">Order Type</td><td class="mc">:</td><td class="mv">${_esc(order.orderType.label)}</td></tr>
    <tr><td class="mk">Table No.</td><td class="mc">:</td><td class="mv">${_esc(order.tableName)}</td></tr>
    <tr><td class="mk">Token No.</td><td class="mc">:</td><td class="mv">#${_esc(order.displayToken)}</td></tr>
  </table>
  <hr/>
  <table>
    <thead><tr><th>ITEM</th><th class="c">QTY</th><th class="r">UNIT</th><th class="r">TOTAL</th></tr></thead>
    <tbody>$rows</tbody>
  </table>
  <hr/>
  <table class="totals">
    <tr><td>SUBTOTAL</td><td class="r">₹${order.subtotal.toStringAsFixed(2)}</td></tr>
    $discRow
    <tr><td>CGST ($cgstStr%)</td><td class="r">₹${cgst.toStringAsFixed(2)}</td></tr>
    <tr><td>SGST ($sgstStr%)</td><td class="r">₹${sgst.toStringAsFixed(2)}</td></tr>
    $roundOffRow
  </table>
  <div class="grand-box">
    <table>
      <tr class="grand"><td>GRAND TOTAL</td><td class="r">₹${ro.grandTotal.toStringAsFixed(2)}</td></tr>
      $splitRow
    </table>
  </div>
  <hr/>
  <table class="meta">
    <tr><td class="mk">Customer Name</td><td class="mc">:</td><td class="mv">${_esc(order.customerName)}</td></tr>
  </table>
  <hr/>
  <table class="pay">
    <tr class="pay-row"><td>Payment Status</td><td class="r"><b>${_esc(order.statusLabel.toUpperCase())}</b></td></tr>
    <tr><td>Payment Mode</td><td class="r"><b>${_esc((partMethod.isNotEmpty ? partMethod : order.paymentMethod.label).toUpperCase())}</b></td></tr>
  </table>
  <div class="center footer">
    <div class="f-main">${_esc(restaurantFooter.trim().isEmpty ? 'THANK YOU, VISIT AGAIN!' : restaurantFooter.trim().toUpperCase())}</div>
    <div class="f-star">★</div>
    <div class="f-ty">THANK YOU</div>
    <div class="f-sub">Visit Again!</div>
  </div>
  $qrBlock
</div>''');
    }

    return '''<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8" />
<title>TAX INVOICE</title>
<style>
  @page { margin: 2mm; }
  body {
    font-family: 'Consolas', 'Roboto Mono', 'Liberation Mono', 'Courier New', monospace;
    width: ${paperWidthMm <= 58 ? '54mm' : '74mm'};
    margin: 0 auto;
    font-size: ${paperWidthMm <= 58 ? '10.5px' : '11.5px'};
    line-height: 1.25;
    color: #111;
  }
  .center { text-align: center; }
  h2 { margin: 2px 0 1px; font-size: 16px; letter-spacing: 0.4px; }
  .tagline { font-size: 9.5px; font-weight: bold; letter-spacing: 0.6px; margin: 1px 0 3px; }
  .sub { font-size: 10.5px; color: #333; margin: 1px 0; }
  .reg { font-size: 10.5px; font-weight: bold; margin: 1px 0; }
  .badge { display:inline-block; border:1px solid #111; padding:1px 5px; font-size:9.5px; font-weight:bold; margin:2px 0; }
  hr { border: none; border-top: 1px dashed #666; margin: 3px 0; }
  table { width: 100%; border-collapse: collapse; }
  th, td { padding: 1.5px 1px; vertical-align: top; text-align: left; }
  th { font-size: 10px; border-bottom: 1px dashed #666; }
  .item-row td { border-bottom: 1px dashed #e5e7eb; padding: 2px 1px; }
  .meta .mk { font-weight: bold; white-space: nowrap; width: 1%; padding-right: 4px; }
  .meta .mc { width: 1%; padding-right: 6px; text-align: center; }
  .meta .mv { text-align: left; font-weight: 600; }
  .c { text-align: center; width: 26px; }
  .r { text-align: right; white-space: nowrap; }
  .notes { font-size: 9.5px; color: #555; font-weight: normal; }
  .totals td { padding: 1.5px 1px; }
  .grand-box { border-top: 1.5px solid #111; border-bottom: 1.5px solid #111; margin: 3px 0; padding: 2px 0; }
  .grand { font-size: 14px; font-weight: 900; }
  .split-grand { font-size: 16px; font-weight: 900; }
  .pay-row td { border-bottom: 1px dashed #e5e7eb; padding-bottom: 2px; }
  .footer { margin-top: 5px; }
  .f-main { font-weight: bold; font-size: 11px; letter-spacing: 0.4px; }
  .f-star { margin: 2px 0; font-size: 11px; }
  .f-ty { font-weight: 900; font-size: 12px; letter-spacing: 0.8px; }
  .f-sub { font-style: italic; font-size: 10.5px; margin-top: 1px; }
  .qr-box { text-align: center; margin-top: 6px; padding-top: 5px; border-top: 1px dashed #666; }
  .qr-title { font-size: 10.5px; font-weight: bold; letter-spacing: 0.6px; margin-bottom: 4px; }
  .qr-box img, .qr-box svg { display: block; margin: 2px auto; width: 148px; height: 148px; object-fit: contain; }
</style>
</head>
<body>
${pagesHtml.join('\n')}
</body>
</html>''';
  }

  /// Generates 80mm / 58mm Kitchen Order Ticket HTML containing ONLY [kotItems].
  static String buildKotHtml({
    required String restaurantName,
    required String kotNumber,
    required String tableName,
    required DateTime timestamp,
    required List<OrderLineItem> kotItems,
    String tokenNumber = '',
    int paperWidthMm = 80,
  }) {
    final rows = kotItems.map((it) {
      final mods = it.hasNotes
          ? '<div class="notes">* ${_esc(it.notesSummary)}</div>'
          : '';
      return '<div class="item"><b>${it.quantity} x ${_esc(it.name)}</b>$mods</div>';
    }).join('\n');

    return '''<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8" />
<title>TAX INVOICE</title>
<style>
  @page { margin: 4mm; }
  body {
    font-family: 'Consolas', 'Roboto Mono', 'Liberation Mono', 'Courier New', monospace;
    width: ${paperWidthMm <= 58 ? '54mm' : '74mm'};
    margin: 0 auto;
    font-size: 12.5px;
    color: #111;
  }
  .center { text-align: center; }
  .token { display:inline-block; border:1.5px solid #111; padding:2px 10px; font-size:16px; font-weight:900; margin-bottom:4px; letter-spacing:0.6px; }
  h2 { margin: 2px 0; font-size: 16px; }
  hr { border: none; border-top: 1px dashed #333; margin: 6px 0; }
  .item { padding: 4px 0; font-size: 14px; border-bottom: 1px dotted #ccc; }
  .notes { font-size: 11.5px; margin-left: 12px; }
</style>
</head>
<body>
  <div class="center">
    <h2>KITCHEN ORDER TICKET</h2>
    <div>${_esc(restaurantName)}</div>
  </div>
  <hr/>
  <div><b>KOT:</b> ${_esc(kotNumber)}</div>
  <div><b>Table:</b> ${_esc(tableName)}</div>
  ${tokenNumber.trim().isNotEmpty ? '<div><b>Token:</b> #${_esc(tokenNumber.trim())}</div>' : '<div><b>Time:</b> ${_formatTime(timestamp)}</div>'}
  <hr/>
  $rows
  <hr/>
</body>
</html>''';
  }

  /// Triggers receipt printing using the configured silent print driver (defaults to Silent Auto).
  static Future<bool> printBill(
    BuildContext context,
    AppState state,
    OrderRecord order, {
    bool openPreviewIfDesktop = false,
  }) async {
    final resolved = state.resolveOrderWithToken(order);
    if (state.paymentQrBase64.trim().isNotEmpty &&
        state.paymentQrEscPosBase64.trim().isEmpty) {
      final esc = await buildEscPosQrRasterBase64(state.paymentQrBase64);
      if (esc.isNotEmpty) {
        state.setRestaurantProfile(qrEscPosBase64: esc);
      }
    }
    final html = buildBillHtml(
      resolved,
      restaurantName: state.activeRestaurantName,
      restaurantAddress: state.restaurantAddress,
      restaurantPhone: state.restaurantPhone,
      restaurantGstin: state.restaurantGstin,
      restaurantFssai: state.restaurantFssai,
      restaurantTagline: state.restaurantTagline,
      restaurantFooter: state.restaurantFooter,
      paymentQrBase64: state.paymentQrBase64,
      merchantUpiId: state.merchantUpiId,
      taxPercent: state.taxPercent,
      cgstPercent: state.cgstPercent,
      sgstPercent: state.sgstPercent,
      paperWidthMm: state.printerPaperWidthMm,
    );
    final bytes = EscPosBuilder.buildSplitBillsBytes(
      resolved,
      restaurantName: state.activeRestaurantName,
      restaurantAddress: state.restaurantAddress,
      restaurantPhone: state.restaurantPhone,
      restaurantGstin: state.restaurantGstin,
      restaurantFssai: state.restaurantFssai,
      restaurantTagline: state.restaurantTagline,
      restaurantFooter: state.restaurantFooter,
      paymentQrEscPosBase64: state.paymentQrEscPosBase64,
      merchantUpiId: state.merchantUpiId,
      taxPercent: state.taxPercent,
      cgstPercent: state.cgstPercent,
      sgstPercent: state.sgstPercent,
      paperWidthMm: state.printerPaperWidthMm,
      autoCut: state.printerAutoCut,
    );
    final ok = await _dispatchPrint(
      context,
      state,
      jobType: 'bill',
      jobLabel: 'Bill ${resolved.billNumber}',
      previewTitle: 'Bill • ${resolved.billNumber}',
      htmlJobName: 'LiveRestro_Bill_${resolved.billNumber}',
      html: html,
      escposBytes: bytes,
      order: resolved,
      items: resolved.items,
      openPreviewIfDesktop: openPreviewIfDesktop,
    );
    if (ok && order.kitchenStatus != KitchenStatus.completed) {
      state.updateKitchenStatus(order.id, KitchenStatus.completed);
    }
    return ok;
  }

  static Future<bool> printKot(
    BuildContext context,
    AppState state, {
    required OrderRecord order,
    required String kotNumber,
    required List<OrderLineItem> kotItems,
    bool openPreviewIfDesktop = false,
  }) async {
    if (kotItems.isEmpty) return true;
    final resolved = state.resolveOrderWithToken(order);
    final now = DateTime.now();
    final html = buildKotHtml(
      restaurantName: state.activeRestaurantName,
      kotNumber: kotNumber,
      tableName: resolved.tableName,
      timestamp: now,
      kotItems: kotItems,
      tokenNumber: resolved.displayToken,
      paperWidthMm: state.printerPaperWidthMm,
    );
    final bytes = EscPosBuilder.buildKotBytes(
      restaurantName: state.activeRestaurantName,
      kotNumber: kotNumber,
      tableName: resolved.tableName,
      timestamp: now,
      kotItems: kotItems,
      tokenNumber: resolved.displayToken,
      paperWidthMm: state.printerPaperWidthMm,
      autoCut: state.printerAutoCut,
    );
    return _dispatchPrint(
      context,
      state,
      jobType: 'kot',
      jobLabel: kotNumber,
      previewTitle: 'KOT • $kotNumber',
      htmlJobName: 'LiveRestro_KOT_$kotNumber',
      html: html,
      escposBytes: bytes,
      order: resolved,
      items: kotItems,
      kotNumber: kotNumber,
      openPreviewIfDesktop: openPreviewIfDesktop,
    );
  }

  static Future<bool> _dispatchPrint(
    BuildContext context,
    AppState state, {
    required String jobType,
    required String jobLabel,
    required String previewTitle,
    required String htmlJobName,
    required String html,
    required Uint8List escposBytes,
    required OrderRecord order,
    required List<OrderLineItem> items,
    String? kotNumber,
    bool openPreviewIfDesktop = false,
  }) async {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final mode = state.printerDriverMode;
    final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

    Future<bool> sendNativeUsb({bool silentIfMissing = false}) async {
      try {
        final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
          'printUsb',
          {
            'vendorId': state.printerUsbVendorId,
            'productId': state.printerUsbProductId,
            'deviceName': state.printerUsbName,
            'bytes': escposBytes,
          },
        );
        if (res?['ok'] == true) {
          final devLabel = (res?['device'] ?? 'USB Printer').toString();
          showAppToastWithOverlay(overlay, '$jobLabel printed via USB ($devLabel)');
          return true;
        }
        if (!silentIfMissing) {
          final err = (res?['error'] ?? 'USB Type-C printer failed').toString();
          showAppToastWithOverlay(overlay, err, isError: true);
        }
        return false;
      } on MissingPluginException {
        if (!silentIfMissing) {
          showAppToastWithOverlay(
            overlay,
            'USB Type-C printing runs on Android devices',
            isError: true,
          );
        }
        return false;
      } catch (e) {
        if (!silentIfMissing) {
          showAppToastWithOverlay(overlay, 'USB print error: $e', isError: true);
        }
        return false;
      }
    }

    Future<bool> sendNativeBluetooth(
      String address,
      String name, {
      bool showToastOnError = true,
    }) async {
      try {
        final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
          'printBluetooth',
          {'address': address, 'bytes': escposBytes},
        );
        if (res?['ok'] == true) {
          final label = name.isNotEmpty ? name : address;
          showAppToastWithOverlay(overlay, '$jobLabel printed via BT ($label)');
          return true;
        }
        if (showToastOnError) {
          final err = (res?['error'] ?? 'Bluetooth print failed').toString();
          showAppToastWithOverlay(overlay, err, isError: true);
        }
        return false;
      } on MissingPluginException {
        if (showToastOnError) {
          showAppToastWithOverlay(
            overlay,
            'Bluetooth silent print runs on Android devices',
            isError: true,
          );
        }
        return false;
      } catch (e) {
        if (showToastOnError) {
          showAppToastWithOverlay(overlay, 'Bluetooth print error: $e', isError: true);
        }
        return false;
      }
    }

    Future<BluetoothPrinterDevice?> findAutoBluetoothPrinter() async {
      try {
        final paired = await listBluetoothPrinters();
        if (paired.isEmpty) return null;
        final likely = paired.where((d) => d.isPrinter).toList();
        if (likely.isNotEmpty) return likely.first;
        if (paired.length == 1) return paired.first;
        return null;
      } catch (_) {
        return null;
      }
    }

    Future<bool> sendNativeTcp() async {
      try {
        final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
          'printTcp',
          {
            'host': state.printerHost,
            'port': state.printerPort,
            'bytes': escposBytes,
          },
        );
        if (res?['ok'] == true) {
          showAppToastWithOverlay(
            overlay,
            '$jobLabel printed silently (${state.printerHost})',
          );
          return true;
        }
        if (state.isApiConnected) {
          final backendErr = await state.dispatchBackendPrint(
            jobType: jobType,
            order: order,
            items: items,
            kotNumberOverride: kotNumber,
            modeOverride: 'escpos_tcp',
          );
          if (backendErr == null) {
            showAppToastWithOverlay(
              overlay,
              '$jobLabel printed via server (${state.printerHost})',
            );
            return true;
          }
          showAppToastWithOverlay(overlay, backendErr, isError: true);
          return false;
        }
        showAppToastWithOverlay(
          overlay,
          (res?['error'] ?? 'LAN printer unreachable').toString(),
          isError: true,
        );
        return false;
      } on MissingPluginException {
        return false;
      } catch (e) {
        showAppToastWithOverlay(overlay, 'LAN print error: $e', isError: true);
        return false;
      }
    }

    if (mode == PrinterDriverMode.previewOnly) {
      if (context.mounted) {
        await showThermalPreviewDialog(
          context,
          title: previewTitle,
          html: html,
          order: order,
          isKot: jobType == 'kot',
          items: items,
          kotNumber: kotNumber,
        );
      }
      return true;
    }

    if (mode == PrinterDriverMode.usbOtg) {
      if (!isAndroid) {
        showAppToastWithOverlay(
          overlay,
          'USB OTG printing is supported on Android devices',
          isError: true,
        );
        return false;
      }
      return sendNativeUsb();
    }

    if (mode == PrinterDriverMode.bluetooth) {
      if (state.printerBtAddress.isNotEmpty) {
        return sendNativeBluetooth(state.printerBtAddress, state.printerBtName);
      }
      final autoDev = await findAutoBluetoothPrinter();
      if (autoDev != null) {
        state.setPrinterConfig(btName: autoDev.name, btAddress: autoDev.address);
        return sendNativeBluetooth(autoDev.address, autoDev.name);
      }
      showAppToastWithOverlay(
        overlay,
        'Tap Settings -> Pick BT to choose your paired Bluetooth printer',
        isError: true,
      );
      return false;
    }

    if (mode == PrinterDriverMode.escposTcp) {
      if (state.printerHost.isEmpty) {
        showAppToastWithOverlay(
          overlay,
          'Enter printer LAN IP in Settings',
          isError: true,
        );
        return false;
      }
      if (isAndroid) return sendNativeTcp();
      final err = await state.dispatchBackendPrint(
        jobType: jobType,
        order: order,
        items: items,
        kotNumberOverride: kotNumber,
        modeOverride: 'escpos_tcp',
      );
      showAppToastWithOverlay(
        overlay,
        err ?? '$jobLabel printed via LAN (${state.printerHost})',
        isError: err != null,
      );
      return err == null;
    }

    if (mode == PrinterDriverMode.windowsSpooler) {
      final err = await state.dispatchBackendPrint(
        jobType: jobType,
        order: order,
        items: items,
        kotNumberOverride: kotNumber,
        modeOverride: 'windows_spooler',
      );
      showAppToastWithOverlay(
        overlay,
        err ?? '$jobLabel sent to Windows printer',
        isError: err != null,
      );
      return err == null;
    }

    if (mode == PrinterDriverMode.silentAuto) {
      if (isAndroid) {
        // 1. If a USB Type-C / OTG printer (or user-selected USB device) is plugged in, print over USB first.
        final attachedUsb = await listUsbPrinters();
        final usableUsb = attachedUsb.where((d) {
          if (state.printerUsbVendorId != 0 &&
              d.vendorId == state.printerUsbVendorId &&
              d.productId == state.printerUsbProductId) {
            return true;
          }
          return d.isPrinter;
        }).toList();
        if (usableUsb.isNotEmpty) {
          return sendNativeUsb();
        }
        // 2. Try selected Bluetooth printer (Classic RFCOMM or BLE GATT fallback).
        if (state.printerBtAddress.isNotEmpty) {
          return sendNativeBluetooth(state.printerBtAddress, state.printerBtName);
        }
        // 3. Auto-detect a likely paired Bluetooth printer (e.g. table_221, POS-58, RPP, MPT).
        final autoBt = await findAutoBluetoothPrinter();
        if (autoBt != null) {
          state.setPrinterConfig(btName: autoBt.name, btAddress: autoBt.address);
          return sendNativeBluetooth(autoBt.address, autoBt.name);
        }
        // 4. Try LAN Wi-Fi thermal printer if configured.
        if (state.printerHost.isNotEmpty) {
          return sendNativeTcp();
        }
        // 5. Fallback: archive on connected backend server (if online) and print via Android PrintManager.
        if (state.isApiConnected) {
          await state.dispatchBackendPrint(
            jobType: jobType,
            order: order,
            items: items,
            kotNumberOverride: kotNumber,
            modeOverride: 'silent_archive',
          );
        }
        try {
          await _channel.invokeMethod<bool>('printHtml', {
            'html': html,
            'jobName': htmlJobName,
          });
          showAppToastWithOverlay(overlay, '$jobLabel sent to printer');
          return true;
        } catch (_) {}
        // 6. Give specific actionable printer detection diagnostics if system print failed.
        final diag = await getPrinterDiagnostics();
        final String hint;
        if (!diag.btConnectGranted) {
          hint = 'Allow Nearby Devices permission in Android Settings -> LiveRestro';
        } else if (!diag.bluetoothEnabled && diag.usbCount == 0) {
          hint = 'Bluetooth is OFF — turn ON Bluetooth or plug USB Type-C printer';
        } else if (diag.usbCount > 0 && diag.usbPrinterCount == 0) {
          hint = 'USB connected (${diag.usbSummary}) — tap Settings -> Pick USB';
        } else if (diag.pairedCount > 0 && diag.pairedPrinterCount == 0) {
          hint = 'No paired printer found — open Settings -> Pick BT -> Scan Nearby';
        } else {
          hint = 'No printer detected — plug Type-C printer or tap Settings -> Pick BT';
        }
        showAppToastWithOverlay(overlay, hint, isError: true);
        return false;
      }

      // Desktop / Web silent flow: LAN TCP -> PC server archive -> preview fallback
      if (state.printerHost.isNotEmpty) {
        final err = await state.dispatchBackendPrint(
          jobType: jobType,
          order: order,
          items: items,
          kotNumberOverride: kotNumber,
          modeOverride: 'escpos_tcp',
        );
        showAppToastWithOverlay(
          overlay,
          err ?? '$jobLabel printed silently (${state.printerHost})',
          isError: err != null,
        );
        return err == null;
      }
      if (state.isApiConnected) {
        final err = await state.dispatchBackendPrint(
          jobType: jobType,
          order: order,
          items: items,
          kotNumberOverride: kotNumber,
          modeOverride: 'silent_archive',
        );
        showAppToastWithOverlay(
          overlay,
          err ?? '$jobLabel printed silently',
          isError: err != null,
        );
        return err == null;
      }
      if (openPreviewIfDesktop && context.mounted) {
        await showThermalPreviewDialog(
          context,
          title: previewTitle,
          html: html,
          order: order,
          isKot: jobType == 'kot',
          items: items,
          kotNumber: kotNumber,
        );
        return true;
      }
      showAppToastWithOverlay(
        overlay,
        'Silent Print: configure LAN IP or PC printer in Settings',
        isError: true,
      );
      return false;
    }

    // Opt-in System Print / PDF Dialog
    if (openPreviewIfDesktop && !isAndroid) {
      if (context.mounted) {
        await showThermalPreviewDialog(
          context,
          title: previewTitle,
          html: html,
          order: order,
          isKot: jobType == 'kot',
          items: items,
          kotNumber: kotNumber,
        );
      }
      return true;
    }

    try {
      await _channel.invokeMethod<bool>('printHtml', {
        'html': html,
        'jobName': htmlJobName,
      });
      return true;
    } on MissingPluginException {
      if (openPreviewIfDesktop && context.mounted) {
        await showThermalPreviewDialog(
          context,
          title: previewTitle,
          html: html,
          order: order,
          isKot: jobType == 'kot',
          items: items,
          kotNumber: kotNumber,
        );
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> showThermalPreviewDialog(
    BuildContext context, {
    required String title,
    required String html,
    required OrderRecord order,
    required bool isKot,
    required List<OrderLineItem> items,
    String? kotNumber,
  }) {
    final state = AppStateScope.of(context);
    final totalRate = state.cgstRate + state.sgstRate;
    final cgstPct = state.cgstPercent.toStringAsFixed(1);
    final sgstPct = state.sgstPercent.toStringAsFixed(1);
    final cgst = totalRate > 0 ? order.tax * (state.cgstRate / totalRate) : order.tax / 2;
    final sgst = order.tax - cgst;

    return showDialog<void>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        title: Row(
          children: [
            const Icon(Icons.receipt_long_outlined, color: AppTheme.brandPlum),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFDF7),
                border: Border.all(color: const Color(0xFFD1D5DB)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: DefaultTextStyle(
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                  letterSpacing: 0.1,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF111827),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      state.activeRestaurantName.toUpperCase(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    if (state.restaurantTagline.trim().isNotEmpty)
                      Text(
                        state.restaurantTagline.trim().toUpperCase(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                    if (state.restaurantAddress.trim().isNotEmpty)
                      Text(
                        state.restaurantAddress.trim(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 11),
                      ),
                    if (state.restaurantPhone.trim().isNotEmpty)
                      Text(
                        'Ph: ${state.restaurantPhone.trim()}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 11),
                      ),
                    if (state.restaurantGstin.trim().isNotEmpty)
                      Text(
                        'GSTIN: ${state.restaurantGstin.trim()}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    if (state.restaurantFssai.trim().isNotEmpty)
                      Text(
                        'FSSAI: ${state.restaurantFssai.trim()}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    Text(
                      isKot ? '** KITCHEN ORDER TICKET **' : 'TAX INVOICE / BILL',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                    const Divider(height: 8),
                    Text(
                      isKot
                          ? 'KOT: ${kotNumber ?? order.displayKot}'
                          : 'Bill: ${order.billNumber}',
                    ),
                    Text('Table: ${order.tableName} (${order.orderType.label})'),
                    if (!isKot) Text('Guest: ${order.customerName}'),
                    Text(
                      'Token: #${order.displayToken}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const Divider(height: 8),
                    ...items.map(
                      (it) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${it.quantity}x ${it.name}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (!isKot)
                                  Text('₹${it.lineTotal.toStringAsFixed(2)}'),
                              ],
                            ),
                            if (isKot && it.hasNotes)
                              Text(
                                '  * ${it.notesSummary}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF4B5563),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (!isKot) ...[
                      const Divider(height: 14),
                      _previewRow('Subtotal', '₹${order.subtotal.toStringAsFixed(2)}'),
                      if (order.discount > 0)
                        _previewRow('Discount', '-₹${order.discount.toStringAsFixed(2)}'),
                      _previewRow('CGST ($cgstPct%)', '₹${cgst.toStringAsFixed(2)}'),
                      _previewRow('SGST ($sgstPct%)', '₹${sgst.toStringAsFixed(2)}'),
                      () {
                        final ro = BillMath.roundOffPaise(order.total);
                        final roSign = ro.roundOff >= 0 ? '+' : '-';
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _previewRow(
                              'Round Off',
                              '$roSign₹${ro.roundOff.abs().toStringAsFixed(2)}',
                            ),
                            const Divider(height: 10),
                            _previewRow(
                              'GRAND TOTAL',
                              '₹${ro.grandTotal.toStringAsFixed(2)}',
                              bold: true,
                            ),
                          ],
                        );
                      }(),
                      if (order.splitPayments.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        for (var i = 0; i < order.splitPayments.length; i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'SPLIT ${i + 1}/${order.splitPayments.length} (${order.splitPayments[i]['method'] ?? 'Cash'})',
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800),
                                ),
                                Text(
                                  '₹${((order.splitPayments[i]['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}',
                                  style: const TextStyle(
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF5B21B6)),
                                ),
                              ],
                            ),
                          ),
                      ],
                      const SizedBox(height: 8),
                      _previewRow(
                        'Payment Status',
                        order.statusLabel.toUpperCase(),
                        bold: true,
                      ),
                      _previewRow(
                        'Payment Mode',
                        order.paymentMethod.label.toUpperCase(),
                        bold: true,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        state.restaurantFooter.trim().isEmpty
                            ? 'THANK YOU, VISIT AGAIN!'
                            : state.restaurantFooter.trim().toUpperCase(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      if (order.splitPayments.isNotEmpty) ...[
                        if (state.merchantUpiId.trim().isNotEmpty)
                          for (var i = 0; i < order.splitPayments.length; i++)
                            () {
                              final sp = order.splitPayments[i];
                              final partAmt =
                                  (sp['amount'] as num?)?.toDouble() ?? 0.0;
                              final partMethod =
                                  (sp['method'] ?? 'Cash').toString();
                              final upiUri = BillMath.buildUpiUri(
                                upiId: state.merchantUpiId,
                                merchantName: state.activeRestaurantName,
                                amount: partAmt,
                                billNumber: order.billNumber,
                              );
                              return Column(
                                children: [
                                  const Divider(height: 16),
                                  Text(
                                    'SPLIT ${i + 1}/${order.splitPayments.length} ($partMethod) • SCAN TO PAY ₹${partAmt.toStringAsFixed(2)}',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Center(
                                    child: RealQrCodeWidget(
                                        data: upiUri, size: 140),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'UPI: ${state.merchantUpiId.trim()}',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: Color(0xFF4B5563),
                                    ),
                                  ),
                                ],
                              );
                            }()
                        else if (state.paymentQrBase64.trim().isNotEmpty)
                          for (var i = 0; i < order.splitPayments.length; i++)
                            () {
                              final sp = order.splitPayments[i];
                              final partAmt =
                                  (sp['amount'] as num?)?.toDouble() ?? 0.0;
                              final partMethod =
                                  (sp['method'] ?? 'Cash').toString();
                              return Column(
                                children: [
                                  const Divider(height: 16),
                                  Text(
                                    'SPLIT ${i + 1}/${order.splitPayments.length} ($partMethod) • ₹${partAmt.toStringAsFixed(2)}',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Center(
                                    child: Image.memory(
                                      base64Decode(
                                          state.paymentQrBase64.trim()),
                                      width: 140,
                                      height: 140,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, _, _) =>
                                          const SizedBox.shrink(),
                                    ),
                                  ),
                                ],
                              );
                            }(),
                      ] else if (state.merchantUpiId.trim().isNotEmpty) ...[
                        () {
                          final ro = BillMath.roundOffPaise(order.total);
                          final upiUri = BillMath.buildUpiUri(
                            upiId: state.merchantUpiId,
                            merchantName: state.activeRestaurantName,
                            amount: ro.grandTotal,
                            billNumber: order.billNumber,
                          );
                          return Column(
                            children: [
                              const Divider(height: 16),
                              Text(
                                'SCAN TO PAY ₹${ro.grandTotal.toStringAsFixed(2)}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Center(
                                child: RealQrCodeWidget(data: upiUri, size: 152),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'UPI: ${state.merchantUpiId.trim()}',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFF4B5563),
                                ),
                              ),
                            ],
                          );
                        }(),
                      ] else if (state.paymentQrBase64.trim().isNotEmpty) ...[
                        const Divider(height: 16),
                        const Text(
                          'SCAN TO PAY',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Center(
                          child: Image.memory(
                            base64Decode(state.paymentQrBase64.trim()),
                            width: 152,
                            height: 152,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
            onPressed: () async {
              Navigator.of(dCtx).pop();
              try {
                await _channel.invokeMethod<bool>('printHtml', {
                  'html': html,
                  'jobName': title,
                });
              } on MissingPluginException {
                if (context.mounted) {
                  showAppToast(
                    context,
                    'Thermal layout ready — connect Android or LAN printer in Settings',
                  );
                }
              } catch (_) {}
            },
            icon: const Icon(Icons.print_outlined, size: 17),
            label: const Text('Print'),
          ),
        ],
      ),
    );
  }

  static Widget _previewRow(String k, String v, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            k,
            style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500),
          ),
          Text(
            v,
            style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

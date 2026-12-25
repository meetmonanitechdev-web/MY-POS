import 'dart:convert';
import 'dart:typed_data';
import '../data/mock_data.dart';

/// Encodes clean ESC/POS binary receipt and KOT commands for 58mm, 76mm, and 80mm thermal printers.
class EscPosBuilder {
  static int columnsForPaper(int paperWidthMm) {
    if (paperWidthMm <= 58) return 32;
    if (paperWidthMm <= 76) return 42;
    return 48;
  }

  static String _ascii(String s) => s
      .replaceAll('₹', 'Rs.')
      .replaceAll('•', '*')
      .replaceAll('→', '->')
      .replaceAll('—', '-')
      .replaceAll('–', '-')
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '?');

  static void _addLine(List<int> out, [String text = '']) {
    out.addAll(ascii.encode('${_ascii(text)}\r\n'));
  }

  static int _modeByte({
    bool bold = false,
    bool doubleHeight = false,
  }) {
    return (bold ? 0x08 : 0x00) | (doubleHeight ? 0x10 : 0x00);
  }

  static void _resetPrinter(List<int> out) {
    out.addAll([
      0x1B, 0x40, // ESC @ initialize
      0x1B, 0x52, 0x00, // ESC R 0 USA ASCII character set
      0x1B, 0x32, // ESC 2 default 1/6-inch line spacing
      0x1B, 0x4D, 0x00, // ESC M 0 Font A (12x24)
      0x1B, 0x74, 0x00, // ESC t 0 PC437 ASCII table
      0x1B, 0x45, 0x00, // ESC E normal weight
      0x1B, 0x21, 0x00, // ESC ! base style
      0x1B, 0x61, 0x00, // ESC a 0 left align
    ]);
  }

  static void _setStyle(
    List<int> out, {
    bool bold = false,
    bool doubleHeight = false,
  }) {
    out.addAll([
      0x1B, 0x45, bold ? 0x01 : 0x00,
      0x1B, 0x21, _modeByte(bold: bold, doubleHeight: doubleHeight),
    ]);
  }

  static List<String> _wrapText(String text, int maxCols, {String indent = ''}) {
    final clean = _ascii(text).trim();
    if (clean.isEmpty) return const [];
    final effMax = (maxCols - indent.length).clamp(8, maxCols);
    final words = clean.split(RegExp(r'\s+'));
    final lines = <String>[];
    var current = '';

    for (final rawWord in words) {
      var word = rawWord;
      while (word.length > effMax) {
        if (current.isNotEmpty) {
          lines.add('$indent$current');
          current = '';
        }
        lines.add('$indent${word.substring(0, effMax)}');
        word = word.substring(effMax);
      }
      if (current.isEmpty) {
        current = word;
      } else if (current.length + 1 + word.length <= effMax) {
        current = '$current $word';
      } else {
        lines.add('$indent$current');
        current = word;
      }
    }
    if (current.isNotEmpty) {
      lines.add('$indent$current');
    }
    return lines;
  }

  static String _padLR(String left, String right, int cols) {
    final lClean = _ascii(left).trim();
    final rClean = _ascii(right).trim();
    if (rClean.length >= cols - 2) {
      final clipR = rClean.substring(0, cols);
      return clipR.padRight(cols);
    }
    if (lClean.length + rClean.length + 1 <= cols) {
      return '$lClean${' ' * (cols - lClean.length - rClean.length)}$rClean';
    }
    final maxLeft = (cols - rClean.length - 1).clamp(1, cols);
    final clippedL = lClean.substring(0, maxLeft);
    return '$clippedL${' ' * (cols - clippedL.length - rClean.length)}$rClean';
  }

  static String _fitRight(String text, int width) {
    final s = _ascii(text).trim();
    if (s.length == width) return s;
    if (s.length < width) return s.padLeft(width);
    return s.substring(s.length - width);
  }

  static String _fitLeft(String text, int width) {
    final s = _ascii(text).trim();
    if (s.length == width) return s;
    if (s.length < width) return s.padRight(width);
    return s.substring(0, width);
  }

  static String _fmtPrice(double value, int maxWidth) {
    final full = value.toStringAsFixed(2);
    if (full.length <= maxWidth) return full;
    final oneDec = value.toStringAsFixed(1);
    if (oneDec.length <= maxWidth) return oneDec;
    return value.round().toString();
  }

  static String _formatDateTime(DateTime dt, {bool compact = false}) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = compact ? (dt.year % 100).toString().padLeft(2, '0') : dt.year.toString();
    final h24 = dt.hour;
    final period = h24 >= 12 ? 'PM' : 'AM';
    final h12 = (h24 % 12 == 0 ? 12 : h24 % 12).toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return compact ? '$d/$m/$y $h12:$min$period' : '$d/$m/$y $h12:$min $period';
  }

  static void _addCenteredWrapped(
    List<int> out,
    String text,
    int cols, {
    bool bold = false,
    bool doubleHeight = false,
  }) {
    out.addAll([0x1B, 0x61, 0x01]); // Center align
    _setStyle(out, bold: bold, doubleHeight: doubleHeight);
    for (final line in _wrapText(text, cols)) {
      _addLine(out, line);
    }
    _setStyle(out);
    out.addAll([0x1B, 0x61, 0x00]); // Left align
  }

  static void _finishAndCut(List<int> out, {required bool autoCut}) {
    out.addAll([0x1B, 0x64, autoCut ? 0x05 : 0x04]); // Feed lines cleanly
    if (autoCut) {
      out.addAll([0x1D, 0x56, 0x42, 0x00]); // GS V B 0: Feed & Auto-Cut
    }
  }

  static Uint8List buildSplitBillsBytes(
    OrderRecord order, {
    required String restaurantName,
    String restaurantAddress = '',
    String restaurantPhone = '',
    String restaurantGstin = '',
    String restaurantFooter = 'Thank You! Visit Again!',
    required int taxPercent,
    double? cgstPercent,
    double? sgstPercent,
    int paperWidthMm = 58,
    bool autoCut = true,
  }) {
    if (order.splitPayments.isEmpty) {
      return buildBillBytes(
        order,
        restaurantName: restaurantName,
        restaurantAddress: restaurantAddress,
        restaurantPhone: restaurantPhone,
        restaurantGstin: restaurantGstin,
        restaurantFooter: restaurantFooter,
        taxPercent: taxPercent,
        cgstPercent: cgstPercent,
        sgstPercent: sgstPercent,
        paperWidthMm: paperWidthMm,
        autoCut: autoCut,
      );
    }
    final all = <int>[];
    final n = order.splitPayments.length;
    for (var i = 0; i < n; i++) {
      final sp = order.splitPayments[i];
      final partAmt = (sp['amount'] as num?)?.toDouble() ?? 0.0;
      final partMethod = (sp['method'] ?? 'Cash').toString();
      all.addAll(
        buildBillBytes(
          order,
          restaurantName: restaurantName,
          restaurantAddress: restaurantAddress,
          restaurantPhone: restaurantPhone,
          restaurantGstin: restaurantGstin,
          restaurantFooter: restaurantFooter,
          taxPercent: taxPercent,
          cgstPercent: cgstPercent,
          sgstPercent: sgstPercent,
          paperWidthMm: paperWidthMm,
          autoCut: autoCut,
          splitIndex: i + 1,
          splitTotal: n,
          splitAmount: partAmt,
          splitMethod: partMethod,
        ),
      );
    }
    return Uint8List.fromList(all);
  }

  static Uint8List buildBillBytes(
    OrderRecord order, {
    required String restaurantName,
    String restaurantAddress = '',
    String restaurantPhone = '',
    String restaurantGstin = '',
    String restaurantFooter = 'Thank You! Visit Again!',
    required int taxPercent,
    double? cgstPercent,
    double? sgstPercent,
    int paperWidthMm = 58,
    bool autoCut = true,
    int? splitIndex,
    int? splitTotal,
    double? splitAmount,
    String? splitMethod,
  }) {
    final cols = columnsForPaper(paperWidthMm);
    final sep = '-' * cols;
    final cgstPctNum = cgstPercent ?? (taxPercent / 2.0);
    final sgstPctNum = sgstPercent ?? (taxPercent / 2.0);
    final totalPct = cgstPctNum + sgstPctNum;
    final cgst = totalPct > 0 ? order.tax * (cgstPctNum / totalPct) : order.tax / 2;
    final sgst = order.tax - cgst;
    final cgstPctStr = cgstPctNum.toStringAsFixed(1);
    final sgstPctStr = sgstPctNum.toStringAsFixed(1);
    final totalQty = order.items.fold<int>(0, (sum, it) => sum + it.quantity);

    final int itemW;
    final int qtyW;
    final int rateW;
    final int amtW;
    if (cols <= 32) {
      itemW = 12;
      qtyW = 3;
      rateW = 7;
      amtW = 7;
    } else if (cols <= 42) {
      itemW = 17;
      qtyW = 4;
      rateW = 8;
      amtW = 10;
    } else if (cols <= 48) {
      itemW = 22;
      qtyW = 4;
      rateW = 9;
      amtW = 10;
    } else {
      itemW = cols - 27;
      qtyW = 4;
      rateW = 9;
      amtW = 11;
    }

    final out = <int>[];
    _resetPrinter(out);

    _addCenteredWrapped(
      out,
      restaurantName.toUpperCase(),
      cols,
      bold: true,
      doubleHeight: true,
    );
    if (restaurantAddress.trim().isNotEmpty) {
      _addCenteredWrapped(out, restaurantAddress.trim(), cols);
    }
    if (restaurantPhone.trim().isNotEmpty) {
      _addCenteredWrapped(out, 'Ph: ${restaurantPhone.trim()}', cols);
    }
    if (restaurantGstin.trim().isNotEmpty) {
      _addCenteredWrapped(out, 'GSTIN: ${restaurantGstin.trim()}', cols);
    }
    _addCenteredWrapped(
      out,
      splitIndex != null && splitTotal != null
          ? 'TAX INVOICE (SPLIT $splitIndex/$splitTotal)'
          : 'TAX INVOICE',
      cols,
      bold: true,
    );
    if (order.isLoyalty) {
      _addCenteredWrapped(
        out,
        '** LOYALTY MEMBER **',
        cols,
        bold: true,
      );
    }

    _addLine(out, sep);
    final billLeft = 'Bill: ${order.billNumber}';
    final tokenRight = 'Token: #${order.displayToken}';
    if (billLeft.length + 1 + tokenRight.length <= cols) {
      _addLine(out, _padLR(billLeft, tokenRight, cols));
    } else {
      for (final bLn in _wrapText(billLeft, cols)) {
        _addLine(out, bLn);
      }
      _addLine(out, tokenRight);
    }
    final tableLine = order.tableName.toLowerCase() == order.orderType.label.toLowerCase()
        ? 'Type: ${order.orderType.label}'
        : 'Table: ${order.tableName} (${order.orderType.label})';
    for (final tLn in _wrapText(tableLine, cols)) {
      _addLine(out, tLn);
    }
    if (order.customerName.trim().isNotEmpty) {
      for (final gLn in _wrapText('Guest: ${order.customerName}', cols)) {
        _addLine(out, gLn);
      }
    }

    _addLine(out, sep);
    final colHeader =
        '${_fitLeft('ITEM', itemW)} ${_fitRight('QTY', qtyW)} ${_fitRight('RATE', rateW)} ${_fitRight('AMT', amtW)}';
    _setStyle(out, bold: true);
    _addLine(out, colHeader);
    _setStyle(out);
    _addLine(out, sep);

    for (final it in order.items) {
      final cleanName = _ascii(it.name).trim();
      final qtyStr = _fitRight('${it.quantity}', qtyW);
      final rateStr = _fitRight(_fmtPrice(it.unitPrice, rateW), rateW);
      final amtStr = _fitRight(_fmtPrice(it.lineTotal, amtW), amtW);

      if (cleanName.length <= itemW) {
        _addLine(out, '${_fitLeft(cleanName, itemW)} $qtyStr $rateStr $amtStr');
      } else {
        for (final nameLine in _wrapText(cleanName, cols)) {
          _addLine(out, nameLine);
        }
        _addLine(out, '${' ' * itemW} $qtyStr $rateStr $amtStr');
      }

      if (it.hasNotes) {
        for (final nLn in _wrapText('* ${it.notesSummary}', cols, indent: '  ')) {
          _addLine(out, nLn);
        }
      }
    }

    _addLine(out, sep);
    _addLine(
      out,
      _padLR('Subtotal ($totalQty items)', order.subtotal.toStringAsFixed(2), cols),
    );
    if (order.discount > 0) {
      _addLine(
        out,
        _padLR('Discount', '-${order.discount.toStringAsFixed(2)}', cols),
      );
    }
    if (taxPercent > 0 || order.tax > 0) {
      _addLine(out, _padLR('CGST ($cgstPctStr%)', cgst.toStringAsFixed(2), cols));
      _addLine(out, _padLR('SGST ($sgstPctStr%)', sgst.toStringAsFixed(2), cols));
    }

    _addLine(out, sep);
    _setStyle(out, bold: true, doubleHeight: true);
    _addLine(
      out,
      _padLR('GRAND TOTAL', 'Rs.${order.total.toStringAsFixed(2)}', cols),
    );
    _setStyle(out);
    if (splitIndex != null && splitTotal != null && splitAmount != null) {
      _setStyle(out, bold: true, doubleHeight: true);
      _addLine(
        out,
        _padLR(
          'SPLIT $splitIndex/$splitTotal (${splitMethod ?? 'Cash'})',
          'Rs.${splitAmount.toStringAsFixed(2)}',
          cols,
        ),
      );
      _setStyle(out);
    }
    _addLine(out, sep);

    _addLine(
      out,
      _padLR(
        'Pay: ${splitMethod ?? order.paymentMethod.label}',
        order.statusLabel,
        cols,
      ),
    );
    _addCenteredWrapped(out, 'SAC 996331', cols);
    _addCenteredWrapped(
      out,
      restaurantFooter.trim().isEmpty ? 'Thank You! Visit Again!' : restaurantFooter.trim(),
      cols,
      bold: true,
    );

    _finishAndCut(out, autoCut: autoCut);
    return Uint8List.fromList(out);
  }

  static Uint8List buildKotBytes({
    required String restaurantName,
    required String kotNumber,
    required String tableName,
    required DateTime timestamp,
    required List<OrderLineItem> kotItems,
    String tokenNumber = '',
    int paperWidthMm = 58,
    bool autoCut = true,
  }) {
    final cols = columnsForPaper(paperWidthMm);
    final sep = '-' * cols;
    final totalQty = kotItems.fold<int>(0, (sum, it) => sum + it.quantity);

    final out = <int>[];
    _resetPrinter(out);

    _addCenteredWrapped(
      out,
      restaurantName.toUpperCase(),
      cols,
      bold: true,
    );
    _addCenteredWrapped(
      out,
      'KITCHEN ORDER TICKET',
      cols,
      bold: true,
      doubleHeight: true,
    );
    _addLine(out, sep);
    final kotLeft = 'KOT: $kotNumber';
    final tokenRight = tokenNumber.trim().isNotEmpty
        ? 'Token: #${tokenNumber.trim()}'
        : _formatDateTime(timestamp, compact: cols <= 32);
    if (kotLeft.length + 1 + tokenRight.length <= cols) {
      _addLine(out, _padLR(kotLeft, tokenRight, cols));
    } else {
      for (final kLn in _wrapText(kotLeft, cols)) {
        _addLine(out, kLn);
      }
      _addLine(out, tokenRight);
    }
    _setStyle(out, bold: true);
    for (final tLn in _wrapText('Table: $tableName', cols)) {
      _addLine(out, tLn);
    }
    _setStyle(out);
    _addLine(out, sep);

    _setStyle(out, bold: true);
    _addLine(out, _padLR('QTY  ITEM', 'NOTE', cols));
    _setStyle(out);
    _addLine(out, sep);

    for (final it in kotItems) {
      _setStyle(out, bold: true, doubleHeight: true);
      final rowText = '${it.quantity.toString().padLeft(2)} x ${it.name}';
      for (final itemLn in _wrapText(rowText, cols)) {
        _addLine(out, itemLn);
      }
      _setStyle(out);
      if (it.hasNotes) {
        for (final nLn in _wrapText('* ${it.notesSummary}', cols, indent: '     ')) {
          _addLine(out, nLn);
        }
      }
    }

    _addLine(out, sep);
    _setStyle(out, bold: true);
    _addLine(out, _padLR('Total Items', '$totalQty', cols));
    _setStyle(out);

    _finishAndCut(out, autoCut: autoCut);
    return Uint8List.fromList(out);
  }
}

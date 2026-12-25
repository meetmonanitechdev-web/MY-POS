import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../data/mock_data.dart';

/// Formats and dispatches restaurant E-Bills with a Google Review link via WhatsApp or SMS.
class EBillSender {
  static const MethodChannel _channel = MethodChannel('com.liverestro/share');

  static String formatEBillMessage(
    OrderRecord order, {
    required String restaurantName,
    required String googleReviewUrl,
  }) {
    final buf = StringBuffer();
    buf.writeln('*$restaurantName — E-Bill*');
    buf.writeln('Bill #: ${order.billNumber}');
    buf.writeln('${order.orderType.label} • ${order.tableName}');
    if (order.customerName.trim().isNotEmpty) {
      buf.writeln('Customer: ${order.customerName.trim()}');
    }
    buf.writeln('----------------------------');
    for (final it in order.items) {
      buf.writeln(
        '${it.quantity}x ${it.name} — ₹${it.lineTotal.toStringAsFixed(2)}',
      );
    }
    buf.writeln('----------------------------');
    buf.writeln('Subtotal: ₹${order.subtotal.toStringAsFixed(2)}');
    if (order.discount > 0) {
      buf.writeln('Discount: -₹${order.discount.toStringAsFixed(2)}');
    }
    buf.writeln('GST: ₹${order.tax.toStringAsFixed(2)}');
    buf.writeln('*Total: ₹${order.total.toStringAsFixed(2)}*');
    buf.writeln('Payment: ${order.paymentMethod.label} (${order.statusLabel})');
    buf.writeln('');
    buf.writeln('Thank you for dining with $restaurantName!');
    final review = googleReviewUrl.trim();
    if (review.isNotEmpty) {
      buf.writeln('Loved your experience? Please share your feedback & leave us a Google review:');
      buf.writeln(review);
    }
    return buf.toString().trim();
  }

  static Future<bool> sendViaWhatsApp({
    required String phone,
    required String message,
    OrderRecord? order,
    String? restaurantName,
    String restaurantAddress = '',
    String restaurantPhone = '',
    String restaurantGstin = '',
    String restaurantFooter = 'Thank You! Visit Again!',
  }) async {
    await Clipboard.setData(ClipboardData(text: message));
    if (kIsWeb) return true;
    try {
      if (order != null) {
        final pdfOk = await _channel.invokeMethod<bool>('sendPdfEBill', {
          'phone': phone,
          'message': message,
          'billNumber': order.billNumber,
          'restaurantName': restaurantName ?? 'LiveRestro',
          'restaurantAddress': restaurantAddress,
          'restaurantPhone': restaurantPhone,
          'restaurantGstin': restaurantGstin,
          'restaurantFooter': restaurantFooter,
          'tableName': order.tableName,
          'orderType': order.orderType.label,
          'customerName': order.customerName,
          'subtotal': order.subtotal,
          'discount': order.discount,
          'tax': order.tax,
          'total': order.total,
          'payment': '${order.paymentMethod.label} (${order.statusLabel})',
          'items': order.items
              .map((it) => {
                    'name': it.name,
                    'qty': it.quantity,
                    'total': it.lineTotal,
                  })
              .toList(),
        });
        if (pdfOk == true) return true;
      }
      final ok = await _channel.invokeMethod<bool>('openWhatsApp', {
        'phone': phone,
        'message': message,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> sendViaSms({
    required String phone,
    required String message,
  }) async {
    await Clipboard.setData(ClipboardData(text: message));
    if (kIsWeb) return true;
    try {
      final ok = await _channel.invokeMethod<bool>('openSms', {
        'phone': phone,
        'message': message,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}

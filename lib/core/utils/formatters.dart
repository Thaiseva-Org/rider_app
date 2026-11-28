import 'package:intl/intl.dart';

/// Display helpers (same conventions as food_app `Formatters`).
class Formatters {
  Formatters._();

  static const currency = '฿';

  /// `฿ 120.00` — exact amounts for COD and cash collection.
  static String amount(num? value) =>
      '$currency${NumberFormat('#,##0.00', 'en').format(value ?? 0)}';

  /// `฿ 1,200` — compact totals for stat tiles.
  static String money(num? value) {
    final n = value ?? 0;
    final pattern = n % 1 == 0 ? '#,##0' : '#,##0.00';
    return '$currency${NumberFormat(pattern, 'en').format(n)}';
  }

  /// Parses backend timestamps: epoch millis, ISO strings, `{_seconds}` maps
  /// or Firestore-style `{seconds}` maps.
  static DateTime? toDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is int) {
      // Seconds vs milliseconds.
      return DateTime.fromMillisecondsSinceEpoch(
        value < 100000000000 ? value * 1000 : value,
      );
    }
    if (value is double) return toDate(value.round());
    if (value is Map) {
      final s = value['_seconds'] ?? value['seconds'];
      if (s is num) {
        return DateTime.fromMillisecondsSinceEpoch((s * 1000).round());
      }
      return null;
    }
    if (value is String) {
      if (value.trim().isEmpty) return null;
      final asInt = int.tryParse(value);
      if (asInt != null) return toDate(asInt);
      return DateTime.tryParse(value)?.toLocal();
    }
    return null;
  }

  static int millis(dynamic value) =>
      toDate(value)?.millisecondsSinceEpoch ?? 0;

  static String dateTime(dynamic value) {
    final d = toDate(value);
    return d == null ? '—' : DateFormat('d MMM yyyy, HH:mm').format(d);
  }

  static String date(dynamic value) {
    final d = toDate(value);
    return d == null ? '—' : DateFormat('d MMM yyyy').format(d);
  }

  static String time(dynamic value) {
    final d = toDate(value);
    return d == null ? '' : DateFormat('HH:mm').format(d);
  }

  /// "Today, 14:20" / "Yesterday, 09:00" / "12 Nov, 18:30".
  static String friendly(dynamic value) {
    final d = toDate(value);
    if (d == null) return '—';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final diff = today.difference(day).inDays;
    final hm = DateFormat('HH:mm').format(d);
    if (diff == 0) return 'Today, $hm';
    if (diff == 1) return 'Yesterday, $hm';
    if (diff == -1) return 'Tomorrow, $hm';
    return '${DateFormat(d.year == now.year ? 'd MMM' : 'd MMM yyyy').format(d)}, $hm';
  }

  static String relative(dynamic value) {
    final d = toDate(value);
    if (d == null) return '';
    final diff = DateTime.now().difference(d);
    if (diff.inSeconds < 45) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('d MMM').format(d);
  }

  static bool isToday(dynamic value) {
    final d = toDate(value);
    if (d == null) return false;
    final n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  static String initials(String? name) {
    final parts = (name ?? '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'R';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length.clamp(1, 2))
          .toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  /// Shortens hash-style order IDs the same way the Food portal does.
  static String orderId(String? id) {
    final str = (id ?? '').trim();
    final sha = RegExp(
      r'^ORD-([a-f0-9]{64})$',
      caseSensitive: false,
    ).firstMatch(str);
    if (sha != null) {
      return 'ORD-${sha.group(1)!.substring(0, 8).toUpperCase()}';
    }
    if (RegExp(r'^[a-f0-9]{40,}$', caseSensitive: false).hasMatch(str)) {
      return str.substring(0, 8).toUpperCase();
    }
    if (str.length > 18) {
      return '${str.substring(0, 8)}…${str.substring(str.length - 4)}';
    }
    return str;
  }

  static String fileSize(num? bytes) {
    final b = (bytes ?? 0).toDouble();
    if (b < 1024) return '${b.round()} B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  static String titleCase(String value) => value
      .replaceAll('_', ' ')
      .split(' ')
      .where((w) => w.isNotEmpty)
      .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}

/// Safe readers for loosely-typed callable maps.
extension MapRead on Map<String, dynamic> {
  String str(String key, [String fallback = '']) {
    final value = this[key];
    if (value == null) return fallback;
    if (value is Map) {
      for (final k in const [
        'address',
        'primary',
        'name',
        'label',
        'text',
        'formattedAddress',
      ]) {
        if (value[k] is String && (value[k] as String).isNotEmpty) {
          return value[k] as String;
        }
      }
      return fallback;
    }
    final s = value.toString();
    return s.isEmpty ? fallback : s;
  }

  num number(String key, [num fallback = 0]) {
    final value = this[key];
    if (value is num) return value;
    if (value is String) return num.tryParse(value) ?? fallback;
    return fallback;
  }

  int integer(String key, [int fallback = 0]) => number(key, fallback).toInt();

  bool flag(String key) => this[key] == true;

  Map<String, dynamic>? subOrNull(String key) {
    final value = this[key];
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  Map<String, dynamic> sub(String key) => subOrNull(key) ?? <String, dynamic>{};

  List<dynamic> list(String key) {
    final value = this[key];
    return value is List ? value : const [];
  }

  List<Map<String, dynamic>> maps(String key) => [
    for (final v in list(key))
      if (v is Map) Map<String, dynamic>.from(v),
  ];
}

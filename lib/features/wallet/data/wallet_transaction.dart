import 'package:streak/features/fuel/data/fuel_dates.dart';

/// Transaction kinds stored in the `plus_wallet_txns` box (Streak+ phase 3,
/// docs/plus/phase-3.md).
enum WalletKind { expense, income }

/// Amount bounds (phase-3 spec): whole NPR, 1–10,000,000 per transaction.
const minWalletAmount = 1;
const maxWalletAmount = 10000000;

/// Note bound: trimmed, ≤140 chars, empty → null.
const maxWalletNoteLength = 140;

/// Validates a wallet amount (integer, 1–[maxWalletAmount]). Non-integer
/// values are rejected rather than truncated. Throws [FormatException] so
/// unreadable records are skipped by the store readers.
int requireWalletAmount(Object? value) {
  final n = value as num?;
  final amount = n?.toInt();
  if (n == null ||
      amount == null ||
      n != amount ||
      amount < minWalletAmount ||
      amount > maxWalletAmount) {
    throw const FormatException('wallet amount out of bounds');
  }
  return amount;
}

/// Validates and normalises a transaction note: trimmed, ≤
/// [maxWalletNoteLength] chars, empty → null.
String? requireWalletNote(Object? value) {
  if (value == null) return null;
  if (value is! String) {
    throw const FormatException('wallet note not a string');
  }
  final note = value.trim();
  if (note.length > maxWalletNoteLength) {
    throw const FormatException('wallet note too long');
  }
  return note.isEmpty ? null : note;
}

/// One expense/income row in the `plus_wallet_txns` box (Streak+ phase 3).
///
/// Transactions are facts, not snapshots — editing rewrites the row in
/// place. [localDate] is 'YYYY-MM-DD' stored at logging time and never
/// derived later; month totals group on its 'YYYY-MM' prefix.
///
/// JSON: `{id, kind, amount, categoryId, note, localDate, createdAt,
///   updatedAt}` with `kind` 'expense' | 'income', `amount` whole NPR and
/// timestamps epoch milliseconds.
class WalletTransaction {
  const WalletTransaction({
    required this.id,
    required this.kind,
    required this.amount,
    required this.categoryId,
    required this.localDate,
    required this.createdAt,
    required this.updatedAt,
    this.note,
  });

  final String id;
  final WalletKind kind;

  /// Whole NPR, [minWalletAmount]–[maxWalletAmount].
  final int amount;

  /// Preset category id (see `wallet_category.dart`).
  final String categoryId;

  /// Optional note, already trimmed, ≤ [maxWalletNoteLength] chars.
  final String? note;

  /// 'YYYY-MM-DD' in the user's time zone at the moment of logging.
  final String localDate;

  /// Epoch milliseconds.
  final DateTime createdAt;
  final DateTime updatedAt;

  WalletTransaction copyWith({
    WalletKind? kind,
    int? amount,
    String? categoryId,
    String? note,
    bool clearNote = false,
    String? localDate,
    DateTime? updatedAt,
  }) =>
      WalletTransaction(
        id: id,
        kind: kind ?? this.kind,
        amount: amount ?? this.amount,
        categoryId: categoryId ?? this.categoryId,
        note: clearNote ? null : (note ?? this.note),
        localDate: localDate ?? this.localDate,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind.name,
        'amount': amount,
        'categoryId': categoryId,
        'note': note,
        'localDate': localDate,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  /// Tolerant parser in the `WaterEntry` style: throws [FormatException]
  /// on malformed data so `LocalStore` readers skip the record.
  factory WalletTransaction.fromMap(Map<String, dynamic> map) {
    final categoryId = map['categoryId'];
    if (categoryId is! String || categoryId.isEmpty) {
      throw const FormatException('wallet categoryId missing');
    }
    final kindName = map['kind'];
    final kind = kindName is String
        ? WalletKind.values.asNameMap()[kindName]
        : null;
    if (kind == null) {
      throw const FormatException('wallet kind missing or unknown');
    }
    final localDate = map['localDate'];
    if (localDate is! String) {
      throw const FormatException('wallet localDate missing');
    }
    requireFuelDayKey(localDate); // throws on malformed day keys
    return WalletTransaction(
      id: map['id'] as String,
      kind: kind,
      amount: requireWalletAmount(map['amount']),
      categoryId: categoryId,
      note: requireWalletNote(map['note']),
      localDate: localDate,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map['createdAt'] as num?)?.toInt() ?? 0,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['updatedAt'] as num?)?.toInt() ?? 0,
      ),
    );
  }
}

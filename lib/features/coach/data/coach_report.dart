import 'package:uuid/uuid.dart';

/// One cached coach report in the `plus_coach_reports` box (Streak+ phase
/// 4, docs/plus/phase-coach.md §7). v1 has a single [kind]:
/// 'daily_briefing'.
///
/// [contextFingerprint] is the sha256 (hex) of the exact context JSON the
/// report was generated from — `CoachChatController.isBriefingStale`
/// recomputes it from fresh data (pure, no network) to offer a refresh.
/// [providerName] is display-only provenance; reports survive
/// "Clear history" (they are reports, not messages) and provider errors
/// never delete the last good report.
class CoachReport {
  const CoachReport({
    required this.id,
    required this.kind,
    required this.localDate,
    required this.content,
    required this.contextFingerprint,
    required this.generatedAtMs,
    this.providerName = '',
  });

  static const _ids = Uuid();

  static const kindDailyBriefing = 'daily_briefing';

  final String id;
  final String kind;

  /// 'YYYY-MM-DD' the report is for (the day it was generated on).
  final String localDate;
  final String content;

  /// sha256 hex of the context JSON used for generation.
  final String contextFingerprint;

  /// Epoch milliseconds.
  final int generatedAtMs;

  /// Display name of the provider that produced it (may be stale).
  final String providerName;

  factory CoachReport.create({
    required String kind,
    required String localDate,
    required String content,
    required String contextFingerprint,
    String providerName = '',
    int? generatedAtMs,
  }) =>
      CoachReport(
        id: _ids.v4(),
        kind: kind,
        localDate: localDate,
        content: content,
        contextFingerprint: contextFingerprint,
        generatedAtMs: generatedAtMs ?? DateTime.now().millisecondsSinceEpoch,
        providerName: providerName,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind,
        'localDate': localDate,
        'content': content,
        'contextFingerprint': contextFingerprint,
        'generatedAtMs': generatedAtMs,
        'providerName': providerName,
      };

  /// Tolerant parser — throws [FormatException] on structurally bad rows
  /// so store readers and backup collectors skip them.
  factory CoachReport.fromMap(Map<String, dynamic> map) {
    String field(String key) {
      final value = map[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('coach report $key missing');
      }
      return value;
    }

    return CoachReport(
      id: field('id'),
      kind: field('kind'),
      localDate: field('localDate'),
      content: map['content'] is String ? map['content'] as String : '',
      contextFingerprint: field('contextFingerprint'),
      generatedAtMs: (map['generatedAtMs'] as num?)?.toInt() ?? 0,
      providerName: map['providerName'] is String
          ? map['providerName'] as String
          : '',
    );
  }
}

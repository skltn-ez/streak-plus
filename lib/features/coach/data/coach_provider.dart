import 'package:uuid/uuid.dart';

/// Provider record in the `plus_coach_providers` box (Streak+ phase 4,
/// docs/plus/phase-coach.md §1).
///
/// NEVER stores the API key — keys live only in secure storage under
/// `plus_coach_key_<id>` (see `SecureKeyStore`). This record syncs through
/// backups and folder sync like every other box.
///
/// JSON: `{id, name, baseUrl, model, isActive, createdAt, updatedAt}` with
/// timestamps as epoch milliseconds.
class CoachProvider {
  const CoachProvider({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.model,
    this.isActive = false,
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  static const _ids = Uuid();

  final String id;
  final String name;

  /// Normalized OpenAI-compatible base URL, e.g. `https://api.example.com/v1`
  /// (no trailing slash). The client appends `/chat/completions`.
  final String baseUrl;
  final String model;
  final bool isActive;

  /// Epoch milliseconds.
  final int createdAt;
  final int updatedAt;

  /// New provider with a fresh uuid and timestamps set to now.
  factory CoachProvider.create({
    required String name,
    required String baseUrl,
    required String model,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return CoachProvider(
      id: _ids.v4(),
      name: name.trim(),
      baseUrl: normalizeCoachBaseUrl(baseUrl),
      model: model.trim(),
      createdAt: now,
      updatedAt: now,
    );
  }

  CoachProvider copyWith({
    String? name,
    String? baseUrl,
    String? model,
    bool? isActive,
    int? updatedAt,
  }) =>
      CoachProvider(
        id: id,
        name: name ?? this.name,
        baseUrl: baseUrl ?? this.baseUrl,
        model: model ?? this.model,
        isActive: isActive ?? this.isActive,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'model': model,
        'isActive': isActive,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  /// Tolerant parser in the wallet style: throws [FormatException] on
  /// malformed data so `LocalStore` readers and backup collectors skip the
  /// record. Does not re-validate the URL — a stored-but-invalid URL is a
  /// display/runtime concern, not a parse error.
  factory CoachProvider.fromMap(Map<String, dynamic> map) {
    String field(String key) {
      final value = map[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('coach provider $key missing');
      }
      return value;
    }

    return CoachProvider(
      id: field('id'),
      name: field('name'),
      baseUrl: field('baseUrl'),
      model: field('model'),
      isActive: map['isActive'] == true,
      createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Validation failures for the provider editor, mapped to `plus_coach_err_*`
/// l10n keys by the UI.
enum CoachProviderError {
  nameRequired,
  modelRequired,
  badUrl,
  httpsOnly,
}

/// Hosts allowed to use plain `http://` (local dev endpoints).
const _localHosts = {'localhost', '127.0.0.1', '10.0.2.2'};

/// Trims and strips trailing slashes so `{baseUrl}/chat/completions` joins
/// cleanly.
String normalizeCoachBaseUrl(String raw) =>
    raw.trim().replaceAll(RegExp(r'/+$'), '');

/// Validates provider form input (phase-coach §1): name and model
/// non-empty; base URL parses as http(s) with no embedded credentials;
/// `https://` required unless the host is a local dev endpoint. Returns the
/// first error or null when valid.
CoachProviderError? validateCoachProvider({
  required String name,
  required String baseUrl,
  required String model,
}) {
  if (name.trim().isEmpty) return CoachProviderError.nameRequired;
  if (model.trim().isEmpty) return CoachProviderError.modelRequired;
  final uri = Uri.tryParse(normalizeCoachBaseUrl(baseUrl));
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return CoachProviderError.badUrl;
  }
  if (uri.scheme == 'http' && !_localHosts.contains(uri.host.toLowerCase())) {
    return CoachProviderError.httpsOnly;
  }
  return null;
}

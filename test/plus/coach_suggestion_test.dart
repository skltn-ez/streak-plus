import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/coach/data/coach_suggestion.dart';
import 'package:streak/features/coach/prompts/system_prompt_v1.dart';

void main() {
  const currentCalories = 2000;

  group('CoachSuggestion.tryParse — accept', () {
    test('full target_change within bounds', () {
      final s = CoachSuggestion.tryParse(
        {
          'type': 'target_change',
          'title': 'Small bump',
          'calories': 2100,
          'proteinG': 140,
          'carbsG': 200,
          'fatG': 70,
        },
        currentCalories: currentCalories,
      );
      expect(s, isNotNull);
      expect(s!.targetChange.title, 'Small bump');
      expect(s.targetChange.calories, 2100);
      expect(s.targetChange.proteinG, 140);
      expect(s.targetChange.carbsG, 200);
      expect(s.targetChange.fatG, 70);
      final patch = s.targetChange.toTargetPatch();
      expect(patch.calories, 2100);
      expect(patch.proteinG, 140);
    });

    test('partial fields allowed — calories only', () {
      final s = CoachSuggestion.tryParse(
        {'type': 'target_change', 'calories': 1950},
        currentCalories: currentCalories,
      );
      expect(s, isNotNull);
      expect(s!.targetChange.calories, 1950);
      expect(s.targetChange.proteinG, isNull);
      expect(s.targetChange.hasChanges, isTrue);
    });

    test('payload sub-map is honoured', () {
      final s = CoachSuggestion.tryParse(
        {
          'type': 'target_change',
          'payload': {'proteinG': 150, 'carbsG': 180},
        },
        currentCalories: currentCalories,
      );
      expect(s, isNotNull);
      expect(s!.targetChange.proteinG, 150);
      expect(s.targetChange.carbsG, 180);
      expect(s.targetChange.calories, isNull);
    });

    test('boundary: exactly ±400 calories accepted', () {
      for (final kcal in [1600, 2400]) {
        final s = CoachSuggestion.tryParse(
          {'type': 'target_change', 'calories': kcal},
          currentCalories: currentCalories,
        );
        expect(s, isNotNull, reason: '$kcal should be in bounds');
      }
    });

    test('macros at 0 and 500 accepted; doubles rounded', () {
      final s = CoachSuggestion.tryParse(
        {
          'type': 'target_change',
          'proteinG': 0,
          'carbsG': 500,
          'fatG': 66.6,
        },
        currentCalories: currentCalories,
      );
      expect(s, isNotNull);
      expect(s!.targetChange.proteinG, 0);
      expect(s.targetChange.carbsG, 500);
      expect(s.targetChange.fatG, 67);
    });
  });

  group('CoachSuggestion.tryParse — reject', () {
    test('unknown type', () {
      expect(
        CoachSuggestion.tryParse(
          {'type': 'open_meal_log', 'calories': 2000},
          currentCalories: currentCalories,
        ),
        isNull,
      );
      expect(
        CoachSuggestion.tryParse(
          {'calories': 2000}, // no type at all
          currentCalories: currentCalories,
        ),
        isNull,
      );
    });

    test('no fields → nothing to change', () {
      expect(
        CoachSuggestion.tryParse(
          {'type': 'target_change', 'title': 'nothing'},
          currentCalories: currentCalories,
        ),
        isNull,
      );
    });

    test('calories beyond ±400 rejected', () {
      for (final kcal in [1599, 2401, 0, -100]) {
        expect(
          CoachSuggestion.tryParse(
            {'type': 'target_change', 'calories': kcal},
            currentCalories: currentCalories,
          ),
          isNull,
          reason: '$kcal should be rejected',
        );
      }
    });

    test('macros out of range / negative rejected', () {
      for (final field in ['proteinG', 'carbsG', 'fatG']) {
        for (final bad in [-1, 501, 9999]) {
          expect(
            CoachSuggestion.tryParse(
              {'type': 'target_change', field: bad},
              currentCalories: currentCalories,
            ),
            isNull,
            reason: '$field=$bad should be rejected',
          );
        }
      }
    });

    test('malformed payloads rejected', () {
      final cases = <Map<String, dynamic>>[
        {'type': 'target_change', 'calories': 'lots'},
        {'type': 'target_change', 'proteinG': true},
        {'type': 'target_change', 'calories': double.nan},
        {'type': 'target_change', 'payload': 'not-a-map'},
      ];
      for (final c in cases) {
        // 'payload': 'not-a-map' is actually tolerated (non-map payload is
        // ignored) but has no valid fields → still null.
        expect(
          CoachSuggestion.tryParse(c, currentCalories: currentCalories),
          isNull,
          reason: '$c should be rejected',
        );
      }
    });

    test('oversized suggestion object rejected (>16 KB)', () {
      final huge = {
        'type': 'target_change',
        'title': 'x' * (coachMaxResponseBytes + 100),
        'calories': 2000,
      };
      expect(
        CoachSuggestion.tryParse(huge, currentCalories: currentCalories),
        isNull,
      );
    });
  });

  group('parseCoachJson', () {
    String envelope(Object? suggestions, {int version = 1}) => jsonEncode({
          'schema_version': version,
          'message': 'Here is my reply.',
          'suggestions': suggestions,
        });

    test('valid reply with valid + invalid suggestions', () {
      final raw = envelope([
        {'type': 'target_change', 'calories': 2100, 'title': 'Bump'},
        {'type': 'unknown_type', 'foo': 1},
        {'type': 'target_change', 'calories': 99999}, // out of bounds
        'garbage',
      ]);
      final r = parseCoachJson(raw, currentCalories: currentCalories);
      expect(r, isA<CoachAssistantReply>());
      final reply = r as CoachAssistantReply;
      expect(reply.message, 'Here is my reply.');
      expect(reply.suggestions, hasLength(1));
      expect(reply.suggestions.single.targetChange.calories, 2100);
    });

    test('empty suggestions list', () {
      final r = parseCoachJson(envelope([]), currentCalories: currentCalories);
      expect(r, isA<CoachAssistantReply>());
      expect((r as CoachAssistantReply).suggestions, isEmpty);
    });

    test('schema_version != 1 → plain message', () {
      for (final raw in [
        envelope([], version: 0),
        envelope([], version: 2),
        jsonEncode({
          'schema_version': '1',
          'message': 'm',
          'suggestions': [],
        }),
        jsonEncode({
          'schema_version': null,
          'message': 'm',
          'suggestions': [],
        }),
      ]) {
        final rr = parseCoachJson(raw, currentCalories: currentCalories);
        expect(rr, isA<CoachPlainMessage>(), reason: 'input: $raw');
      }
    });

    test('fences and surrounding prose tolerated', () {
      final inner = envelope([
        {'type': 'target_change', 'proteinG': 160},
      ]);
      final raw = 'Sure! Here you go:\n```json\n$inner\n```\nHope that helps.';
      final r = parseCoachJson(raw, currentCalories: currentCalories);
      expect(r, isA<CoachAssistantReply>());
      final reply = r as CoachAssistantReply;
      expect(reply.suggestions.single.targetChange.proteinG, 160);
    });

    test('total parse failures → plain message', () {
      final bad = [
        'not json at all',
        '{"schema_version":1,"message":', // truncated
        '[1,2,3]', // valid JSON but not an envelope object
        '{"schema_version":1}', // no message
        '{"schema_version":1,"message":42}', // non-string message
        '',
      ];
      for (final raw in bad) {
        final r = parseCoachJson(raw, currentCalories: currentCalories);
        expect(r, isA<CoachPlainMessage>(), reason: 'input: $raw');
        expect((r as CoachPlainMessage).text, raw);
      }
    });

    test('oversized response → plain message', () {
      final big = 'x' * (coachMaxResponseBytes + 1);
      final r = parseCoachJson(big, currentCalories: currentCalories);
      expect(r, isA<CoachPlainMessage>());
    });

    test('no current target → calorie suggestions dropped, macros kept', () {
      final raw = envelope([
        {'type': 'target_change', 'calories': 2000},
        {'type': 'target_change', 'proteinG': 150},
      ]);
      final r = parseCoachJson(raw, currentCalories: null);
      final reply = r as CoachAssistantReply;
      expect(reply.suggestions, hasLength(1));
      expect(reply.suggestions.single.targetChange.proteinG, 150);
    });

    test('suggestions capped at coachMaxSuggestions', () {
      final many = List.generate(
        coachMaxSuggestions + 5,
        (i) => {'type': 'target_change', 'proteinG': 100 + i},
      );
      final r = parseCoachJson(envelope(many),
          currentCalories: currentCalories);
      expect((r as CoachAssistantReply).suggestions, hasLength(coachMaxSuggestions));
    });
  });

  group('system prompt', () {
    test('contains coach name and safety keywords', () {
      final p = buildSystemPromptV1(coachName: 'Milo');
      expect(p, contains('Milo'));
      expect(p, contains('schema_version'));
      expect(p, contains('target_change'));
      expect(SYSTEM_PROMPT_VERSION, 1);
      for (final kw in [
        'not a substitute for medical care',
        'doctor or dietitian',
        'Never diagnose',
        'unlogged',
        'weigh-in',
        'restriction',
        // plus: brevity contract — short chat replies, tiny briefings,
        // digits for numbers.
        'concise',
        'short sentences',
        'digits',
      ]) {
        expect(p.toLowerCase(), contains(kw.toLowerCase()), reason: kw);
      }
    });

    test('personality appended after safety rules', () {
      final p = buildSystemPromptV1(
        coachName: 'Coach',
        personality: 'Speak like a friendly gym buddy.',
      );
      expect(p, contains('Speak like a friendly gym buddy.'));
      expect(p, contains('style only'));
      expect(
        p.indexOf('safety rules'),
        lessThan(p.indexOf('Speak like a friendly gym buddy.')),
      );
      // empty personality → no personality block
      expect(buildSystemPromptV1(coachName: 'C'), isNot(contains('Personality')));
    });
  });
}

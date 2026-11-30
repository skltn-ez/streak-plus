import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:streak/features/wallet/data/wallet_category.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';

import '../support/app_harness.dart';

Future<WalletController> _controller() async {
  final controller = WalletController();
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  useEmptyStore();

  group('presets', () {
    test('exactly 12 expense + 4 income presets per spec §1', () {
      final expenses =
          walletCategoryPresets.where((p) => !p.isIncome).toList();
      final incomes = walletCategoryPresets.where((p) => p.isIncome).toList();
      expect(expenses, hasLength(12));
      expect(incomes, hasLength(4));
      expect(
        expenses.map((p) => p.id),
        [
          'food',
          'groceries',
          'transport',
          'rent',
          'bills',
          'mobile_internet',
          'shopping',
          'health',
          'education',
          'entertainment',
          'family_gifts',
          'other',
        ],
      );
      expect(incomes.map((p) => p.id), ['salary', 'freelance', 'gift_in', 'other_in']);
      // Spot-check the spec icons.
      expect(walletPresetById('food')!.icon, LucideIcons.utensils);
      expect(walletPresetById('groceries')!.icon, LucideIcons.shoppingCart);
      expect(walletPresetById('transport')!.icon, LucideIcons.bus);
      expect(walletPresetById('rent')!.icon, LucideIcons.home);
      expect(walletPresetById('bills')!.icon, LucideIcons.receipt);
      expect(walletPresetById('mobile_internet')!.icon, LucideIcons.smartphone);
      expect(walletPresetById('shopping')!.icon, LucideIcons.shoppingBag);
      expect(walletPresetById('health')!.icon, LucideIcons.heartPulse);
      expect(walletPresetById('education')!.icon, LucideIcons.graduationCap);
      expect(walletPresetById('entertainment')!.icon, LucideIcons.clapperboard);
      expect(walletPresetById('family_gifts')!.icon, LucideIcons.gift);
      expect(walletPresetById('other')!.icon, LucideIcons.shapes);
      expect(walletPresetById('salary')!.icon, LucideIcons.banknote);
      expect(walletPresetById('freelance')!.icon, LucideIcons.laptop);
      expect(walletPresetById('gift_in')!.icon, LucideIcons.gift);
      expect(walletPresetById('other_in')!.icon, LucideIcons.shapes);
    });

    test('default labels resolve from the plus_wallet_cat_* strings',
        () async {
      final c = await _controller();
      // English fallback is synchronous; the async locale load may replace
      // it — pump a microtask so either way labels are non-empty.
      await Future<void>.delayed(Duration.zero);
      expect(c.expenseCategories, hasLength(12));
      expect(c.incomeCategories, hasLength(4));
      expect(c.expenseCategories.first.id, 'food');
      expect(c.expenseCategories.first.label, isNotEmpty);
      expect(c.categoryById('salary')!.label, isNotEmpty);
      expect(c.categoryById('bogus'), isNull);
    });
  });

  group('prefs', () {
    test('rename override wins; empty label resets to preset', () async {
      final c = await _controller();
      final before = c.categoryById('food')!.label;
      await c.renameCategory('food', '  Khana  ');
      expect(c.categoryById('food')!.label, 'Khana');
      await c.renameCategory('food', '   ');
      expect(c.categoryById('food')!.label, before);
      await expectLater(
        c.renameCategory('bogus', 'X'),
        throwsArgumentError,
      );
      await expectLater(
        c.renameCategory('food', 'x' * 81),
        throwsArgumentError,
      );
    });

    test('hidden categories leave pickers but stay resolvable', () async {
      final c = await _controller();
      await c.setCategoryHidden('rent', true);
      expect(c.expenseCategories.map((cat) => cat.id),
          isNot(contains('rent')));
      expect(c.incomeCategories.map((cat) => cat.id), isNot(contains('rent')));
      final all = c.allCategories.firstWhere((cat) => cat.id == 'rent');
      expect(all.hidden, isTrue);
      expect(c.categoryById('rent'), isNotNull);
      await c.setCategoryHidden('rent', false);
      expect(c.expenseCategories.map((cat) => cat.id), contains('rent'));
      await expectLater(
        c.setCategoryHidden('bogus', true),
        throwsArgumentError,
      );
    });

    test('reorder changes effective order; ties keep preset position',
        () async {
      final c = await _controller();
      await c.reorderCategory('other', 0);
      final ids = c.expenseCategories.map((cat) => cat.id).toList();
      expect(ids.take(2), ['food', 'other']);
      await expectLater(c.reorderCategory('other', -1), throwsArgumentError);
      await expectLater(c.reorderCategory('bogus', 0), throwsArgumentError);
    });

    test('prefs persist across controller instances', () async {
      final first = WalletController();
      await first.renameCategory('transport', 'Commute');
      await first.setCategoryHidden('entertainment', true);
      await first.reorderCategory('bills', 1);
      first.dispose();
      final second = await _controller();
      expect(second.categoryById('transport')!.label, 'Commute');
      expect(second.categoryById('entertainment')!.hidden, isTrue);
      // bills (order 1) sorts before groceries' default? groceries preset
      // index is 1 too — tie keeps preset order: bills idx4 vs groceries
      // idx1 → groceries first. Just assert bills moved up from idx4.
      final ids = second.expenseCategories.map((cat) => cat.id).toList();
      expect(ids.indexOf('bills'), lessThan(4));
    });
  });
}

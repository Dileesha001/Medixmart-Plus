import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/utils/keyboard_shortcuts.dart';

void main() {
  group('MmShortcutCatalog', () {
    test('exposes 19 shortcuts for Admin across 4 categorized groups', () {
      final adminAll = MmShortcutCatalog.visibleForRole(isAdmin: true);
      expect(adminAll.length, 19);

      expect(
        MmShortcutCatalog.byCategory(
          MmShortcutCategory.globalAndSearch,
          isAdmin: true,
        ).length,
        5,
      );
      expect(
        MmShortcutCatalog.byCategory(
          MmShortcutCategory.formsAndDialogs,
          isAdmin: true,
        ).length,
        3,
      );
      expect(
        MmShortcutCatalog.byCategory(
          MmShortcutCategory.workspaceNavigation,
          isAdmin: true,
        ).length,
        9,
      );
      expect(
        MmShortcutCatalog.byCategory(
          MmShortcutCategory.posCheckout,
          isAdmin: true,
        ).length,
        2,
      );

      final customersShortcut =
          adminAll.firstWhere((s) => s.id == 'nav_customers');
      expect(customersShortcut.action, 'Customers');
      expect(customersShortcut.keyComboLabel, 'Alt+7');
      expect(customersShortcut.adminOnly, isFalse);

      final reportsShortcut =
          adminAll.firstWhere((s) => s.id == 'nav_reports');
      expect(reportsShortcut.action, 'Reports');
      expect(reportsShortcut.keyComboLabel, 'Alt+8');
      expect(reportsShortcut.adminOnly, isFalse);

      final adminShortcut = adminAll.firstWhere((s) => s.id == 'nav_admin');
      expect(adminShortcut.action, 'Admin');
      expect(adminShortcut.keyComboLabel, 'Alt+9');
      expect(adminShortcut.adminOnly, isTrue);
    });

    test('hides Admin-only Alt+9 shortcut for Pharmacist sessions (18 total)',
        () {
      final pharmacistAll = MmShortcutCatalog.visibleForRole(isAdmin: false);
      expect(pharmacistAll.length, 18);
      expect(pharmacistAll.any((s) => s.id == 'nav_customers'), isTrue);
      expect(pharmacistAll.any((s) => s.id == 'nav_reports'), isTrue);
      expect(pharmacistAll.any((s) => s.id == 'nav_admin'), isFalse);
      expect(
        MmShortcutCatalog.byCategory(
          MmShortcutCategory.workspaceNavigation,
          isAdmin: false,
        ).length,
        8,
      );
    });

    test('filters accurately by action text, key combo, and keywords', () {
      // Matches Pharmacist View ("search" -> 3 of 18 matches)
      final searchMatches = MmShortcutCatalog.filter('search', isAdmin: false);
      expect(searchMatches.length, 3);
      expect(
        searchMatches.map((s) => s.id).toList(),
        equals(['focus_search', 'quick_search', 'clear_or_close']),
      );

      // Key combo search
      final alt2 = MmShortcutCatalog.filter('Alt+2', isAdmin: true);
      expect(alt2.length, 1);
      expect(alt2.single.id, 'nav_checkout');

      final alt7Pharmacist = MmShortcutCatalog.filter('Alt+7', isAdmin: false);
      expect(alt7Pharmacist.length, 1);
      expect(alt7Pharmacist.single.id, 'nav_customers');

      final alt8Pharmacist = MmShortcutCatalog.filter('Alt+8', isAdmin: false);
      expect(alt8Pharmacist.length, 1);
      expect(alt8Pharmacist.single.id, 'nav_reports');

      final exportSearch = MmShortcutCatalog.filter('export', isAdmin: false);
      expect(exportSearch.length, 1);
      expect(exportSearch.single.id, 'nav_reports');

      // Pharmacist cannot discover hidden Admin shortcut via search
      final adminSearch = MmShortcutCatalog.filter('Alt+9', isAdmin: false);
      expect(adminSearch, isEmpty);

      final adminSearchAsAdmin =
          MmShortcutCatalog.filter('Alt+9', isAdmin: true);
      expect(adminSearchAsAdmin.length, 1);
      expect(adminSearchAsAdmin.single.id, 'nav_admin');
    });

    test('MmShortcutController uses LIFO stack for nested workspace handlers',
        () {
      final controller = MmShortcutController();
      var baseRefreshes = 0;
      var nestedRefreshes = 0;

      final disposeBase = controller.register(
        MmWorkspaceShortcutRegistration(onRefresh: () => baseRefreshes++),
      );
      expect(controller.triggerRefresh(), isTrue);
      expect(baseRefreshes, 1);

      final disposeNested = controller.register(
        MmWorkspaceShortcutRegistration(onRefresh: () => nestedRefreshes++),
      );
      expect(controller.triggerRefresh(), isTrue);
      expect(nestedRefreshes, 1);
      expect(baseRefreshes, 1);

      disposeNested();
      expect(controller.triggerRefresh(), isTrue);
      expect(baseRefreshes, 2);

      disposeBase();
      expect(controller.triggerRefresh(), isFalse);
      controller.dispose();
    });

    test(
      'MmShortcutController declines unattached FocusNodes and tracks pending mutations',
      () {
        final controller = MmShortcutController();
        final detachedNode = FocusNode();
        addTearDown(detachedNode.dispose);

        var saving = false;
        final disposeReg = controller.register(
          MmWorkspaceShortcutRegistration(
            resolveSearchFocusNode: () => detachedNode,
            isMutationPending: () => saving,
          ),
        );

        // Detached FocusNode (context == null) must be declined
        expect(controller.resolveActiveSearchFocusNode(), isNull);
        expect(controller.focusSearch(), isFalse);

        // Pending mutation state syncs synchronously and via ValueNotifier
        expect(controller.hasPendingMutation, isFalse);
        expect(controller.pendingMutationListenable.value, isFalse);

        saving = true;
        controller.refreshPendingMutation();
        expect(controller.hasPendingMutation, isTrue);
        expect(controller.pendingMutationListenable.value, isTrue);

        saving = false;
        controller.refreshPendingMutation();
        expect(controller.hasPendingMutation, isFalse);
        expect(controller.pendingMutationListenable.value, isFalse);

        saving = true;
        controller.refreshPendingMutation();
        expect(controller.hasPendingMutation, isTrue);

        disposeReg();
        expect(controller.hasPendingMutation, isFalse);
        expect(controller.pendingMutationListenable.value, isFalse);
        controller.dispose();
      },
    );
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Categorization groups shown inside the Desktop Keyboard Shortcuts Overlay
/// matching Figma `155:16` and `155:219`.
enum MmShortcutCategory {
  globalAndSearch('GLOBAL & SEARCH'),
  formsAndDialogs('FORMS & DIALOGS'),
  workspaceNavigation('WORKSPACE NAVIGATION'),
  posCheckout('POS CHECKOUT');

  final String headerLabel;
  const MmShortcutCategory(this.headerLabel);
}

/// Immutable descriptor for a desktop keyboard shortcut entry.
class MmShortcutDefinition {
  final String id;
  final String action;
  final String? modifierKey;
  final String primaryKey;
  final MmShortcutCategory category;
  final bool adminOnly;
  final List<String> keywords;

  const MmShortcutDefinition({
    required this.id,
    required this.action,
    this.modifierKey,
    required this.primaryKey,
    required this.category,
    this.adminOnly = false,
    this.keywords = const [],
  });

  /// Canonical key combo string for search matching (e.g. `Ctrl+K`, `F1`).
  String get keyComboLabel =>
      modifierKey == null ? primaryKey : '$modifierKey+$primaryKey';

  bool matchesQuery(String rawQuery) {
    final normalized = rawQuery.trim().toLowerCase();
    if (normalized.isEmpty) return true;

    final compactQuery = normalized.replaceAll(' ', '');
    if (action.toLowerCase().contains(normalized)) return true;
    if (keyComboLabel.toLowerCase().contains(compactQuery)) return true;
    if (primaryKey.toLowerCase() == compactQuery) return true;
    if (modifierKey != null && modifierKey!.toLowerCase() == compactQuery) {
      return true;
    }
    for (final kw in keywords) {
      if (kw.toLowerCase().contains(normalized) ||
          kw.toLowerCase().replaceAll(' ', '').contains(compactQuery)) {
        return true;
      }
    }
    return false;
  }
}

/// Single source of truth for Medixmart Plus desktop keyboard shortcuts
/// (19 total for Admin, 18 for Pharmacist with `Alt+9 Admin` hidden).
abstract final class MmShortcutCatalog {
  static const String pharmacistRbacNotice =
      'Admin-only shortcuts (Alt+9 Administration) are hidden automatically for Pharmacist sessions.';

  static const List<MmShortcutDefinition> all = [
    // Global & Search (5)
    MmShortcutDefinition(
      id: 'focus_search',
      action: 'Focus active screen search',
      modifierKey: 'Ctrl',
      primaryKey: 'K',
      category: MmShortcutCategory.globalAndSearch,
      keywords: ['find', 'filter', 'search', 'ctrl+k'],
    ),
    MmShortcutDefinition(
      id: 'quick_search',
      action: 'Quick search shortcut',
      primaryKey: '/',
      category: MmShortcutCategory.globalAndSearch,
      keywords: ['find', 'search', 'slash'],
    ),
    MmShortcutDefinition(
      id: 'refresh_workspace',
      action: 'Refresh current workspace',
      primaryKey: 'F5',
      category: MmShortcutCategory.globalAndSearch,
      keywords: ['reload', 'sync', 'refresh', 'ctrl+r'],
    ),
    MmShortcutDefinition(
      id: 'clear_or_close',
      action: 'Clear search or close dialog',
      primaryKey: 'Esc',
      category: MmShortcutCategory.globalAndSearch,
      keywords: ['escape', 'cancel', 'dismiss', 'clear', 'search'],
    ),
    MmShortcutDefinition(
      id: 'toggle_overlay',
      action: 'Toggle shortcuts overlay',
      primaryKey: 'F1',
      category: MmShortcutCategory.globalAndSearch,
      keywords: ['help', 'keyboard', 'shortcuts', 'overlay'],
    ),

    // Forms & Dialogs (3)
    MmShortcutDefinition(
      id: 'submit_form',
      action: 'Submit form / confirm',
      modifierKey: 'Ctrl',
      primaryKey: 'Enter',
      category: MmShortcutCategory.formsAndDialogs,
      keywords: ['save', 'confirm', 'submit', 'form', 'dialog'],
    ),
    MmShortcutDefinition(
      id: 'next_field',
      action: 'Next interactive field',
      primaryKey: 'Tab',
      category: MmShortcutCategory.formsAndDialogs,
      keywords: ['focus', 'forward', 'next', 'form'],
    ),
    MmShortcutDefinition(
      id: 'prev_field',
      action: 'Previous interactive field',
      modifierKey: 'Shift',
      primaryKey: 'Tab',
      category: MmShortcutCategory.formsAndDialogs,
      keywords: ['focus', 'back', 'previous', 'form'],
    ),

    // Workspace Navigation (9 Admin / 8 Pharmacist)
    MmShortcutDefinition(
      id: 'nav_dashboard',
      action: 'Live Dashboard',
      modifierKey: 'Alt',
      primaryKey: '1',
      category: MmShortcutCategory.workspaceNavigation,
      keywords: ['home', 'overview', 'dashboard'],
    ),
    MmShortcutDefinition(
      id: 'nav_checkout',
      action: 'POS Checkout',
      modifierKey: 'Alt',
      primaryKey: '2',
      category: MmShortcutCategory.workspaceNavigation,
      keywords: ['pos', 'sale', 'billing', 'checkout'],
    ),
    MmShortcutDefinition(
      id: 'nav_medicines',
      action: 'Medicines & Categories',
      modifierKey: 'Alt',
      primaryKey: '3',
      category: MmShortcutCategory.workspaceNavigation,
      keywords: ['catalog', 'inventory', 'drugs', 'medicines', 'categories'],
    ),
    MmShortcutDefinition(
      id: 'nav_suppliers',
      action: 'Suppliers',
      modifierKey: 'Alt',
      primaryKey: '4',
      category: MmShortcutCategory.workspaceNavigation,
      keywords: ['vendors', 'distributors', 'suppliers'],
    ),
    MmShortcutDefinition(
      id: 'nav_receive_batches',
      action: 'Receive Batches',
      modifierKey: 'Alt',
      primaryKey: '5',
      category: MmShortcutCategory.workspaceNavigation,
      keywords: ['stock', 'batch', 'intake', 'receive'],
    ),
    MmShortcutDefinition(
      id: 'nav_alerts',
      action: 'Alerts Center',
      modifierKey: 'Alt',
      primaryKey: '6',
      category: MmShortcutCategory.workspaceNavigation,
      keywords: ['expiry', 'low stock', 'warnings', 'alerts'],
    ),
    MmShortcutDefinition(
      id: 'nav_customers',
      action: 'Customers',
      modifierKey: 'Alt',
      primaryKey: '7',
      category: MmShortcutCategory.workspaceNavigation,
      keywords: ['customers', 'credit', 'debtors', 'birthdays'],
    ),
    MmShortcutDefinition(
      id: 'nav_reports',
      action: 'Reports',
      modifierKey: 'Alt',
      primaryKey: '8',
      category: MmShortcutCategory.workspaceNavigation,
      keywords: [
        'reports',
        'analytics',
        'export',
        'csv',
        'excel',
        'sales',
        'stock',
      ],
    ),
    MmShortcutDefinition(
      id: 'nav_admin',
      action: 'Admin',
      modifierKey: 'Alt',
      primaryKey: '9',
      category: MmShortcutCategory.workspaceNavigation,
      adminOnly: true,
      keywords: ['administration', 'staff', 'users', 'settings', 'audit', 'admin'],
    ),

    // POS Checkout (2)
    MmShortcutDefinition(
      id: 'pos_complete_sale',
      action: 'Complete sale checkout',
      modifierKey: 'Ctrl',
      primaryKey: 'Enter',
      category: MmShortcutCategory.posCheckout,
      keywords: ['pay', 'bill', 'checkout', 'sale', 'pos'],
    ),
    MmShortcutDefinition(
      id: 'pos_toggle_history',
      action: 'Switch Checkout / History',
      modifierKey: 'Alt',
      primaryKey: 'H',
      category: MmShortcutCategory.posCheckout,
      keywords: ['history', 'sales', 'receipts', 'tab', 'pos'],
    ),
  ];

  /// Returns all shortcuts visible for the active user role.
  static List<MmShortcutDefinition> visibleForRole({required bool isAdmin}) {
    if (isAdmin) return all;
    return all.where((s) => !s.adminOnly).toList(growable: false);
  }

  /// Returns shortcuts grouped by [MmShortcutCategory] in Figma display order.
  static List<MmShortcutDefinition> byCategory(
    MmShortcutCategory category, {
    required bool isAdmin,
  }) {
    return visibleForRole(isAdmin: isAdmin)
        .where((s) => s.category == category)
        .toList(growable: false);
  }

  /// Filters visible shortcuts by action text, key combo, or keywords.
  static List<MmShortcutDefinition> filter(
    String query, {
    required bool isAdmin,
  }) {
    final visible = visibleForRole(isAdmin: isAdmin);
    if (query.trim().isEmpty) return visible;
    return visible.where((s) => s.matchesQuery(query)).toList(growable: false);
  }
}

/// Returns `true` when keyboard focus is currently inside an editable text field
/// so single-character shortcuts (such as `/`) never hijack typing.
bool isEditingTextFocus() {
  final primaryContext = FocusManager.instance.primaryFocus?.context;
  if (primaryContext == null) return false;
  if (primaryContext.widget is EditableText) return true;
  return primaryContext.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// Registration payload provided by the currently mounted workspace screen.
class MmWorkspaceShortcutRegistration {
  final FocusNode? Function()? resolveSearchFocusNode;
  final VoidCallback? onRefresh;
  final VoidCallback? onSubmit;
  final VoidCallback? onTogglePosTab;
  final bool Function()? isMutationPending;

  const MmWorkspaceShortcutRegistration({
    this.resolveSearchFocusNode,
    this.onRefresh,
    this.onSubmit,
    this.onTogglePosTab,
    this.isMutationPending,
  });
}

class _MutationPendingNotifier extends ValueNotifier<bool> {
  _MutationPendingNotifier() : super(false);
  bool get isObserved => hasListeners;
}

/// Lightweight registry owned by the desktop shell so global keyboard shortcuts
/// (`Ctrl+K`, `/`, `F5`, `Ctrl+Enter`, `Alt+H`) work regardless of whether focus
/// sits in the sidebar, header, or workspace body.
class MmShortcutController {
  final List<MmWorkspaceShortcutRegistration> _stack = [];
  final _MutationPendingNotifier _pendingMutationNotifier =
      _MutationPendingNotifier();
  bool _isDisposed = false;

  ValueNotifier<bool> get pendingMutationListenable => _pendingMutationNotifier;

  /// Registers the active workspace's handlers and returns a cleanup callback.
  VoidCallback register(MmWorkspaceShortcutRegistration registration) {
    _stack.add(registration);
    refreshPendingMutation();
    return () {
      _stack.remove(registration);
      refreshPendingMutation();
    };
  }

  /// Whether any currently mounted workspace has an in-flight critical save.
  bool get hasPendingMutation =>
      _stack.any((r) => r.isMutationPending?.call() == true);

  /// Synchronizes [pendingMutationListenable] with [hasPendingMutation], safely
  /// deferring notifications if invoked during a Flutter build/unmount phase.
  void refreshPendingMutation() {
    if (_isDisposed) return;
    final next = hasPendingMutation;
    if (_pendingMutationNotifier.value == next) return;
    if (!_pendingMutationNotifier.isObserved) {
      _pendingMutationNotifier.value = next;
      return;
    }
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_isDisposed) {
          _pendingMutationNotifier.value = hasPendingMutation;
        }
      });
    } else {
      _pendingMutationNotifier.value = next;
    }
  }

  void dispose() {
    _isDisposed = true;
    _pendingMutationNotifier.dispose();
  }

  MmWorkspaceShortcutRegistration? get _active =>
      _stack.isEmpty ? null : _stack.last;

  FocusNode? resolveActiveSearchFocusNode() {
    for (var i = _stack.length - 1; i >= 0; i--) {
      final node = _stack[i].resolveSearchFocusNode?.call();
      if (node != null && node.context != null && node.canRequestFocus) {
        return node;
      }
    }
    return null;
  }

  bool focusSearch() {
    final node = resolveActiveSearchFocusNode();
    if (node == null) return false;
    node.requestFocus();
    return true;
  }

  bool triggerRefresh() {
    final handler = _active?.onRefresh;
    if (handler == null) return false;
    handler();
    return true;
  }

  bool triggerSubmit() {
    final handler = _active?.onSubmit;
    if (handler == null) return false;
    handler();
    return true;
  }

  bool triggerTogglePosTab() {
    final handler = _active?.onTogglePosTab;
    if (handler == null) return false;
    handler();
    return true;
  }
}

/// Exposes [MmShortcutController] to descendant workspace screens.
class MmShortcutScope extends InheritedWidget {
  final MmShortcutController controller;

  const MmShortcutScope({
    super.key,
    required this.controller,
    required super.child,
  });

  static MmShortcutController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<MmShortcutScope>()
        ?.controller;
  }

  @override
  bool updateShouldNotify(covariant MmShortcutScope oldWidget) =>
      controller != oldWidget.controller;
}

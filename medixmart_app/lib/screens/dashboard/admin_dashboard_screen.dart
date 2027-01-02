import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../models/admin_models.dart';
import '../../models/alert_model.dart';
import '../../models/dashboard_models.dart';
import '../../models/medicine_model.dart';
import '../../models/sale_model.dart';
import '../../providers/admin_workspace_provider.dart';
import '../../providers/alert_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/medicine_provider.dart';
import '../../providers/pos_provider.dart';
import '../../providers/staff_user_provider.dart';
import '../../providers/supplier_provider.dart';
import '../../services/api_client.dart';
import '../../services/customer_service.dart';
import '../../services/report_service.dart';
import '../../utils/formatters.dart';
import '../../utils/keyboard_shortcuts.dart';
import '../../widgets/alert_feed_item.dart';
import '../../widgets/brand_emblem.dart';
import '../../widgets/daily_sales_bar.dart';
import '../../widgets/data_table_row.dart';
import '../../widgets/kpi_summary_card.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_feedback_states.dart';
import '../../widgets/mm_pending_request_guard.dart';
import '../../widgets/mm_server_status_banner.dart';
import '../../widgets/mm_shortcut_widgets.dart';
import '../../widgets/mm_shortcuts_overlay_dialog.dart';
import '../../widgets/pos_search_bar.dart';
import '../../widgets/sidebar_nav_item.dart';
import '../administration/staff_security_screen.dart';
import '../alerts/alerts_screen.dart';
import '../credit/outstanding_credit_screen.dart';
import '../customers/customers_screen.dart';
import '../medicines/medicines_screen.dart';
import '../pos/pos_screen.dart';
import '../reports/reports_screen.dart';
import '../suppliers/suppliers_screen.dart';
import '../stock/receive_stock_screen.dart';

/// Responsive width breakpoints for the Medixmart Plus Admin Dashboard.
abstract final class _DashboardBreakpoints {
  static const double desktopSidebar = 1024.0;
  static const double kpiFourCol = 1000.0;
  static const double kpiTwoCol = 560.0;
  static const double analyticsSplit = 960.0;
  static const double headerSingleRow = 960.0;
  static const double compactPadding = 760.0;
  static const double tableMinWidth = 960.0;
}

/// Medixmart Plus Admin Dashboard screen (`46:355`).
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final TextEditingController _searchController;
  final FocusNode _dashboardSearchFocusNode = FocusNode();
  final MmShortcutController _shortcutController = MmShortcutController();
  DashboardProvider? _dashboardProvider;
  ReportService? _fallbackReportService;
  ApiClient? _fallbackReportServiceClient;
  ApiClient? _ownedFallbackReportApiClient;
  bool _pendingOpenAddMedicine = false;
  MedicineModel? _pendingDetailMedicine;
  MedicineModel? _pendingReceiveMedicine;
  bool _dashboardSyncQueued = false;
  bool _isShortcutsOverlayOpen = false;
  bool _pendingSlashFocus = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    HardwareKeyboard.instance.addHandler(_handleDesktopKeyEvent);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dashboardProvider = context.read<DashboardProvider>();
    if (_dashboardProvider != null && _dashboardProvider != dashboardProvider) {
      _dashboardProvider!.stopAutoRefresh();
    }
    _dashboardProvider = dashboardProvider;
    _syncDashboardLifecycle(
      isAuthenticated: context.read<AuthProvider?>()?.isAuthenticated == true,
      isLiveMode: dashboardProvider.isLiveMode,
      selectedNavId: dashboardProvider.selectedNavId,
    );
  }

  void _syncDashboardLifecycle({
    required bool isAuthenticated,
    required bool isLiveMode,
    required String selectedNavId,
  }) {
    final onDashboard = selectedNavId == 'dashboard';
    if (!isAuthenticated || !isLiveMode || !onDashboard) {
      _dashboardProvider?.stopAutoRefresh();
    }

    if (!isAuthenticated || !onDashboard || _dashboardSyncQueued) {
      return;
    }

    _dashboardSyncQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _dashboardSyncQueued = false;
      if (!mounted) return;
      final auth = context.read<AuthProvider?>();
      final dashboard = context.read<DashboardProvider>();
      final alerts = context.read<AlertProvider?>();

      if (auth?.isAuthenticated != true ||
          dashboard.selectedNavId != 'dashboard') {
        dashboard.stopAutoRefresh();
        return;
      }

      if (dashboard.isLiveMode) {
        unawaited(dashboard.ensureLoaded());
        dashboard.startAutoRefresh(onTick: _handleAutoRefreshTick);
      }

      if (alerts != null &&
          !alerts.hasLoadedDashboardPreview &&
          !alerts.isDashboardLoading &&
          alerts.dashboardError == null) {
        unawaited(alerts.ensureDashboardLoaded());
      }
    });
  }

  void _handleAutoRefreshTick() {
    if (!mounted) return;
    final auth = context.read<AuthProvider?>();
    final dashboard = context.read<DashboardProvider>();
    if (auth?.isAuthenticated != true ||
        !dashboard.isLiveMode ||
        dashboard.selectedNavId != 'dashboard') {
      dashboard.stopAutoRefresh();
      return;
    }
    unawaited(dashboard.refresh(silent: true));
    final alerts = context.read<AlertProvider?>();
    if (alerts != null) {
      unawaited(alerts.refreshDashboardPreview());
    }
  }

  Future<void> _handleManualRefresh() async {
    final dashboard = context.read<DashboardProvider>();
    final alerts = context.read<AlertProvider?>();
    final futures = <Future<void>>[];
    if (dashboard.isLiveMode) {
      futures.add(dashboard.refresh());
    }
    if (alerts != null) {
      futures.add(alerts.refreshDashboardPreview());
    }
    if (futures.isNotEmpty) {
      await Future.wait(futures);
    }
  }

  void _handleClearSearch() {
    _searchController.clear();
    context.read<DashboardProvider>().updateSearchQuery('');
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleDesktopKeyEvent);
    _dashboardProvider?.stopAutoRefresh();
    _ownedFallbackReportApiClient?.close();
    _shortcutController.dispose();
    _searchController.dispose();
    _dashboardSearchFocusNode.dispose();
    super.dispose();
  }

  ReportService _resolveReportService(
    BuildContext context,
    DashboardProvider dashboardProvider,
  ) {
    final provided =
        context.read<ReportService?>() ?? dashboardProvider.reportService;
    if (provided != null) {
      return provided;
    }
    final sharedClient = context.read<ApiClient?>();
    if (sharedClient != null) {
      if (_fallbackReportService == null ||
          !identical(_fallbackReportServiceClient, sharedClient)) {
        _fallbackReportServiceClient = sharedClient;
        _fallbackReportService = ReportService(sharedClient);
      }
      return _fallbackReportService!;
    }
    _ownedFallbackReportApiClient ??= ApiClient();
    _fallbackReportService ??= ReportService(_ownedFallbackReportApiClient!);
    return _fallbackReportService!;
  }

  bool _isAdminSession() {
    return context.read<AuthProvider?>()?.user?.isAdmin == true;
  }

  Future<void> _openShortcutsOverlay() async {
    if (!mounted || _isShortcutsOverlayOpen) return;
    final previousFocus = FocusManager.instance.primaryFocus;
    setState(() => _isShortcutsOverlayOpen = true);
    try {
      await showMmShortcutsOverlayDialog(
        context,
        isAdmin: _isAdminSession(),
      );
    } finally {
      if (mounted) {
        setState(() => _isShortcutsOverlayOpen = false);
        if (previousFocus != null && previousFocus.canRequestFocus) {
          previousFocus.requestFocus();
        }
      }
    }
  }

  void _handleActiveWorkspaceRefresh() {
    if (_readCriticalMutationPending()) {
      _showWorkflowFeedback(
        context,
        'Please wait for the current request to complete.',
      );
      return;
    }
    if (_shortcutController.triggerRefresh()) return;
    final navId = context.read<DashboardProvider>().selectedNavId;
    if (navId == 'dashboard') {
      unawaited(_handleManualRefresh());
    }
  }

  bool _handleDesktopKeyEvent(KeyEvent event) {
    if (!mounted) return false;

    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) {
      _pendingSlashFocus = false;
      return false;
    }

    if (event is KeyUpEvent) {
      if (_pendingSlashFocus &&
          event.logicalKey == LogicalKeyboardKey.slash) {
        _pendingSlashFocus = false;
        if (!isEditingTextFocus()) {
          return _focusActiveSearch();
        }
      }
      return false;
    }

    if (event is KeyRepeatEvent) {
      if (_pendingSlashFocus &&
          event.logicalKey == LogicalKeyboardKey.slash) {
        return true;
      }
      return false;
    }

    if (event is! KeyDownEvent) return false;

    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.slash) {
      _pendingSlashFocus = false;
    }
    final hw = HardwareKeyboard.instance;
    final isCtrl = hw.isControlPressed;
    final isAlt = hw.isAltPressed;
    final isShift = hw.isShiftPressed;
    final isMeta = hw.isMetaPressed;

    // F1 (only): open Keyboard Shortcuts Overlay
    if (key == LogicalKeyboardKey.f1 &&
        !isCtrl &&
        !isAlt &&
        !isShift &&
        !isMeta) {
      unawaited(_openShortcutsOverlay());
      return true;
    }

    // Ctrl+K: focus active screen search
    if (key == LogicalKeyboardKey.keyK &&
        isCtrl &&
        !isAlt &&
        !isShift &&
        !isMeta) {
      return _focusActiveSearch();
    }

    // '/' outside editable text fields: consume keydown and focus search on
    // keyup so Web / Windows WM_CHAR never leaks '/' into the focused input.
    if (key == LogicalKeyboardKey.slash &&
        !isCtrl &&
        !isAlt &&
        !isShift &&
        !isMeta &&
        !isEditingTextFocus()) {
      if (_hasFocusableSearch()) {
        _pendingSlashFocus = true;
        return true;
      }
      return false;
    }

    // F5 or Ctrl+R: refresh active workspace
    if ((key == LogicalKeyboardKey.f5 &&
            !isCtrl &&
            !isAlt &&
            !isShift &&
            !isMeta) ||
        (key == LogicalKeyboardKey.keyR &&
            isCtrl &&
            !isAlt &&
            !isShift &&
            !isMeta)) {
      _handleActiveWorkspaceRefresh();
      return true;
    }

    // Ctrl+Enter: submit active workspace action (e.g. POS checkout / Receive Stock)
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        isCtrl &&
        !isAlt &&
        !isShift &&
        !isMeta) {
      return _shortcutController.triggerSubmit();
    }

    // Alt+1..9: switch authorized workspace modules; Alt+H: toggle POS Checkout/History
    if (isAlt && !isCtrl && !isShift && !isMeta) {
      if (key == LogicalKeyboardKey.digit1 ||
          key == LogicalKeyboardKey.numpad1) {
        _selectNavItem('dashboard');
        return true;
      }
      if (key == LogicalKeyboardKey.digit2 ||
          key == LogicalKeyboardKey.numpad2) {
        _selectNavItem('checkout');
        return true;
      }
      if (key == LogicalKeyboardKey.digit3 ||
          key == LogicalKeyboardKey.numpad3) {
        _selectNavItem('medicines');
        return true;
      }
      if (key == LogicalKeyboardKey.digit4 ||
          key == LogicalKeyboardKey.numpad4) {
        _selectNavItem('suppliers');
        return true;
      }
      if (key == LogicalKeyboardKey.digit5 ||
          key == LogicalKeyboardKey.numpad5) {
        _selectNavItem('receive_batches');
        return true;
      }
      if (key == LogicalKeyboardKey.digit6 ||
          key == LogicalKeyboardKey.numpad6) {
        _selectNavItem('alerts');
        return true;
      }
      if (key == LogicalKeyboardKey.digit7 ||
          key == LogicalKeyboardKey.numpad7) {
        _selectNavItem('customers');
        return true;
      }
      if (key == LogicalKeyboardKey.digit8 ||
          key == LogicalKeyboardKey.numpad8) {
        _selectNavItem('reports');
        return true;
      }
      if (key == LogicalKeyboardKey.digit9 ||
          key == LogicalKeyboardKey.numpad9) {
        if (!_isAdminSession()) return false;
        _selectNavItem('administration');
        return true;
      }
      if (key == LogicalKeyboardKey.keyH) {
        final navId = context.read<DashboardProvider>().selectedNavId;
        if (navId == 'checkout') {
          return _shortcutController.triggerTogglePosTab();
        }
      }
    }

    return false;
  }

  bool _hasFocusableSearch() {
    if (_shortcutController.resolveActiveSearchFocusNode() != null) {
      return true;
    }
    final navId = context.read<DashboardProvider>().selectedNavId;
    return navId == 'dashboard' &&
        _dashboardSearchFocusNode.context != null &&
        _dashboardSearchFocusNode.canRequestFocus;
  }

  bool _focusActiveSearch() {
    if (_shortcutController.focusSearch()) return true;
    final navId = context.read<DashboardProvider>().selectedNavId;
    if (navId == 'dashboard' &&
        _dashboardSearchFocusNode.context != null &&
        _dashboardSearchFocusNode.canRequestFocus) {
      _dashboardSearchFocusNode.requestFocus();
      return true;
    }
    return false;
  }

  void _showWorkflowFeedback(BuildContext context, String actionLabel) {
    showMmSnackBar(
      context,
      actionLabel,
      duration: const Duration(seconds: 2),
    );
  }

  bool _readCriticalMutationPending() {
    final pos = context.read<PosProvider?>();
    final auth = context.read<AuthProvider?>();
    final adminWs = context.read<AdminWorkspaceProvider?>();
    return pos?.isSubmittingSale == true ||
        auth?.isChangingPassword == true ||
        adminWs?.isSavingSettings == true ||
        adminWs?.isRunningJobAction == true ||
        _shortcutController.hasPendingMutation;
  }

  void _handleServerReconnected() {
    if (!mounted) return;
    _showWorkflowFeedback(context, 'Reconnected to pharmacy server.');
    final navId = context.read<DashboardProvider>().selectedNavId;
    switch (navId) {
      case 'dashboard':
        unawaited(_handleManualRefresh());
      case 'medicines':
        final med = context.read<MedicineProvider?>();
        if (med != null) {
          if (med.errorMessage != null || !med.hasLoadedOnce) {
            unawaited(med.refresh());
          }
          if (med.categoriesError != null || med.categories.isEmpty) {
            unawaited(med.loadCategories());
          }
        }
      case 'receive_batches':
        final stockMedicines = context.read<MedicineProvider?>();
        final stockSuppliers = context.read<SupplierProvider?>();
        unawaited(stockMedicines?.ensureSelectableLoaded(forceRefresh: true));
        unawaited(stockSuppliers?.ensureSelectableLoaded(forceRefresh: true));
      case 'suppliers':
        final sup = context.read<SupplierProvider?>();
        if (sup != null && (sup.errorMessage != null || !sup.hasLoadedOnce)) {
          unawaited(sup.refresh());
        }
      case 'alerts':
        final alerts = context.read<AlertProvider?>();
        if (alerts != null &&
            (alerts.errorMessage != null || !alerts.hasLoadedOnce)) {
          unawaited(alerts.refresh());
        }
      case 'customers':
      case 'reports':
        _shortcutController.triggerRefresh();
      case 'checkout':
        final pos = context.read<PosProvider?>();
        if (pos != null) {
          if (pos.catalogError != null || !pos.hasLoadedCatalog) {
            unawaited(pos.refreshCatalog());
          }
          if (pos.activeTab == PosWorkspaceTab.history &&
              (pos.historyError != null || !pos.hasLoadedHistory)) {
            unawaited(pos.refreshHistory());
          }
        }
      case 'administration':
        final authUser = context.read<AuthProvider?>()?.user;
        if (authUser?.isAdmin == true) {
          final staff = context.read<StaffUserProvider?>();
          if (staff != null &&
              (staff.errorMessage != null || !staff.hasLoadedOnce)) {
            unawaited(staff.refresh());
          }
          final ws = context.read<AdminWorkspaceProvider?>();
          if (ws != null) {
            if (ws.settingsError != null || !ws.hasLoadedSettings) {
              unawaited(ws.refreshSettings());
            }
            if (ws.auditLogsError != null || !ws.hasLoadedAuditLogs) {
              unawaited(ws.refreshAuditLogs());
            }
            if (ws.jobsError != null ||
                (ws.activeTab == AdminWorkspaceTab.scheduledJobs &&
                    !ws.hasLoadedJobs)) {
              unawaited(ws.refreshJobsStatus());
            }
          }
        }
    }
  }

  void _selectNavItem(String navId) {
    final dashboard = context.read<DashboardProvider>();
    final previousNavId = dashboard.selectedNavId;
    if (navId != previousNavId && _readCriticalMutationPending()) {
      _showWorkflowFeedback(
        context,
        'Please wait for the current request to complete.',
      );
      return;
    }
    if (navId != 'dashboard') {
      dashboard.stopAutoRefresh();
    } else if (previousNavId == 'alerts' ||
        previousNavId == 'medicines' ||
        previousNavId == 'receive_batches' ||
        previousNavId == 'customers') {
      dashboard.markDirty();
    }
    dashboard.selectNavItem(navId);
  }

  void _handleNavTap(SidebarNavItemData item, {required bool closeDrawer}) {
    if (closeDrawer) {
      Navigator.of(context).maybePop();
    }
    final currentNavId = context.read<DashboardProvider>().selectedNavId;
    if (item.id != currentNavId && _readCriticalMutationPending()) {
      _showWorkflowFeedback(
        context,
        'Please wait for the current request to complete.',
      );
      return;
    }
    if (item.id == 'dashboard' ||
        item.id == 'checkout' ||
        item.id == 'medicines' ||
        item.id == 'suppliers' ||
        item.id == 'customers' ||
        item.id == 'receive_batches' ||
        item.id == 'alerts' ||
        item.id == 'reports') {
      _selectNavItem(item.id);
      return;
    }
    _showWorkflowFeedback(context, '${item.label} module is coming soon.');
  }

  void _openPosCheckout({PosWorkspaceTab tab = PosWorkspaceTab.checkout}) {
    context.read<PosProvider?>()?.setActiveTab(tab);
    _selectNavItem('checkout');
  }

  void _openPosHistoryWithFilters({
    SalePaymentType? paymentType,
    SalePaymentStatus? paymentStatus,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) {
    final posProvider = context.read<PosProvider?>();
    if (posProvider != null) {
      unawaited(
        posProvider.openHistoryWithFilters(
          paymentType: paymentType,
          paymentStatus: paymentStatus,
          dateFrom: dateFrom,
          dateTo: dateTo,
        ),
      );
    }
    _selectNavItem('checkout');
  }

  void _openAlertsWithFilter(AlertType type) {
    final alertProvider = context.read<AlertProvider?>();
    if (alertProvider != null) {
      unawaited(alertProvider.applyQuickFilter(type: type));
    }
    _selectNavItem('alerts');
  }

  void _openAdministration({required bool closeDrawer}) {
    if (closeDrawer) {
      Navigator.of(context).maybePop();
    }
    _selectNavItem('administration');
  }

  Future<void> _openOutstandingCredit() async {
    final dashboard = context.read<DashboardProvider>();
    final providedService =
        context.read<CustomerService?>() ?? dashboard.customerService;
    final sharedClient =
        providedService == null ? context.read<ApiClient?>() : null;
    final service = providedService ??
        (sharedClient != null ? CustomerService(sharedClient) : null);
    if (service == null) {
      _selectNavItem('customers');
      return;
    }

    var paymentRecorded = false;
    dashboard.stopAutoRefresh();
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => OutstandingCreditScreen(
            service: service,
            onPaymentRecorded: () {
              paymentRecorded = true;
              dashboard.markDirty();
            },
          ),
        ),
      );
    } finally {
      if (mounted &&
          context.read<AuthProvider?>()?.isAuthenticated == true &&
          dashboard.selectedNavId == 'dashboard' &&
          dashboard.isLiveMode) {
        dashboard.startAutoRefresh(onTick: _handleAutoRefreshTick);
        if (paymentRecorded || dashboard.isDirty) {
          unawaited(dashboard.refresh(silent: true));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dashboardProvider =
        context.select<DashboardProvider, DashboardProvider>(
      (provider) => provider,
    );
    if (_dashboardProvider != null && _dashboardProvider != dashboardProvider) {
      _dashboardProvider!.stopAutoRefresh();
    }
    _dashboardProvider = dashboardProvider;

    final selectedNavId = context.select<DashboardProvider, String>(
      (provider) => provider.selectedNavId,
    );
    final isLiveMode = context.select<DashboardProvider, bool>(
      (provider) => provider.isLiveMode,
    );
    final authProvider = context.watch<AuthProvider?>();
    final isAuthenticated = authProvider?.isAuthenticated == true;
    final authUser = authProvider?.user;
    final showAddMedicine = authUser?.isPharmacist != true;

    final isCriticalPending = context.select<PosProvider?, bool>(
          (provider) => provider?.isSubmittingSale == true,
        ) ||
        context.select<AuthProvider?, bool>(
          (provider) => provider?.isChangingPassword == true,
        ) ||
        context.select<AdminWorkspaceProvider?, bool>(
          (provider) =>
              provider?.isSavingSettings == true ||
              provider?.isRunningJobAction == true,
        );

    _syncDashboardLifecycle(
      isAuthenticated: isAuthenticated,
      isLiveMode: isLiveMode,
      selectedNavId: selectedNavId,
    );

    return MmShortcutScope(
      controller: _shortcutController,
      child: ValueListenableBuilder<bool>(
        valueListenable: _shortcutController.pendingMutationListenable,
        builder: (context, workspaceMutationPending, child) {
          return MmPendingRequestGuard(
            isPending: isCriticalPending || workspaceMutationPending,
            pendingMessage: 'Please wait for the current request to complete.',
            child: child!,
          );
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showPermanentSidebar =
                constraints.maxWidth >= _DashboardBreakpoints.desktopSidebar;

            final Widget mainArea;
            if (selectedNavId == 'checkout') {
              mainArea = PosScreen(
                showMenuButton: !showPermanentSidebar,
                onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
              );
            } else if (selectedNavId == 'medicines') {
              mainArea = MedicinesScreen(
                showMenuButton: !showPermanentSidebar,
                onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
                openCreateOnMount: _pendingOpenAddMedicine,
                onCreateDialogHandled: () {
                  if (mounted && _pendingOpenAddMedicine) {
                    setState(() => _pendingOpenAddMedicine = false);
                  }
                },
                initialDetailMedicine: _pendingDetailMedicine,
                onInitialDetailHandled: () {
                  if (mounted && _pendingDetailMedicine != null) {
                    setState(() => _pendingDetailMedicine = null);
                  }
                },
                onReceiveBatch: (medicine) {
                  if (_readCriticalMutationPending()) {
                    _showWorkflowFeedback(
                      context,
                      'Please wait for the current request to complete.',
                    );
                    return;
                  }
                  setState(() => _pendingReceiveMedicine = medicine);
                  _selectNavItem('receive_batches');
                },
              );
            } else if (selectedNavId == 'receive_batches') {
              mainArea = ReceiveStockScreen(
                showMenuButton: !showPermanentSidebar,
                onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
                initialMedicine: _pendingReceiveMedicine,
                onInitialMedicineHandled: () {
                  if (mounted && _pendingReceiveMedicine != null) {
                    setState(() => _pendingReceiveMedicine = null);
                  }
                },
              );
            } else if (selectedNavId == 'suppliers') {
              mainArea = SuppliersScreen(
                showMenuButton: !showPermanentSidebar,
                onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
              );
            } else if (selectedNavId == 'customers') {
              mainArea = CustomersScreen(
                showMenuButton: !showPermanentSidebar,
                onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
              );
            } else if (selectedNavId == 'alerts') {
              mainArea = AlertsScreen(
                showMenuButton: !showPermanentSidebar,
                onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
              );
            } else if (selectedNavId == 'reports') {
              mainArea = ReportsScreen(
                service: _resolveReportService(context, dashboardProvider),
                showMenuButton: !showPermanentSidebar,
                onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
              );
            } else if (selectedNavId == 'administration') {
              mainArea = StaffSecurityScreen(
                showMenuButton: !showPermanentSidebar,
                onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
              );
            } else {
              mainArea = _DashboardMainArea(
                searchController: _searchController,
                searchFocusNode: _dashboardSearchFocusNode,
                showShortcutHint: showPermanentSidebar,
                isAuthenticated: isAuthenticated,
                showMenuButton: !showPermanentSidebar,
                showAddMedicine: showAddMedicine,
                onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
                onRefresh: _handleManualRefresh,
                onRetryDashboard: () => unawaited(
                  context.read<DashboardProvider>().refresh(),
                ),
                onClearSearch: _handleClearSearch,
                onNewSale: () =>
                    _openPosCheckout(tab: PosWorkspaceTab.checkout),
                onViewAllAlerts: () => _selectNavItem('alerts'),
                onViewSalesReport: () => _selectNavItem('reports'),
                onKpiTap: (metric) {
                  if (metric == KpiMetricType.todaySales) {
                    final today = context
                        .read<DashboardProvider>()
                        .businessToday;
                    _openPosHistoryWithFilters(
                      dateFrom: today,
                      dateTo: today,
                    );
                  } else if (metric == KpiMetricType.lowStock) {
                    _openAlertsWithFilter(AlertType.lowStock);
                  } else if (metric == KpiMetricType.expiring7M) {
                    _openAlertsWithFilter(AlertType.expiryWarning);
                  } else if (metric == KpiMetricType.creditDue) {
                    final dashboard = context.read<DashboardProvider>();
                    if (dashboard.usesCustomerCreditLedger) {
                      unawaited(_openOutstandingCredit());
                    } else {
                      _openPosHistoryWithFilters(
                        paymentStatus: dashboard.preferredCreditDrilldownStatus,
                      );
                    }
                  }
                },
                onWatchlistRowTap: (item) {
                  if (_readCriticalMutationPending()) {
                    _showWorkflowFeedback(
                      context,
                      'Please wait for the current request to complete.',
                    );
                    return;
                  }
                  final dashboard = context.read<DashboardProvider>();
                  final medProvider = context.read<MedicineProvider?>();
                  MedicineModel? resolved;
                  if (item.medicineId != null) {
                    for (final med in dashboard.watchlistMedicines) {
                      if (med.id == item.medicineId) {
                        resolved = med;
                        break;
                      }
                    }
                    resolved ??= medProvider?.findById(item.medicineId);
                  }
                  if (resolved != null) {
                    setState(() => _pendingDetailMedicine = resolved);
                  }
                  _selectNavItem('medicines');
                },
                onReceiveBatch: () => _selectNavItem('receive_batches'),
                onAddMedicine: () {
                  setState(() => _pendingOpenAddMedicine = true);
                  _selectNavItem('medicines');
                },
              );
            }

            final Widget contentWithBanner = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MmServerStatusBanner(onReconnected: _handleServerReconnected),
                Expanded(child: mainArea),
              ],
            );

            return Scaffold(
              key: _scaffoldKey,
              backgroundColor: MmColors.bgCanvas,
              drawer: showPermanentSidebar
                  ? null
                  : Drawer(
                      width: 260,
                      backgroundColor: MmColors.bgSurface,
                      shape: const RoundedRectangleBorder(),
                      child: SafeArea(
                        child: _DashboardSidebar(
                          isDrawer: true,
                          showShortcutsTrigger: false,
                          isShortcutsOverlayOpen: _isShortcutsOverlayOpen,
                          onOpenShortcuts: () =>
                              unawaited(_openShortcutsOverlay()),
                          onNavTap: (item) =>
                              _handleNavTap(item, closeDrawer: true),
                          onAccountTap: () =>
                              _openAdministration(closeDrawer: true),
                        ),
                      ),
                    ),
              body: SafeArea(
                child: showPermanentSidebar
                    ? FocusTraversalGroup(
                        policy: OrderedTraversalPolicy(),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FocusTraversalOrder(
                              order: const NumericFocusOrder(1),
                              child: FocusTraversalGroup(
                                policy: OrderedTraversalPolicy(),
                                child: _DashboardSidebar(
                                  showShortcutsTrigger: true,
                                  isShortcutsOverlayOpen:
                                      _isShortcutsOverlayOpen,
                                  onOpenShortcuts: () =>
                                      unawaited(_openShortcutsOverlay()),
                                  onNavTap: (item) =>
                                      _handleNavTap(item, closeDrawer: false),
                                  onAccountTap: () =>
                                      _openAdministration(closeDrawer: false),
                                ),
                              ),
                            ),
                            Expanded(
                              child: FocusTraversalOrder(
                                order: const NumericFocusOrder(2),
                                child: FocusTraversalGroup(
                                  policy: OrderedTraversalPolicy(),
                                  child: contentWithBanner,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : contentWithBanner,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Left sidebar (`46:356`): Brand header, 8 navigation items, desktop
/// shortcuts trigger (`156:189`), and Admin User footer.
class _DashboardSidebar extends StatelessWidget {
  final bool isDrawer;
  final bool showShortcutsTrigger;
  final bool isShortcutsOverlayOpen;
  final VoidCallback onOpenShortcuts;
  final ValueChanged<SidebarNavItemData> onNavTap;
  final VoidCallback onAccountTap;

  const _DashboardSidebar({
    this.isDrawer = false,
    required this.showShortcutsTrigger,
    required this.isShortcutsOverlayOpen,
    required this.onOpenShortcuts,
    required this.onNavTap,
    required this.onAccountTap,
  });

  @override
  Widget build(BuildContext context) {
    final dashboardProvider = context.watch<DashboardProvider>();
    final alertProvider = context.watch<AlertProvider?>();
    final authUser = context.watch<AuthProvider?>()?.user;

    final userInitials =
        authUser?.initials ?? AdminDashboardDefaults.adminInitials;
    final userName = authUser?.displayName ?? AdminDashboardDefaults.adminName;
    final userRole = authUser?.roleLabel ?? AdminDashboardDefaults.adminRole;
    final workspaceBadge =
        authUser?.isPharmacist == true ? 'PHARMACIST' : 'ADMIN';

    return Container(
      width: 260,
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.lg,
        vertical: MmSpacing.xl,
      ),
      decoration: const BoxDecoration(
        color: MmColors.bgSurface,
        border: Border(
          right: BorderSide(
            color: MmColors.borderDefault,
            width: MmElevation.strokeThin,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Brand (`46:358`)
          Padding(
            padding: const EdgeInsets.only(
              top: MmSpacing.xs,
              bottom: MmSpacing.sm,
              left: MmSpacing.xs,
              right: MmSpacing.xs,
            ),
            child: Row(
              children: [
                const BrandEmblem(size: 36),
                const SizedBox(width: MmSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Medixmart Plus',
                        style: MmTypography.headingH4,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: MmSpacing.xxs),
                      Text(
                        workspaceBadge,
                        style: MmTypography.labelSmall.copyWith(
                          color: MmColors.textBrand,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: MmSpacing.xl),

          // Scrollable Navigation List (`46:363`)
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0;
                      i < dashboardProvider.navItems.length;
                      i++) ...[
                    if (i > 0) const SizedBox(height: MmSpacing.xs),
                    SidebarNavItem(
                      label: dashboardProvider.navItems[i].label,
                      iconAsset: dashboardProvider.navItems[i].iconAsset,
                      badgeCount: (dashboardProvider.navItems[i].id ==
                                  'alerts' &&
                              ((alertProvider != null &&
                                      alertProvider.hasLoadedDashboardPreview &&
                                      alertProvider.summary != null) ||
                                  dashboardProvider.isLiveMode))
                          ? (alertProvider?.summary != null &&
                                  alertProvider!.summary!.totalActive > 0
                              ? alertProvider.summary!.totalActive
                              : null)
                          : dashboardProvider.navItems[i].badgeCount,
                      isActive: dashboardProvider.selectedNavId ==
                          dashboardProvider.navItems[i].id,
                      onTap: () => onNavTap(dashboardProvider.navItems[i]),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: MmSpacing.md),

          if (showShortcutsTrigger) ...[
            MmSidebarShortcutsTrigger(
              onPressed: onOpenShortcuts,
              isOverlayOpen: isShortcutsOverlayOpen,
            ),
            const SizedBox(height: MmSpacing.md),
          ],

          // Admin User (`46:424` / Active `66:143`)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: MmSpacing.md),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: MmColors.borderDefault,
                  width: MmElevation.strokeThin,
                ),
              ),
            ),
            child: Builder(
              builder: (context) {
                final isAccountActive =
                    dashboardProvider.selectedNavId == 'administration';
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MmSpacing.sm,
                    vertical: MmSpacing.sm,
                  ),
                  decoration: isAccountActive
                      ? BoxDecoration(
                          color: MmColors.bgBrandSubtle,
                          borderRadius: BorderRadius.circular(MmRadius.md),
                          border: Border.all(
                            color: MmColors.borderBrand,
                            width: MmElevation.strokeThin,
                          ),
                        )
                      : null,
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          key: const Key('sidebar_account_button'),
                          onTap: onAccountTap,
                          borderRadius: BorderRadius.circular(MmRadius.sm),
                          child: Row(
                            children: [
                              // Avatar (`46:425` / Active `66:145`)
                              Container(
                                width: 34,
                                height: 34,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: isAccountActive
                                      ? MmColors.bgBrand
                                      : MmColors.bgBrandSubtle,
                                  shape: BoxShape.circle,
                                  border: isAccountActive
                                      ? null
                                      : Border.all(
                                          color: MmColors.borderBrand,
                                          width: MmElevation.strokeThin,
                                        ),
                                ),
                                child: Text(
                                  userInitials,
                                  style: MmTypography.labelSmall.copyWith(
                                    color: isAccountActive
                                        ? MmColors.textOnBrand
                                        : MmColors.textBrand,
                                  ),
                                ),
                              ),
                              const SizedBox(width: MmSpacing.sm),
                              // User Details (`46:427` / Active `66:147`)
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      userName,
                                      style: MmTypography.labelMedium.copyWith(
                                        color: isAccountActive
                                            ? MmColors.textBrand
                                            : MmColors.textPrimary,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: MmSpacing.xxs),
                                    Text(
                                      userRole,
                                      style: MmTypography.bodySmall.copyWith(
                                        color: MmColors.textSecondary,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              if (isAccountActive) ...[
                                const SizedBox(width: MmSpacing.xs),
                                SvgPicture.asset(
                                  AppAssets.iconSettings,
                                  width: 16,
                                  height: 16,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: MmSpacing.xs),
                      IconButton(
                        key: const Key('sidebar_logout_button'),
                        tooltip: 'Sign out',
                        onPressed: () {
                          context.read<AuthProvider?>()?.logout();
                        },
                        icon: const Icon(
                          Icons.logout_rounded,
                          size: 18,
                          color: MmColors.textSecondary,
                        ),
                        style: IconButton.styleFrom(
                          minimumSize: isDrawer
                              ? const Size(48, 48)
                              : const Size(32, 32),
                          padding: EdgeInsets.zero,
                          tapTargetSize: isDrawer
                              ? MaterialTapTargetSize.padded
                              : MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Main content area (`46:430` / Live `107:73` & `107:414`): Top Header and scrollable Dashboard Body.
class _DashboardMainArea extends StatelessWidget {
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final bool showShortcutHint;
  final bool isAuthenticated;
  final bool showMenuButton;
  final bool showAddMedicine;
  final VoidCallback onOpenDrawer;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetryDashboard;
  final VoidCallback onClearSearch;
  final VoidCallback onNewSale;
  final VoidCallback onViewAllAlerts;
  final VoidCallback? onViewSalesReport;
  final ValueChanged<KpiMetricType>? onKpiTap;
  final ValueChanged<InventoryWatchlistItemData> onWatchlistRowTap;
  final VoidCallback onReceiveBatch;
  final VoidCallback onAddMedicine;

  const _DashboardMainArea({
    required this.searchController,
    required this.searchFocusNode,
    required this.showShortcutHint,
    required this.isAuthenticated,
    required this.showMenuButton,
    this.showAddMedicine = true,
    required this.onOpenDrawer,
    required this.onRefresh,
    required this.onRetryDashboard,
    required this.onClearSearch,
    required this.onNewSale,
    required this.onViewAllAlerts,
    this.onViewSalesReport,
    this.onKpiTap,
    required this.onWatchlistRowTap,
    required this.onReceiveBatch,
    required this.onAddMedicine,
  });

  @override
  Widget build(BuildContext context) {
    final dashboardProvider = context.watch<DashboardProvider>();
    final alertProvider = context.watch<AlertProvider?>();
    final isLiveMode = dashboardProvider.isLiveMode;
    final hasLiveAlerts = alertProvider != null &&
        alertProvider.hasLoadedDashboardPreview &&
        alertProvider.summary != null;

    final List<KpiCardData> effectiveKpiCards;
    final String recentAlertsActionLabel;
    final List<AlertItemData> recentAlerts;

    if (isLiveMode) {
      effectiveKpiCards = dashboardProvider.buildLiveKpiCards(
        alertSummary: alertProvider?.summary,
      );
      if (hasLiveAlerts) {
        final s = alertProvider.summary!;
        recentAlertsActionLabel = 'View all (${s.totalActive})';
        recentAlerts = alertProvider.dashboardPreviewAlerts
            .map((a) => a.toDashboardAlertItem())
            .toList(growable: false);
      } else if (alertProvider == null &&
          dashboardProvider.activeAlertSnapshot.isNotEmpty) {
        recentAlertsActionLabel =
            'View all (${dashboardProvider.activeAlertSnapshot.length})';
        recentAlerts = dashboardProvider.activeAlertSnapshot
            .take(AlertProvider.dashboardPreviewLimit)
            .map((a) => a.toDashboardAlertItem())
            .toList(growable: false);
      } else {
        recentAlertsActionLabel = 'View all';
        recentAlerts = const [];
      }
    } else if (hasLiveAlerts) {
      final s = alertProvider.summary!;
      effectiveKpiCards = dashboardProvider.kpiCards.map((card) {
        if (card.metric == KpiMetricType.lowStock) {
          return KpiCardData(
            metric: card.metric,
            title: card.title,
            value:
                '${MmFormatters.twoDigitCount(s.lowStockCount)} ${s.lowStockCount == 1 ? 'Item' : 'Items'}',
            subtitle: card.subtitle,
          );
        }
        if (card.metric == KpiMetricType.expiring7M) {
          return KpiCardData(
            metric: card.metric,
            title: card.title,
            value:
                '${MmFormatters.twoDigitCount(s.expiringSoonCount)} ${s.expiringSoonCount == 1 ? 'Batch' : 'Batches'}',
            subtitle: s.expiredCount > 0
                ? '${s.expiredCount} expired · Eligible for return'
                : 'Eligible for supplier return',
          );
        }
        return card;
      }).toList(growable: false);
      recentAlertsActionLabel = 'View all (${s.totalActive})';
      recentAlerts = alertProvider.dashboardPreviewAlerts
          .map((a) => a.toDashboardAlertItem())
          .toList(growable: false);
    } else {
      effectiveKpiCards = dashboardProvider.kpiCards;
      recentAlertsActionLabel = AdminDashboardDefaults.recentAlertsActionLabel;
      recentAlerts = dashboardProvider.recentAlerts;
    }

    final watchlistItems = isLiveMode
        ? dashboardProvider.buildLiveWatchlistItems(
            activeAlerts: dashboardProvider.hasLoadedAlertSnapshot
                ? null
                : alertProvider?.activeAlertsSnapshot,
          )
        : dashboardProvider.filteredWatchlistItems;

    final isRefreshDisabled =
        dashboardProvider.isBusy || (alertProvider?.isDashboardLoading ?? false);
    final showRefreshProgressBar = isLiveMode &&
        (dashboardProvider.isRefreshing ||
            (alertProvider?.isDashboardLoading == true &&
                alertProvider?.hasLoadedDashboardPreview == true));
    final showFreshnessPill = isLiveMode &&
        (dashboardProvider.lastUpdatedAt != null ||
            dashboardProvider.isRefreshing);
    final freshnessLabel = dashboardProvider.isRefreshing
        ? 'Refreshing...'
        : 'Updated ${dashboardProvider.formattedLastUpdatedAt ?? ''}';

    final showInitialLoading = isLiveMode &&
        (dashboardProvider.isInitialLoading ||
            (isAuthenticated &&
                !dashboardProvider.hasLoadedSales &&
                !dashboardProvider.hasLoadedWatchlist &&
                !dashboardProvider.hasLoadedCredit &&
                !dashboardProvider.hasLoadedStock &&
                dashboardProvider.salesError == null &&
                dashboardProvider.watchlistError == null &&
                dashboardProvider.creditError == null &&
                dashboardProvider.stockError == null));

    final isAlertsInitialLoading = isLiveMode &&
        alertProvider != null &&
        alertProvider.isDashboardLoading &&
        !alertProvider.hasLoadedDashboardPreview;
    final alertsError = isLiveMode ? alertProvider?.dashboardError : null;
    final hasLoadedAlerts = alertProvider?.hasLoadedDashboardPreview ?? false;

    final salesTotalLabel = isLiveMode && !dashboardProvider.hasLoadedSales
        ? '—'
        : dashboardProvider.formattedSevenDayTotal;

    return LayoutBuilder(
      builder: (context, constraints) {
        final areaWidth = constraints.maxWidth;
        final isCompact = areaWidth < _DashboardBreakpoints.compactPadding;
        final horizontalPadding = isCompact ? MmSpacing.lg : MmSpacing.xxxl;
        final bodyContentWidth =
            math.max(0.0, areaWidth - (horizontalPadding * 2));
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final effectiveHeaderSingleRow = _DashboardBreakpoints.headerSingleRow *
            (textScale > 1.0 ? textScale : 1.0);
        final singleRowHeader = areaWidth >= effectiveHeaderSingleRow;
        final useMobileWatchlistCards = isCompact;
        final showWatchlistScrollHint =
            !useMobileWatchlistCards &&
                areaWidth < _DashboardBreakpoints.tableMinWidth;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Header (`46:431` / Live `107:73` & `107:414`)
            FocusTraversalOrder(
              order: const NumericFocusOrder(1),
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Stack(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(
                        horizontal: horizontalPadding,
                        vertical: MmSpacing.lg,
                      ),
                      decoration: const BoxDecoration(
                        color: MmColors.bgSurface,
                        border: Border(
                          bottom: BorderSide(
                            color: MmColors.borderDefault,
                            width: MmElevation.strokeThin,
                          ),
                        ),
                      ),
                      child: singleRowHeader
                          ? _buildSingleRowHeader(
                              dashboardProvider: dashboardProvider,
                              showFreshnessPill: showFreshnessPill,
                              freshnessLabel: freshnessLabel,
                              isRefreshDisabled: isRefreshDisabled,
                            )
                          : _buildStackedHeader(
                              dashboardProvider: dashboardProvider,
                              areaWidth: areaWidth,
                              showFreshnessPill: showFreshnessPill,
                              freshnessLabel: freshnessLabel,
                              isRefreshDisabled: isRefreshDisabled,
                            ),
                    ),
                    if (showRefreshProgressBar)
                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(
                          key: Key('dashboard_refresh_progress'),
                          minHeight: 2,
                          backgroundColor: MmColors.bgBrandSubtle,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            MmColors.bgBrand,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // Dashboard Body (`46:447`)
            Expanded(
              child: FocusTraversalOrder(
                order: const NumericFocusOrder(2),
                child: FocusTraversalGroup(
                  policy: OrderedTraversalPolicy(),
                  child: showInitialLoading
                      ? const MmLoadingView(
                          key: Key('dashboard_initial_loading'),
                          message: 'Loading dashboard metrics...',
                        )
                      : _wrapWithPullToRefresh(
                          isLiveMode: isLiveMode,
                          child: SingleChildScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.symmetric(
                              horizontal: horizontalPadding,
                              vertical: isCompact ? MmSpacing.lg : MmSpacing.xxl,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // KPI Grid (`46:448`)
                                _KpiSummaryGrid(
                                  cards: effectiveKpiCards,
                                  availableWidth: bodyContentWidth,
                                  onKpiTap: onKpiTap,
                                ),
                                if (isLiveMode &&
                                    dashboardProvider.creditError != null) ...[
                                  const SizedBox(height: MmSpacing.md),
                                  _SectionInlineErrorBanner(
                                    key: const Key(
                                      'dashboard_credit_error_banner',
                                    ),
                                    message: dashboardProvider.creditError!,
                                    onRetry: onRetryDashboard,
                                  ),
                                ],
                                if (isLiveMode &&
                                    dashboardProvider.stockError != null) ...[
                                  const SizedBox(height: MmSpacing.md),
                                  _SectionInlineErrorBanner(
                                    key: const Key(
                                      'dashboard_stock_error_banner',
                                    ),
                                    message: dashboardProvider.stockError!,
                                    onRetry: onRetryDashboard,
                                  ),
                                ],
                                const SizedBox(height: MmSpacing.xl),

                                // Analytics & Alerts Section (`46:486`)
                                if (bodyContentWidth >=
                                    _DashboardBreakpoints.analyticsSplit)
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: _Last7DaysSalesCard(
                                          totalLabel: salesTotalLabel,
                                          bars:
                                              dashboardProvider.dailySalesBars,
                                          minHeight: 332,
                                          isLiveMode: isLiveMode,
                                          isLoading: isLiveMode &&
                                              !dashboardProvider
                                                  .hasLoadedSales &&
                                              dashboardProvider.isBusy,
                                          hasLoadedSales:
                                              dashboardProvider.hasLoadedSales,
                                          hasAnySalesInWindow: dashboardProvider
                                                  .salesAnalytics
                                                  ?.hasAnySalesInWindow ??
                                              false,
                                          errorMessage:
                                              dashboardProvider.salesError,
                                          onRetry: onRetryDashboard,
                                          onNewSale: onNewSale,
                                          onViewReport: onViewSalesReport,
                                        ),
                                      ),
                                      const SizedBox(width: MmSpacing.lg),
                                      SizedBox(
                                        width: 400,
                                        child: _RecentAlertsCard(
                                          actionLabel: recentAlertsActionLabel,
                                          alerts: recentAlerts,
                                          onViewAll: onViewAllAlerts,
                                          isLoading: isAlertsInitialLoading,
                                          hasLoadedAlerts: hasLoadedAlerts,
                                          errorMessage: alertsError,
                                          onRetry: alertProvider != null
                                              ? () => unawaited(
                                                    alertProvider
                                                        .refreshDashboardPreview(),
                                                  )
                                              : null,
                                        ),
                                      ),
                                    ],
                                  )
                                else ...[
                                  _Last7DaysSalesCard(
                                    totalLabel: salesTotalLabel,
                                    bars: dashboardProvider.dailySalesBars,
                                    isLiveMode: isLiveMode,
                                    isLoading: isLiveMode &&
                                        !dashboardProvider.hasLoadedSales &&
                                        dashboardProvider.isBusy,
                                    hasLoadedSales:
                                        dashboardProvider.hasLoadedSales,
                                    hasAnySalesInWindow: dashboardProvider
                                            .salesAnalytics
                                            ?.hasAnySalesInWindow ??
                                        false,
                                    errorMessage: dashboardProvider.salesError,
                                    onRetry: onRetryDashboard,
                                    onNewSale: onNewSale,
                                    onViewReport: onViewSalesReport,
                                  ),
                                  const SizedBox(height: MmSpacing.xl),
                                  _RecentAlertsCard(
                                    actionLabel: recentAlertsActionLabel,
                                    alerts: recentAlerts,
                                    onViewAll: onViewAllAlerts,
                                    isLoading: isAlertsInitialLoading,
                                    hasLoadedAlerts: hasLoadedAlerts,
                                    errorMessage: alertsError,
                                    onRetry: alertProvider != null
                                        ? () => unawaited(
                                              alertProvider
                                                  .refreshDashboardPreview(),
                                            )
                                        : null,
                                  ),
                                ],
                                const SizedBox(height: MmSpacing.xl),

                                // Inventory Watchlist Card (`46:580`)
                                _InventoryWatchlistCard(
                                  items: watchlistItems,
                                  isLiveMode: isLiveMode,
                                  isLoading: isLiveMode &&
                                      !dashboardProvider.hasLoadedWatchlist &&
                                      dashboardProvider.isBusy,
                                  hasLoadedWatchlist:
                                      dashboardProvider.hasLoadedWatchlist,
                                  hasLiveSourceMedicines: dashboardProvider
                                      .hasLiveWatchlistSourceMedicines,
                                  errorMessage:
                                      dashboardProvider.watchlistError,
                                  searchQuery: dashboardProvider.searchQuery,
                                  showAddMedicine: showAddMedicine,
                                  useMobileCards: useMobileWatchlistCards,
                                  showHorizontalScrollHint:
                                      showWatchlistScrollHint,
                                  onRetry: onRetryDashboard,
                                  onClearSearch: onClearSearch,
                                  onRowTap: onWatchlistRowTap,
                                  onReceiveBatch: onReceiveBatch,
                                  onAddMedicine: onAddMedicine,
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _wrapWithPullToRefresh({
    required bool isLiveMode,
    required Widget child,
  }) {
    if (!isLiveMode) return child;
    return RefreshIndicator(
      key: const Key('dashboard_refresh_indicator'),
      color: MmColors.bgBrand,
      backgroundColor: MmColors.bgSurface,
      onRefresh: onRefresh,
      child: child,
    );
  }

  Widget _buildMenuIconButton() {
    return Padding(
      padding: const EdgeInsets.only(right: MmSpacing.xs),
      child: IconButton(
        key: const Key('dashboard_menu_button'),
        tooltip: 'Open navigation menu',
        onPressed: onOpenDrawer,
        icon: const Icon(
          Icons.menu_rounded,
          size: 22,
          color: MmColors.iconPrimary,
        ),
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
    );
  }

  Widget _buildRefreshIconButton({
    required bool isDisabled,
    required bool isTouchCompact,
  }) {
    final targetSize =
        isTouchCompact ? const Size(48, 48) : const Size(36, 36);
    return IconButton(
      key: const Key('dashboard_refresh_button'),
      tooltip: 'Refresh dashboard',
      onPressed: isDisabled ? null : () => unawaited(onRefresh()),
      icon: Opacity(
        opacity: isDisabled ? 0.45 : 1.0,
        child: const Icon(
          Icons.refresh_rounded,
          size: 20,
          color: MmColors.iconPrimary,
        ),
      ),
      style: IconButton.styleFrom(
        minimumSize: targetSize,
        fixedSize: targetSize,
        padding: EdgeInsets.zero,
        tapTargetSize: isTouchCompact
            ? MaterialTapTargetSize.padded
            : MaterialTapTargetSize.shrinkWrap,
        backgroundColor: MmColors.bgSurface,
        disabledBackgroundColor: MmColors.bgSubtle,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MmRadius.md),
          side: const BorderSide(
            color: MmColors.borderDefault,
            width: MmElevation.strokeThin,
          ),
        ),
      ),
    );
  }

  Widget _buildFreshnessPill(String label) {
    return Container(
      key: const Key('dashboard_freshness_pill'),
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.sm,
        vertical: MmSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: MmColors.bgSubtle,
        borderRadius: BorderRadius.circular(MmRadius.full),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: MmColors.bgBrand,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: MmSpacing.xs),
          Flexible(
            child: Text(
              label,
              style: MmTypography.labelSmall.copyWith(
                color: MmColors.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSingleRowHeader({
    required DashboardProvider dashboardProvider,
    required bool showFreshnessPill,
    required String freshnessLabel,
    required bool isRefreshDisabled,
  }) {
    return Row(
      children: [
        if (showMenuButton) _buildMenuIconButton(),
        // Title Group (`46:432` / Live `107:73`)
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  AdminDashboardDefaults.headerTitle,
                  style: MmTypography.headingH2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: MmSpacing.md),
              Flexible(
                child: Text(
                  dashboardProvider.formattedCurrentDate,
                  key: const Key('dashboard_header_date'),
                  style: MmTypography.bodySmall.copyWith(
                    color: MmColors.textMuted,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (showFreshnessPill) ...[
                const SizedBox(width: MmSpacing.md),
                Flexible(
                  child: _buildFreshnessPill(freshnessLabel),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: MmSpacing.lg),
        // Header Controls (`46:435` / Live `107:73`)
        Flexible(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 348),
                  child: PosSearchBar(
                    key: const Key('dashboard_search_bar'),
                    width: null,
                    placeholder: AdminDashboardDefaults.searchPlaceholder,
                    controller: searchController,
                    focusNode: searchFocusNode,
                    showShortcutHint: showShortcutHint,
                    onChanged: dashboardProvider.updateSearchQuery,
                    onClear: onClearSearch,
                  ),
                ),
              ),
              const SizedBox(width: MmSpacing.md),
              _buildRefreshIconButton(
                isDisabled: isRefreshDisabled,
                isTouchCompact: showMenuButton,
              ),
              const SizedBox(width: MmSpacing.md),
              MmButton(
                label: 'New Sale',
                leadingIconAsset: AppAssets.iconPlusMd,
                variant: MmButtonVariant.primary,
                size: MmButtonSize.medium,
                onPressed: onNewSale,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStackedHeader({
    required DashboardProvider dashboardProvider,
    required double areaWidth,
    required bool showFreshnessPill,
    required String freshnessLabel,
    required bool isRefreshDisabled,
  }) {
    final isMobileNarrow = areaWidth < 480;
    final showInlineDateAndPill =
        areaWidth >= 640 || (!showFreshnessPill && areaWidth >= 480);

    return Builder(
      builder: (context) {
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final stackPrimaryActions = areaWidth <
            380 * (textScale > 1.0 ? textScale : 1.0);

        final actionControls = Wrap(
          spacing: MmSpacing.sm,
          runSpacing: MmSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _buildRefreshIconButton(
              isDisabled: isRefreshDisabled,
              isTouchCompact: showMenuButton,
            ),
            MmButton(
              label: 'New Sale',
              leadingIconAsset: AppAssets.iconPlusMd,
              variant: MmButtonVariant.primary,
              size: MmButtonSize.medium,
              onPressed: onNewSale,
            ),
          ],
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (showMenuButton) _buildMenuIconButton(),
                Expanded(
                  child: showInlineDateAndPill
                      ? Row(
                          children: [
                            Flexible(
                              child: Text(
                                AdminDashboardDefaults.headerTitle,
                                style: MmTypography.headingH2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: MmSpacing.md),
                            Flexible(
                              child: Text(
                                dashboardProvider.formattedCurrentDate,
                                key: const Key('dashboard_header_date'),
                                style: MmTypography.bodySmall.copyWith(
                                  color: MmColors.textMuted,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (showFreshnessPill) ...[
                              const SizedBox(width: MmSpacing.md),
                              Flexible(
                                child: _buildFreshnessPill(freshnessLabel),
                              ),
                            ],
                          ],
                        )
                      : Text(
                          AdminDashboardDefaults.headerTitle,
                          style: isMobileNarrow
                              ? MmTypography.headingH3
                              : MmTypography.headingH2,
                          overflow: TextOverflow.ellipsis,
                        ),
                ),
                if (!stackPrimaryActions) ...[
                  const SizedBox(width: MmSpacing.sm),
                  actionControls,
                ],
              ],
            ),
            if (stackPrimaryActions) ...[
              const SizedBox(height: MmSpacing.sm),
              actionControls,
            ],
            if (!showInlineDateAndPill) ...[
              const SizedBox(height: MmSpacing.sm),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: MmSpacing.sm,
                runSpacing: MmSpacing.xs,
                children: [
                  Text(
                    dashboardProvider.formattedCurrentDate,
                    key: const Key('dashboard_header_date'),
                    style: MmTypography.bodySmall.copyWith(
                      color: MmColors.textMuted,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (showFreshnessPill) _buildFreshnessPill(freshnessLabel),
                ],
              ),
            ],
            const SizedBox(height: MmSpacing.md),
            PosSearchBar(
              key: const Key('dashboard_search_bar'),
              width: null,
              placeholder: AdminDashboardDefaults.searchPlaceholder,
              controller: searchController,
              focusNode: searchFocusNode,
              showShortcutHint: showShortcutHint,
              onChanged: dashboardProvider.updateSearchQuery,
              onClear: onClearSearch,
            ),
          ],
        );
      },
    );
  }
}

/// Adaptive KPI grid: 4 columns on desktop, 2x2 on tablet, 1 column on mobile.
class _KpiSummaryGrid extends StatelessWidget {
  final List<KpiCardData> cards;
  final double availableWidth;
  final ValueChanged<KpiMetricType>? onKpiTap;

  const _KpiSummaryGrid({
    required this.cards,
    required this.availableWidth,
    this.onKpiTap,
  });

  VoidCallback? _tapCallbackFor(KpiCardData card) {
    if (onKpiTap == null) return null;
    return () => onKpiTap!(card.metric);
  }

  Widget _buildCard(KpiCardData card) {
    return KpiSummaryCard(
      key: Key('dashboard_kpi_${card.metric.name}'),
      metric: card.metric,
      title: card.title,
      value: card.value,
      subtitle: card.subtitle,
      onTap: _tapCallbackFor(card),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (availableWidth >= _DashboardBreakpoints.kpiFourCol) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: MmSpacing.lg),
            Expanded(child: _buildCard(cards[i])),
          ],
        ],
      );
    }

    if (availableWidth >= _DashboardBreakpoints.kpiTwoCol) {
      final rows = <Widget>[];
      for (var i = 0; i < cards.length; i += 2) {
        if (i > 0) rows.add(const SizedBox(height: MmSpacing.lg));
        rows.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildCard(cards[i])),
              const SizedBox(width: MmSpacing.lg),
              Expanded(
                child: i + 1 < cards.length
                    ? _buildCard(cards[i + 1])
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: rows,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(height: MmSpacing.md),
          _buildCard(cards[i]),
        ],
      ],
    );
  }
}

/// Subtle inline stale-data warning banner used when a background refresh fails
/// while preserving the last successfully loaded section data.
class _SectionInlineErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;

  const _SectionInlineErrorBanner({
    super.key,
    required this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.md,
        vertical: MmSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: MmColors.bgDangerSubtle,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: MmColors.borderDanger,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 16,
            color: MmColors.textDanger,
          ),
          const SizedBox(width: MmSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: MmTypography.bodySmall.copyWith(
                color: MmColors.textDanger,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: MmSpacing.sm),
            InkWell(
              onTap: onRetry,
              borderRadius: BorderRadius.circular(MmRadius.sm),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MmSpacing.xs,
                  vertical: MmSpacing.xxs,
                ),
                child: Text(
                  'Retry',
                  style: MmTypography.labelSmall.copyWith(
                    color: MmColors.textDanger,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Last 7 Days Sales chart card (`46:487` / Live `107:73` & `108:538`).
class _Last7DaysSalesCard extends StatelessWidget {
  final String totalLabel;
  final List<DailySalesBarData> bars;
  final double? minHeight;
  final bool isLiveMode;
  final bool isLoading;
  final bool hasLoadedSales;
  final bool hasAnySalesInWindow;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final VoidCallback? onNewSale;
  final VoidCallback? onViewReport;

  const _Last7DaysSalesCard({
    required this.totalLabel,
    required this.bars,
    this.minHeight,
    this.isLiveMode = false,
    this.isLoading = false,
    this.hasLoadedSales = false,
    this.hasAnySalesInWindow = false,
    this.errorMessage,
    this.onRetry,
    this.onNewSale,
    this.onViewReport,
  });

  @override
  Widget build(BuildContext context) {
    final showLoader = isLiveMode && isLoading && !hasLoadedSales;
    final showError = isLiveMode && errorMessage != null && !hasLoadedSales;
    final showEmpty = isLiveMode && hasLoadedSales && !hasAnySalesInWindow;
    final showInlineError =
        isLiveMode && errorMessage != null && hasLoadedSales;
    final showBars = !showLoader && !showError && !showEmpty;

    return Container(
      constraints:
          minHeight != null ? BoxConstraints(minHeight: minHeight!) : null,
      padding: const EdgeInsets.all(MmSpacing.xl),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
        boxShadow: MmElevation.xs,
      ),
      child: Column(
        mainAxisAlignment: showBars
            ? MainAxisAlignment.spaceBetween
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header (`46:488`)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: MmSpacing.md,
            runSpacing: MmSpacing.xs,
            children: [
              Text(
                'Last 7 Days Sales',
                style: MmTypography.headingH3,
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: MmSpacing.md,
                runSpacing: MmSpacing.xs,
                children: [
                  Text(
                    totalLabel,
                    key: const Key('dashboard_7day_total'),
                    style: MmTypography.codeMono.copyWith(
                      color: MmColors.textSecondary,
                    ),
                  ),
                  if (onViewReport != null)
                    InkWell(
                      key: const Key('dashboard_view_sales_report'),
                      onTap: onViewReport,
                      borderRadius: BorderRadius.circular(MmRadius.sm),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: MmSpacing.xxs,
                          vertical: MmSpacing.xxs,
                        ),
                        child: Text(
                          'Full report',
                          style: MmTypography.labelMedium.copyWith(
                            color: MmColors.textBrand,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: MmSpacing.lg),
          if (showLoader)
            const MmLoadingView(
              key: Key('dashboard_sales_loading'),
              message: 'Loading sales data...',
            )
          else if (showError)
            MmErrorState(
              key: const Key('dashboard_sales_error_state'),
              title: 'Unable to load sales data',
              message: errorMessage!,
              onRetry: onRetry ?? () {},
            )
          else if (showEmpty)
            MmEmptyState(
              key: const Key('dashboard_sales_empty_state'),
              icon: Icons.bar_chart_rounded,
              title: 'No sales in the last 7 days',
              message:
                  'Completed POS sales will appear here automatically as daily totals.',
              actionLabel: 'Start New Sale',
              onAction: onNewSale,
            )
          else ...[
            if (showInlineError) ...[
              _SectionInlineErrorBanner(
                key: const Key('dashboard_sales_inline_error'),
                message: errorMessage!,
                onRetry: onRetry,
              ),
              const SizedBox(height: MmSpacing.md),
            ],
            // 7-Day Bars (`46:491`)
            Padding(
              padding: const EdgeInsets.only(
                top: MmSpacing.xs,
                left: MmSpacing.xs,
                right: MmSpacing.xs,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < bars.length; i++) ...[
                    if (i > 0) const SizedBox(width: MmSpacing.xs),
                    Expanded(
                      child: Center(
                        child: DailySalesBar.fromData(bars[i]),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Recent Alerts card (`46:527` / Live `107:73` & `108:538`).
class _RecentAlertsCard extends StatelessWidget {
  final String actionLabel;
  final List<AlertItemData> alerts;
  final VoidCallback onViewAll;
  final bool isLoading;
  final bool hasLoadedAlerts;
  final String? errorMessage;
  final VoidCallback? onRetry;

  const _RecentAlertsCard({
    required this.actionLabel,
    required this.alerts,
    required this.onViewAll,
    this.isLoading = false,
    this.hasLoadedAlerts = false,
    this.errorMessage,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final showError = errorMessage != null && !hasLoadedAlerts;
    final showInlineError = errorMessage != null && hasLoadedAlerts;

    return Container(
      padding: const EdgeInsets.all(MmSpacing.xl),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
        boxShadow: MmElevation.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header (`46:528`)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: MmSpacing.sm,
            runSpacing: MmSpacing.xs,
            children: [
              Text(
                'Recent Alerts',
                style: MmTypography.headingH3,
              ),
              InkWell(
                onTap: onViewAll,
                borderRadius: BorderRadius.circular(MmRadius.sm),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MmSpacing.xxs,
                    vertical: MmSpacing.xxs,
                  ),
                  child: Text(
                    actionLabel,
                    style: MmTypography.labelMedium.copyWith(
                      color: MmColors.textBrand,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: MmSpacing.md),
          // Alerts Body (`46:531` / Live states `108:538`)
          if (isLoading)
            const MmLoadingView(
              key: Key('dashboard_alerts_loading'),
              message: 'Loading alerts...',
            )
          else if (showError)
            MmErrorState(
              key: const Key('dashboard_alerts_error_state'),
              title: 'Unable to load alerts',
              message: errorMessage!,
              onRetry: onRetry ?? () {},
            )
          else ...[
            if (showInlineError) ...[
              _SectionInlineErrorBanner(
                key: const Key('dashboard_alerts_inline_error'),
                message: errorMessage!,
                onRetry: onRetry,
              ),
              const SizedBox(height: MmSpacing.md),
            ],
            if (alerts.isEmpty)
              Padding(
                key: const Key('dashboard_alerts_empty_state'),
                padding: const EdgeInsets.symmetric(vertical: MmSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: MmColors.bgBrandSubtle,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: MmColors.borderBrand,
                          width: MmElevation.strokeThin,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.check_circle_outline_rounded,
                        size: 20,
                        color: MmColors.textBrand,
                      ),
                    ),
                    const SizedBox(height: MmSpacing.sm),
                    Text(
                      'No active alerts right now.',
                      style: MmTypography.bodyMedium.copyWith(
                        color: MmColors.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < alerts.length; i++) ...[
                    if (i > 0) const SizedBox(height: MmSpacing.sm),
                    AlertFeedItem.fromData(alerts[i], onTap: onViewAll),
                  ],
                ],
              ),
          ],
        ],
      ),
    );
  }
}

/// Inventory Watchlist table card (`46:580` / Live `107:73`, `107:414`, `108:538`).
class _InventoryWatchlistCard extends StatelessWidget {
  final List<InventoryWatchlistItemData> items;
  final bool isLiveMode;
  final bool isLoading;
  final bool hasLoadedWatchlist;
  final bool hasLiveSourceMedicines;
  final String? errorMessage;
  final String searchQuery;
  final bool showAddMedicine;
  final bool useMobileCards;
  final bool showHorizontalScrollHint;
  final VoidCallback? onRetry;
  final VoidCallback onClearSearch;
  final ValueChanged<InventoryWatchlistItemData> onRowTap;
  final VoidCallback onReceiveBatch;
  final VoidCallback onAddMedicine;

  const _InventoryWatchlistCard({
    required this.items,
    this.isLiveMode = false,
    this.isLoading = false,
    this.hasLoadedWatchlist = false,
    this.hasLiveSourceMedicines = false,
    this.errorMessage,
    this.searchQuery = '',
    this.showAddMedicine = true,
    this.useMobileCards = false,
    this.showHorizontalScrollHint = false,
    this.onRetry,
    required this.onClearSearch,
    required this.onRowTap,
    required this.onReceiveBatch,
    required this.onAddMedicine,
  });

  @override
  Widget build(BuildContext context) {
    final trimmedQuery = searchQuery.trim();
    final showLoader = isLiveMode && !hasLoadedWatchlist && isLoading;
    final showError =
        isLiveMode && errorMessage != null && !hasLoadedWatchlist;
    final showEmptyCatalog =
        isLiveMode && hasLoadedWatchlist && !hasLiveSourceMedicines;
    final showEmptySearch = !showLoader &&
        !showError &&
        !showEmptyCatalog &&
        items.isEmpty &&
        trimmedQuery.isNotEmpty;
    final showInlineError =
        isLiveMode && errorMessage != null && hasLoadedWatchlist;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(MmSpacing.xl),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
        boxShadow: MmElevation.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Table Header (`46:581`)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: MmSpacing.md,
            runSpacing: MmSpacing.sm,
            children: [
              Text(
                'Inventory Watchlist',
                style: MmTypography.headingH3,
              ),
              // Table Actions (`46:583`)
              Wrap(
                spacing: MmSpacing.sm,
                runSpacing: MmSpacing.sm,
                children: [
                  MmButton(
                    label: 'Receive Batch',
                    leadingIconAsset: AppAssets.iconReceiveBatchSm,
                    variant: MmButtonVariant.secondary,
                    size: MmButtonSize.small,
                    onPressed: onReceiveBatch,
                  ),
                  if (showAddMedicine)
                    MmButton(
                      label: 'Add Medicine',
                      leadingIconAsset: AppAssets.iconPlusSm,
                      variant: MmButtonVariant.primary,
                      size: MmButtonSize.small,
                      onPressed: onAddMedicine,
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: MmSpacing.md),
          if (showLoader)
            const MmLoadingView(
              key: Key('dashboard_watchlist_loading'),
              message: 'Loading medicines...',
            )
          else if (showError)
            MmErrorState(
              key: const Key('dashboard_watchlist_error_state'),
              title: 'Unable to load watchlist',
              message: errorMessage!,
              onRetry: onRetry ?? () {},
            )
          else if (showEmptyCatalog)
            MmEmptyState(
              key: const Key('dashboard_watchlist_empty_catalog'),
              icon: Icons.medication_outlined,
              title: 'No active medicines yet',
              message: showAddMedicine
                  ? 'Add medicines to your pharmacy catalog to monitor stock levels and expiry status here.'
                  : 'Active medicines will appear here once added to the pharmacy catalog.',
              actionLabel: showAddMedicine ? 'Add Medicine' : null,
              onAction: showAddMedicine ? onAddMedicine : null,
            )
          else if (showEmptySearch)
            MmEmptyState(
              key: const Key('dashboard_watchlist_empty_search'),
              icon: Icons.search_off_rounded,
              title: 'No medicines match your search',
              message:
                  'No inventory items match "$trimmedQuery". Try another medicine name, category, or batch.',
              actionLabel: 'Clear Search',
              onAction: onClearSearch,
            )
          else ...[
            if (showInlineError) ...[
              _SectionInlineErrorBanner(
                key: const Key('dashboard_watchlist_inline_error'),
                message: errorMessage!,
                onRetry: onRetry,
              ),
              const SizedBox(height: MmSpacing.md),
            ],
            // Mobile stacked cards (`< 760px`) vs desktop/tablet table (`>= 760px`)
            if (useMobileCards)
              Column(
                key: const Key('dashboard_watchlist_mobile_list'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const SizedBox(height: MmSpacing.sm),
                    InventoryWatchlistMobileCard(
                      key: items[i].medicineId != null
                          ? Key(
                              'dashboard_watchlist_row_${items[i].medicineId}',
                            )
                          : null,
                      item: items[i],
                      onTap: () => onRowTap(items[i]),
                    ),
                  ],
                ],
              )
            else ...[
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(MmRadius.md),
                  border: Border.all(
                    color: MmColors.borderDefault,
                    width: MmElevation.strokeThin,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: LayoutBuilder(
                  builder: (context, tableConstraints) {
                    final tableWidth = math.max(
                      tableConstraints.maxWidth,
                      _DashboardBreakpoints.tableMinWidth,
                    );
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: tableWidth,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const DataTableHeaderRow(),
                            for (final item in items)
                              InventoryWatchlistRow(
                                key: item.medicineId != null
                                    ? Key(
                                        'dashboard_watchlist_row_${item.medicineId}',
                                      )
                                    : null,
                                item: item,
                                onTap: () => onRowTap(item),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (showHorizontalScrollHint) ...[
                const SizedBox(height: MmSpacing.sm),
                Row(
                  key: const Key('dashboard_watchlist_scroll_hint'),
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.swipe_rounded,
                      size: 14,
                      color: MmColors.textMuted,
                    ),
                    const SizedBox(width: MmSpacing.xs),
                    Flexible(
                      child: Text(
                        'Scroll horizontally to view all columns',
                        style: MmTypography.bodySmall.copyWith(
                          color: MmColors.textMuted,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

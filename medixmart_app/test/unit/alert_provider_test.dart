import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/models/alert_model.dart';
import 'package:medixmart_app/models/api_exception.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/providers/alert_provider.dart';
import 'package:medixmart_app/services/alert_service.dart';
import 'package:medixmart_app/services/api_client.dart';

class _FetchRequest {
  final bool isResolved;
  final AlertType? alertType;
  final AlertSeverity? severity;
  final int page;
  final int limit;

  const _FetchRequest({
    required this.isResolved,
    this.alertType,
    this.severity,
    required this.page,
    required this.limit,
  });
}

class _FakeAlertService extends AlertService {
  _FakeAlertService() : super(ApiClient());

  final List<_FetchRequest> fetchRequests = [];
  int summaryFetchCount = 0;

  Future<AlertSummary> Function()? onFetchSummary;
  Future<PaginatedResponse<AlertModel>> Function(_FetchRequest req)?
      onFetchAlerts;
  Future<void> Function(int id)? onResolveAlert;
  Future<ExpiryCheckResult> Function(int? monthsAhead)? onRunExpiryCheck;

  @override
  Future<AlertSummary> fetchSummary() async {
    summaryFetchCount++;
    if (onFetchSummary != null) {
      return onFetchSummary!();
    }
    return const AlertSummary(
      totalActive: 3,
      dangerCount: 1,
      warningCount: 2,
      infoCount: 0,
      expiredCount: 1,
      expiringSoonCount: 1,
      lowStockCount: 1,
    );
  }

  @override
  Future<PaginatedResponse<AlertModel>> fetchAlerts({
    bool isResolved = false,
    AlertType? alertType,
    AlertSeverity? severity,
    int page = 1,
    int limit = 20,
  }) async {
    final req = _FetchRequest(
      isResolved: isResolved,
      alertType: alertType,
      severity: severity,
      page: page,
      limit: limit,
    );
    fetchRequests.add(req);
    if (onFetchAlerts != null) {
      return onFetchAlerts!(req);
    }
    return const PaginatedResponse<AlertModel>(
      items: [
        AlertModel(
          id: 1,
          alertType: AlertType.expired,
          rawAlertType: 'expired',
          severity: AlertSeverity.danger,
          title: 'Batch B-014 Expired',
          message: 'Immediate quarantine required.',
        ),
      ],
      pagination: PaginationMeta(
        page: 1,
        limit: 20,
        totalRecords: 1,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }

  @override
  Future<void> resolveAlert(int id) async {
    if (onResolveAlert != null) {
      await onResolveAlert!(id);
    }
  }

  @override
  Future<ExpiryCheckResult> runExpiryCheck({int? monthsAhead}) async {
    if (onRunExpiryCheck != null) {
      return onRunExpiryCheck!(monthsAhead);
    }
    return const ExpiryCheckResult(
      message: 'Expiry alert engine executed successfully.',
      expiredAlertsCreated: 1,
      warningAlertsCreated: 2,
      alertsAutoResolved: 0,
    );
  }
}

void main() {
  group('AlertProvider', () {
    test(
        'ensureDashboardLoaded populates preview separately from AlertsScreen filters',
        () async {
      final service = _FakeAlertService()
        ..onFetchAlerts = (req) async {
          if (req.limit == AlertProvider.dashboardPreviewLimit) {
            return const PaginatedResponse(
              items: [
                AlertModel(
                  id: 1,
                  alertType: AlertType.expired,
                  rawAlertType: 'expired',
                  severity: AlertSeverity.danger,
                  title: 'Active Preview Alert',
                  message: 'Preview body',
                ),
              ],
              pagination: PaginationMeta(
                page: 1,
                limit: 3,
                totalRecords: 1,
                totalPages: 1,
                hasNextPage: false,
                hasPrevPage: false,
              ),
            );
          }
          if (req.isResolved) {
            return const PaginatedResponse(
              items: [
                AlertModel(
                  id: 99,
                  alertType: AlertType.lowStock,
                  rawAlertType: 'low_stock',
                  severity: AlertSeverity.warning,
                  title: 'Resolved Archive Item',
                  message: 'Restocked',
                  isResolved: true,
                ),
              ],
              pagination: PaginationMeta(
                page: 1,
                limit: 20,
                totalRecords: 1,
                totalPages: 1,
                hasNextPage: false,
                hasPrevPage: false,
              ),
            );
          }
          return const PaginatedResponse(
            items: [
              AlertModel(
                id: 1,
                alertType: AlertType.expired,
                rawAlertType: 'expired',
                severity: AlertSeverity.danger,
                title: 'Active Preview Alert',
                message: 'Preview body',
              ),
            ],
            pagination: PaginationMeta(
              page: 1,
              limit: 20,
              totalRecords: 1,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        };

      final provider = AlertProvider(service: service);
      await provider.ensureDashboardLoaded();

      expect(provider.hasLoadedDashboardPreview, isTrue);
      expect(provider.summary?.totalActive, 3);
      expect(provider.dashboardPreviewAlerts.single.title,
          'Active Preview Alert');

      await provider.ensureLoaded();
      await provider.setShowResolved(true);

      expect(provider.showResolved, isTrue);
      expect(provider.alerts.single.title, 'Resolved Archive Item');
      // Dashboard preview stays intact with active preview items
      expect(provider.dashboardPreviewAlerts.single.title,
          'Active Preview Alert');
    });

    test('ensureDashboardLoaded leaves fallback intact on error', () async {
      final service = _FakeAlertService()
        ..onFetchSummary = () async => throw const ApiException(
              code: 'NETWORK_ERROR',
              message: 'Offline',
              statusCode: 0,
            );
      final provider = AlertProvider(service: service);

      await provider.ensureDashboardLoaded();

      expect(provider.hasLoadedDashboardPreview, isFalse);
      expect(provider.isDashboardLoading, isFalse);
      expect(provider.summary, isNull);
    });

    test('filter transitions reset page to 1 and ignore stale earlier fetches',
        () async {
      final slowInitial = Completer<PaginatedResponse<AlertModel>>();
      final service = _FakeAlertService()
        ..onFetchAlerts = (req) async {
          if (req.alertType == null && req.limit == 20) {
            return slowInitial.future;
          }
          return const PaginatedResponse(
            items: [
              AlertModel(
                id: 7,
                alertType: AlertType.lowStock,
                rawAlertType: 'low_stock',
                severity: AlertSeverity.warning,
                title: 'Newer Filter Result',
                message: 'Stock low',
              ),
            ],
            pagination: PaginationMeta(
              page: 1,
              limit: 20,
              totalRecords: 1,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        };

      final provider = AlertProvider(service: service);
      final firstLoad = provider.ensureLoaded();
      await provider.setTypeFilter(AlertType.lowStock);

      expect(provider.alerts.single.title, 'Newer Filter Result');

      slowInitial.complete(
        const PaginatedResponse(
          items: [
            AlertModel(
              id: 999,
              alertType: AlertType.expired,
              rawAlertType: 'expired',
              severity: AlertSeverity.danger,
              title: 'Stale Slow Result',
              message: 'Should be discarded',
            ),
          ],
          pagination: PaginationMeta(
            page: 1,
            limit: 20,
            totalRecords: 1,
            totalPages: 1,
            hasNextPage: false,
            hasPrevPage: false,
          ),
        ),
      );
      await firstLoad;

      expect(provider.alerts.single.title, 'Newer Filter Result');

      await provider.setSeverityFilter(AlertSeverity.warning);
      expect(provider.currentPage, 1);
      expect(provider.hasActiveFilters, isTrue);

      await provider.clearFilters();
      expect(provider.hasActiveFilters, isFalse);
      expect(provider.typeFilter, isNull);
      expect(provider.severityFilter, isNull);
      expect(provider.showResolved, isFalse);
    });

    test(
        'resolveAlert steps back from page 2 to page 1 when last active item resolves and prevents duplicate resolve',
        () async {
      final resolveGate = Completer<void>();
      final service = _FakeAlertService()
        ..onFetchAlerts = (req) async {
          if (req.limit == AlertProvider.dashboardPreviewLimit) {
            return const PaginatedResponse(
              items: [],
              pagination: PaginationMeta.empty(limit: 3),
            );
          }
          if (req.page == 2) {
            return const PaginatedResponse(
              items: [
                AlertModel(
                  id: 21,
                  alertType: AlertType.lowStock,
                  rawAlertType: 'low_stock',
                  severity: AlertSeverity.warning,
                  title: 'Last Item On Page 2',
                  message: 'Low',
                ),
              ],
              pagination: PaginationMeta(
                page: 2,
                limit: 20,
                totalRecords: 21,
                totalPages: 2,
                hasNextPage: false,
                hasPrevPage: true,
              ),
            );
          }
          return const PaginatedResponse(
            items: [
              AlertModel(
                id: 1,
                alertType: AlertType.expired,
                rawAlertType: 'expired',
                severity: AlertSeverity.danger,
                title: 'Page 1 Item',
                message: 'Expired',
              ),
            ],
            pagination: PaginationMeta(
              page: 1,
              limit: 20,
              totalRecords: 20,
              totalPages: 2,
              hasNextPage: true,
              hasPrevPage: false,
            ),
          );
        }
        ..onResolveAlert = (_) => resolveGate.future;

      final provider = AlertProvider(service: service);
      await provider.ensureLoaded();
      await provider.goToPage(2);
      expect(provider.currentPage, 2);

      final firstResolve = provider.resolveAlert(21);
      expect(provider.isResolving(21), isTrue);

      await expectLater(
        () => provider.resolveAlert(21),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'MUTATION_IN_PROGRESS',
          ),
        ),
      );

      resolveGate.complete();
      await firstResolve;

      expect(provider.isResolving(21), isFalse);
      expect(provider.currentPage, 1);
      expect(provider.alerts.single.title, 'Page 1 Item');
    });

    test('runExpiryCheck refreshes state, blocks concurrent runs, and reset clears everything',
        () async {
      final checkGate = Completer<ExpiryCheckResult>();
      final service = _FakeAlertService()
        ..onRunExpiryCheck = (_) => checkGate.future;

      final provider = AlertProvider(service: service);
      await provider.ensureLoaded();

      final pendingRun = provider.runExpiryCheck();
      expect(provider.isRunningExpiryCheck, isTrue);

      await expectLater(
        () => provider.runExpiryCheck(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'MUTATION_IN_PROGRESS',
          ),
        ),
      );

      checkGate.complete(
        const ExpiryCheckResult(
          message: 'Done',
          expiredAlertsCreated: 2,
          warningAlertsCreated: 4,
          alertsAutoResolved: 1,
        ),
      );
      final stats = await pendingRun;
      expect(stats.totalChanges, 7);
      expect(provider.isRunningExpiryCheck, isFalse);

      await provider.applyQuickFilter(type: AlertType.expired);
      expect(provider.typeFilter, AlertType.expired);

      provider.reset();
      expect(provider.hasLoadedOnce, isFalse);
      expect(provider.hasLoadedDashboardPreview, isFalse);
      expect(provider.summary, isNull);
      expect(provider.alerts, isEmpty);
      expect(provider.dashboardPreviewAlerts, isEmpty);
      expect(provider.typeFilter, isNull);
      expect(provider.showResolved, isFalse);
    });

    test(
        'syncAfterAlertMutation refreshes loaded Alerts Center list for created and resolved alerts while preserving filters, clamping pagination, and recovering from failed background refresh',
        () async {
      var phase = 'initial_empty';
      var failListRefresh = false;

      final service = _FakeAlertService()
        ..onFetchSummary = () async {
          switch (phase) {
            case 'created_one':
              return const AlertSummary(
                totalActive: 1,
                dangerCount: 0,
                warningCount: 1,
                infoCount: 0,
                expiredCount: 0,
                expiringSoonCount: 0,
                lowStockCount: 1,
              );
            case 'resolved_back_to_page1':
              return const AlertSummary(
                totalActive: 1,
                dangerCount: 0,
                warningCount: 1,
                infoCount: 0,
                expiredCount: 0,
                expiringSoonCount: 0,
                lowStockCount: 1,
              );
            default:
              return const AlertSummary.empty();
          }
        }
        ..onFetchAlerts = (req) async {
          if (req.limit == AlertProvider.dashboardPreviewLimit) {
            if (phase == 'created_one' || phase == 'resolved_back_to_page1') {
              return const PaginatedResponse(
                items: [
                  AlertModel(
                    id: 101,
                    alertType: AlertType.lowStock,
                    rawAlertType: 'low_stock',
                    severity: AlertSeverity.warning,
                    title: 'Paracetamol Low Stock',
                    message: 'Below reorder threshold',
                  ),
                ],
                pagination: PaginationMeta(
                  page: 1,
                  limit: 3,
                  totalRecords: 1,
                  totalPages: 1,
                  hasNextPage: false,
                  hasPrevPage: false,
                ),
              );
            }
            return const PaginatedResponse(
              items: [],
              pagination: PaginationMeta.empty(limit: 3),
            );
          }

          if (failListRefresh) {
            throw const ApiException(
              code: 'NETWORK_ERROR',
              message: 'Temporary outage',
              statusCode: 503,
            );
          }

          if (phase == 'initial_empty') {
            return const PaginatedResponse(
              items: [],
              pagination: PaginationMeta.empty(limit: 20),
            );
          }

          if (phase == 'created_one') {
            return const PaginatedResponse(
              items: [
                AlertModel(
                  id: 101,
                  alertType: AlertType.lowStock,
                  rawAlertType: 'low_stock',
                  severity: AlertSeverity.warning,
                  title: 'Paracetamol Low Stock',
                  message: 'Below reorder threshold',
                ),
              ],
              pagination: PaginationMeta(
                page: 1,
                limit: 20,
                totalRecords: 1,
                totalPages: 1,
                hasNextPage: false,
                hasPrevPage: false,
              ),
            );
          }

          if (phase == 'two_pages') {
            return PaginatedResponse(
              items: [
                AlertModel(
                  id: req.page == 2 ? 202 : 101,
                  alertType: AlertType.lowStock,
                  rawAlertType: 'low_stock',
                  severity: AlertSeverity.warning,
                  title: req.page == 2 ? 'Page 2 Alert' : 'Page 1 Alert',
                  message: 'Stock low',
                ),
              ],
              pagination: PaginationMeta(
                page: req.page,
                limit: 20,
                totalRecords: 21,
                totalPages: 2,
                hasNextPage: req.page == 1,
                hasPrevPage: req.page == 2,
              ),
            );
          }

          // phase == 'resolved_back_to_page1': page 2 is now out of range
          if (req.page > 1) {
            return const PaginatedResponse(
              items: [],
              pagination: PaginationMeta(
                page: 2,
                limit: 20,
                totalRecords: 1,
                totalPages: 1,
                hasNextPage: false,
                hasPrevPage: true,
              ),
            );
          }
          return const PaginatedResponse(
            items: [
              AlertModel(
                id: 101,
                alertType: AlertType.lowStock,
                rawAlertType: 'low_stock',
                severity: AlertSeverity.warning,
                title: 'Remaining Page 1 Alert',
                message: 'Stock low',
              ),
            ],
            pagination: PaginationMeta(
              page: 1,
              limit: 20,
              totalRecords: 1,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        };

      final provider = AlertProvider(service: service);

      // 1. User opens Alerts Center with a filter applied (initially 0 items)
      await provider.ensureLoaded();
      await provider.setTypeFilter(AlertType.lowStock);
      expect(provider.hasLoadedOnce, isTrue);
      expect(provider.alerts, isEmpty);

      // 2. Manual sweep in Administration creates 1 low-stock alert
      phase = 'created_one';
      await provider.syncAfterAlertMutation();
      expect(provider.dashboardPreviewAlerts, hasLength(1));
      expect(provider.alerts, hasLength(1));
      expect(provider.alerts.single.title, 'Paracetamol Low Stock');
      expect(provider.typeFilter, AlertType.lowStock);

      // Verify returning to Alerts Center sees the new alert cleanly
      await provider.ensureLoaded();
      expect(provider.alerts.single.id, 101);

      // 3. User navigates to page 2, then a sweep auto-resolves alerts shrinking to 1 page
      phase = 'two_pages';
      await provider.refresh();
      await provider.goToPage(2);
      expect(provider.currentPage, 2);

      phase = 'resolved_back_to_page1';
      await provider.syncAfterAlertMutation();
      expect(provider.currentPage, 1);
      expect(provider.alerts.single.title, 'Remaining Page 1 Alert');
      expect(provider.typeFilter, AlertType.lowStock);

      // 4. If background sync fails, it does not throw and returning via ensureLoaded retries
      failListRefresh = true;
      await provider.syncAfterAlertMutation();
      expect(provider.errorMessage, 'Temporary outage');

      failListRefresh = false;
      phase = 'created_one';
      await provider.ensureLoaded();
      expect(provider.errorMessage, isNull);
      expect(provider.alerts.single.title, 'Paracetamol Low Stock');
    });

    test(
        'syncAfterAlertMutation supersedes an in-flight dashboard preview fetch instead of dropping it',
        () async {
      final firstPreviewGate = Completer<AlertSummary>();
      var summaryCalls = 0;

      final service = _FakeAlertService()
        ..onFetchSummary = () {
          summaryCalls++;
          if (summaryCalls == 1) {
            return firstPreviewGate.future;
          }
          return Future.value(
            const AlertSummary(
              totalActive: 5,
              dangerCount: 2,
              warningCount: 3,
              infoCount: 0,
              expiredCount: 2,
              expiringSoonCount: 1,
              lowStockCount: 2,
            ),
          );
        };

      final provider = AlertProvider(service: service);
      final staleLoad = provider.ensureDashboardLoaded();
      expect(provider.isDashboardLoading, isTrue);

      // Sweep completes while first dashboard preview is still in flight
      await provider.syncAfterAlertMutation();
      expect(provider.summary?.totalActive, 5);

      // Earlier preview resolves later and must be ignored
      firstPreviewGate.complete(const AlertSummary.empty());
      await staleLoad;
      expect(provider.summary?.totalActive, 5);
    });
  });
}

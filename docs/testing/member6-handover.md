# Member 6 — implementation and QA handover

## Delivery summary

| Deliverable | Repository evidence | State |
| --- | --- | --- |
| Sales and stock reporting API | `medixmart-backend/src/routes/report.routes.js` | Merged PR #50; subsequent fixes and verification in PR #58 |
| Report service, screen and dashboard navigation | `medixmart_app/lib/services/report_service.dart`, `lib/screens/reports/reports_screen.dart` under the app | Merged PR #59 |
| CSV/XLSX export | `medixmart_app/lib/services/report_export.dart`, platform download adapters | Merged PR #59 |
| Backend report tests | `tests/unit/report_routes.test.js`, `tests/integration/run_reports_test.js` under the backend | Reviewer passed at PR #58 head |
| Flutter tests | `test/unit/report_export_test.dart`, `test/widget/reports_screen_test.dart` under the app | Reviewer passed at PR #59 head |
| System QA and smoke checks | [QA report](member6-system-qa.md), [Postman collection](postman/member6-smoke.postman_collection.json) | Prepared; baseline rerun pending |
| User training | [Reports and exports guide](../user-guide/reports-and-exports.md) | Guide prepared; actual training pending |
| Acceptance | [UAT worksheet](uat/member6-acceptance-worksheet.md) | Template prepared; actual sign-off pending |

## Reporting design

```mermaid
flowchart LR
  U[Admin or Pharmacist] --> R[Reports screen]
  R --> S[ReportService]
  S --> A[Authenticated ApiClient]
  A --> E[Express report routes and RBAC]
  E --> D[(PostgreSQL sales, medicines, categories, batches)]
  D --> E
  E --> R
  R --> X[ReportExport CSV / XLSX]
  X --> F[Platform file saving]
```

Sales filters use business-local calendar dates and parameterized SQL timestamp boundaries. Stock reporting aggregates active batch quantities with separate eligible stock; the inclusive expiry rule uses the configured pharmacy timezone. The reports are read-only. Exports use the complete returned dataset with totals, not only the visible page. Existing authentication, roles, and error envelope are reused.

## Requirements and final report inputs

Use the [project overview](../project-overview.md) and [API conventions](../api/conventions.md) as shared design references. The system-wide requirements, ER diagrams, deployment and final academic report must be reconciled with the original approved proposal and blueprint by the team; this handover is a reporting-module supplement, not a replacement for those documents.

Suggested defense demonstration:

1. Sign in with a test account; open Reports.
2. Choose a sales date range, explain transaction and monetary totals, then switch to Stock.
3. Explain physical vs sellable stock and reorder-level threshold.
4. Export CSV and XLSX and compare their rows and totals against the screen.
5. Show tests and review evidence, and distinguish merged implementation from remaining integration and stakeholder acceptance checks.

## Release gates

Refer to [system QA](member6-system-qa.md) for current blockers. Complete inventory integration, full regression, platform file-opening checks, agreed user training, and genuine UAT sign-off before recommending a release. Do not treat merged pull requests as proof of end-to-end acceptance.

No new application code, credentials, customer records or database changes are included in this handover branch.

# Member 6: Sales and stock report exports

Reports includes Download CSV and Download Excel actions after a report loads. Both export the entire returned report, including summary totals, rather than only the current 25-row display page. Sales exports include the selected inclusive date range. CSV is UTF-8 with a BOM, escaped fields, and formula-like text neutralization. XLSX is a ZIP-packaged Open XML workbook with numeric values and literal text cells.

## Platform behavior

- Browser: starts a normal browser download. The browser controls the final save location.
- Windows: saves to a Medixmart Reports subfolder in Downloads (or application documents if unavailable).
- Android/iOS: saves to the application documents directory and displays the path; a separate shared-storage picker is not implemented.
- Filenames include the report type and a timestamp. Local exported files contain pharmacy business data; protect them according to the organization's retention and access policy.

The existing locked archive, path_provider and web packages are declared directly; no new locked package versions were introduced.

## Verification checklist

Run from medixmart_app:

```sh
flutter pub get
flutter analyze
flutter test test/unit/report_export_test.dart
flutter test test/widget/reports_screen_test.dart
```

Manual verification using the test database: load Sales and Stock, choose a sales date range, export each format, open the files in Excel, verify all rows and totals (including multiple pages and zero-row reports), check CSV formula-like text and non-ASCII characters, confirm export errors are handled, and verify browser and Windows output paths.

Status: implementation and test source committed; Flutter SDK and runtime are not available to the authoring environment, so analyzer, test execution and file-opening checks remain pending. Obtain team approval for the feature-freeze scope before merge.

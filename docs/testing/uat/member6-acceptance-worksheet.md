# Medixmart Plus — user acceptance testing worksheet

**Status: awaiting execution and acceptance.** No participant, result, or signature has been fabricated.

Date: __________  
Build SHA / release: __________  
Test database (synthetic data only): __________  
Platform and OS/browser: __________  
Facilitator: __________  
Participant and role (with consent): __________

## Preconditions

- Test backend healthy; migrated test database and authorized admin/pharmacist accounts available.
- Supplier and batch endpoints integrated and verified. Do not mark stock receiving or successful checkout as passed when prerequisites are missing.
- Reports and export module present; spreadsheet application available.
- Obtain permission before screenshots; obscure names, credentials, tokens and identifiable customer data.

## Acceptance scenarios

Mark Pass / Fail / Blocked / Not run only after executing the scenario. Include evidence filenames and defect IDs as appropriate.

| ID | Participant | Task | Acceptance criteria | Actual result / status | Evidence / defect |
| --- | --- | --- | --- | --- | --- |
| UAT-01 | Admin, pharmacist | Configure server and sign in | Correct role workspace; understandable error for invalid credentials | Not run | |
| UAT-02 | Admin | Add/search medicine, category and supplier | Records persist and are searchable; validation prevents invalid input | Not run | |
| UAT-03 | Authorized stock staff | Receive two batches of the same medicine with different expiry dates | Correct batch details and available stock | Not run | |
| UAT-04 | Pharmacist | Complete a cash sale; try quantity greater than eligible stock | Correct receipt and stock deduction; invalid sale rejected without partial writes | Not run | |
| UAT-05 | Authorized staff | Create a credit sale and record a repayment | Correct outstanding balance and transaction history | Not run | |
| UAT-06 | Admin, pharmacist | Review low-stock and expiry alerts | Relevant notices, correct available stock and expiry dates | Not run | |
| UAT-07 | Admin, pharmacist | Open Reports; choose sales date range and switch to Stock | Correct records and summary totals; clear empty/error states | Not run | |
| UAT-08 | Admin, pharmacist | Download CSV and Excel from both reports | Files open, all rows and totals match report, selected dates preserved | Not run | |
| UAT-09 | Admin, pharmacist | Use Windows and Android target screens; repeat after reconnect | Controls accessible; report reload succeeds; exported file can be located | Not run | |
| UAT-10 | Admin | Access administration; verify pharmacist cannot access admin-only operations | Role separation enforced; errors understandable | Not run | |

## Feedback and decision

Ease of use (1–5): ____  
Are any essential tasks missing or confusing? ____________________  
Observed defects / evidence references: ____________________  
Requested improvements (separate from release blockers): ____________________  

Acceptance decision (choose after execution): Accepted / Accepted with agreed conditions / Not accepted

Unresolved conditions, responsible owner and due date: ____________________  

Pharmacy representative (name/signature/date): ____________________  
Project representative (name/signature/date): ____________________  

A blank signature or an unexecuted scenario does not indicate acceptance. Store any signed evidence only in an approved restricted location; do not commit personal information or signatures to the public repository.

# Scheduled Jobs, Observability & Graceful Shutdown Review (M1-W6-02)

**Author:** Member 1 (System Architect & Backend Lead)  
**Scope:** Background job lifecycle, audit logging, duplicate birthday greeting prevention, production test-route gating, and graceful server shutdown.

---

## 1. Central Job Registry & Observability (`src/jobs/index.js`)

All scheduled background jobs (`expiryJob` and Member 5's `birthdayJob`) are managed centrally by `jobManager`:

- **`jobManager.registerJob(name, jobModule)`**: Registers any job exposing `{ start(), stop(), getStatus() }`.
- **`GET /api/jobs/status` (Admin only)**: Returns live scheduler status (`isScheduled`, `isRunning`, `lastRunTime`, `lastRunStatus`, `lastRunStats`) alongside the 20 most recent entries from `job_execution_logs`.
- **`job_execution_logs` Table**: Persists `job_name`, `trigger_source`, `status` (`running`, `success`, `failed`, `skipped`), `summary` (JSONB), `error_message`, `duration_ms`, and timestamps.

---

## 2. Duplicate Birthday Messaging Prevention (`customer_message_logs`)

Migration `07_create_job_observability_and_birthday_guard.sql` introduces the `customer_message_logs` table with a database-level uniqueness constraint:

```sql
CONSTRAINT uq_customer_message_per_day UNIQUE (customer_id, message_type, sent_date)
```

### Integration Contract for Member 5 (`birthdayJob.js`)
Before dispatching a birthday greeting, `birthdayJob.js` must insert into `customer_message_logs` with `ON CONFLICT DO NOTHING RETURNING id` (or handle `23505`):
- If a row is inserted, proceed to send the greeting.
- If `0` rows are returned (conflict on `(customer_id, 'birthday', CURRENT_DATE)`), skip sending—guaranteeing a customer **never** receives two birthday greetings on the same calendar date even across server restarts or overlapping triggers.

---

## 3. Production Guard for Development/Test Endpoints (`src/middleware/devOnly.js`)

All routes under `/api/test/*` (including `/api/test/send-birthday`) are gated by `devOnly` in `src/app.js`:
- When `NODE_ENV === 'production'`, any request to `/api/test/*` is immediately rejected with `403 Forbidden` (`DEV_ENDPOINT_DISABLED`).
- In development/test environments, requests pass through to mounted test routers (or 404 if unmounted).

---

## 4. Graceful Shutdown Sequence (`src/server.js`)

On `SIGINT` or `SIGTERM`:
1. **Idempotency Guard:** Duplicate signals are ignored once `isShuttingDown === true`.
2. **Pause Cron Triggers:** `jobManager.stopAll()` halts all `node-cron` tasks so no new runs start.
3. **Stop Accepting HTTP Connections:** `server.close()` + `server.closeIdleConnections()` stops new requests while letting active HTTP requests finish.
4. **Drain In-Flight Background Jobs:** `await jobManager.waitForIdle(5000)` waits for any active job (`isRunning === true`) to finish cleanly.
5. **Drain PostgreSQL Pool:** `await db.closePool()` closes all pooled connections before exiting with code `0` (with a 10s forced-exit safety timer).


'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const { randomBytes } = require('node:crypto');

test('Member 4 checkout and customer repayments through authenticated APIs',
  { skip: process.env.POS_CREDIT_TEST !== '1' }, async t => {
    const db = require('../../src/config/db');
    try {
      const target = (await db.query('SELECT current_database() AS name')).rows[0].name;
      assert.match(target, /^postest_[0-9a-f]{10}$/,
        'Use a disposable migrated database named postest_ plus ten hexadecimal characters');
      for (const table of ['customers', 'medicines', 'sales']) {
        // Table names are fixed test constants.
        const result = await db.query('SELECT count(*)::int AS n FROM ' + table);
        assert.equal(result.rows[0].n, 0, 'Start with an empty ' + table + ' table');
      }
      const request = require('supertest');
      const bcrypt = require('bcrypt');
      const app = require('../../src/app');
      const password = randomBytes(24).toString('hex');
      const cashier = (await db.query(
        "INSERT INTO users(username,password_hash,role) VALUES($1,$2,'pharmacist') RETURNING id",
        ['repayment_fixture', await bcrypt.hash(password, 10)]
      )).rows[0].id;
      const login = await request(app).post('/api/auth/login')
        .send({ username: 'repayment_fixture', password }).expect(200);
      const token = login.body.data.token;
      const api = (method, path) => request(app)[method](path).auth(token, { type: 'bearer' });
      const category = (await db.query(
        "INSERT INTO categories(name) VALUES('Repayment fixtures') RETURNING id"
      )).rows[0].id;
      const medicine = (await db.query(
        "INSERT INTO medicines(category_id,name,strength,selling_price) VALUES($1,'Training Tablets','500 mg',20) RETURNING id",
        [category]
      )).rows[0].id;
      const supplier = (await db.query(
        "INSERT INTO suppliers(name,phone) VALUES('Training Supplier','0110000000') RETURNING id"
      )).rows[0].id;
      for (const [number, quantity, months] of [['REPAY-A', 10, 2], ['REPAY-B', 20, 12]]) {
        await db.query(
          `INSERT INTO batches(medicine_id,supplier_id,batch_number,initial_quantity,current_quantity,
             purchase_price,selling_price,received_date,expiry_date)
           VALUES($1,$2,$3,$4,$4,14,20,CURRENT_DATE,CURRENT_DATE + ($5::int * INTERVAL '1 month'))`,
          [medicine, supplier, number, quantity, months]);
      }
      const makeCustomer = async phone => {
        const res = await api('post', '/api/customers').send({
          name: 'Repayment Training', phone, credit_limit: 100
        }).expect(201);
        assert.equal(Number(res.body.data.current_balance), 0);
        return res.body.data.id;
      };
      const customer = await makeCustomer('0770000001');
      const stock = async () => (await db.query(
        'SELECT batch_number,current_quantity FROM batches WHERE medicine_id=$1 ORDER BY batch_number',
        [medicine])).rows;
      const balance = async id => Number(
        (await api('get', '/api/customers/' + id).expect(200)).body.data.current_balance);
      const outstanding = async () =>
        (await api('get', '/api/customers/outstanding-credit').expect(200)).body;
      const checkout = async (quantity, extra = {}) =>
        (await api('post', '/api/sales').send({
          payment_type: 'cash', items: [{ medicine_id: medicine, quantity }], ...extra
        }).expect(201)).body.data.sale.id;
      const pay = (id, amount, method = 'cash') =>
        api('post', '/api/customers/' + id + '/payments')
          .send({ amount, payment_method: method });
      const detail = async id => (await api('get', '/api/sales/' + id).expect(200)).body.data;
      const storedPayments = async id => (await db.query(
        'SELECT amount,payment_method,recorded_by FROM credit_payments WHERE customer_id=$1 ORDER BY id',
        [id])).rows;
      let cashId, creditId, splitId, cashReceipt, creditReceipt, splitReceipt;

      await t.test('cash, discounted credit and split sales reconcile FEFO and debt', async () => {
        cashId = await checkout(15);
        cashReceipt = await detail(cashId);
        assert.equal(Number(cashReceipt.sale.total_amount), 300);
        assert.equal(Number(cashReceipt.sale.paid_amount), 300);
        assert.equal(Number(cashReceipt.sale.credit_amount), 0);
        assert.equal(cashReceipt.sale.payment_status, 'paid');
        assert.deepEqual(cashReceipt.items.map(i => [i.batch_number, i.quantity]),
          [['REPAY-A', 10], ['REPAY-B', 5]]);
        creditId = await checkout(3, { customer_id: customer, payment_type: 'credit', discount_amount: 5 });
        splitId = await checkout(3, { customer_id: customer, payment_type: 'split', paid_amount: 15 });
        creditReceipt = await detail(creditId);
        splitReceipt = await detail(splitId);
        assert.equal(Number(creditReceipt.sale.total_amount), 55);
        assert.equal(Number(creditReceipt.sale.paid_amount), 0);
        assert.equal(Number(creditReceipt.sale.credit_amount), 55);
        assert.equal(creditReceipt.sale.payment_status, 'unpaid');
        assert.equal(Number(splitReceipt.sale.total_amount), 60);
        assert.equal(Number(splitReceipt.sale.paid_amount), 15);
        assert.equal(Number(splitReceipt.sale.credit_amount), 45);
        assert.equal(splitReceipt.sale.payment_status, 'partial');
        assert.equal(await balance(customer), 100);
        const report = await outstanding();
        assert.equal(report.data.find(c => c.id === customer).current_balance, '100.00');
        assert.equal(Number(report.meta.total), 100);
        assert.deepEqual(await stock(), [
          { batch_number: 'REPAY-A', current_quantity: 0 },
          { batch_number: 'REPAY-B', current_quantity: 9 }
        ]);
      });

      await t.test('partial payment, overpayment rejection and final settlement preserve stock', async () => {
        const before = await stock();
        const partial = await pay(customer, '25.00').expect(201);
        assert.equal(Number(partial.body.data.current_balance), 75);
        assert.equal(await balance(customer), 75);
        const report = await outstanding();
        assert.equal(Number(report.meta.total), 75);
        assert.ok(report.data.find(c => c.id === customer).last_payment_date);
        for (const amount of ['76.00', '0', '-1', '1.001']) {
          const rejected = await pay(customer, amount).expect(400);
          assert.equal(rejected.body.error.code, 'VALIDATION_ERROR');
        }
        assert.equal(await balance(customer), 75);
        assert.equal((await storedPayments(customer)).length, 1);
        await pay(customer, '75.00', 'bank_transfer').expect(201);
        assert.equal(await balance(customer), 0);
        const settled = await outstanding();
        assert.equal(settled.data.some(c => c.id === customer), false);
        assert.equal(Number(settled.meta.total), 0);
        assert.deepEqual(await storedPayments(customer), [
          { amount: '25.00', payment_method: 'cash', recorded_by: cashier },
          { amount: '75.00', payment_method: 'bank_transfer', recorded_by: cashier }
        ]);
        assert.deepEqual(await stock(), before);
      });

      await t.test('reopened receipts retain the original sale amounts and batch lines after repayment', async () => {
        assert.deepEqual(await detail(cashId), cashReceipt);
        assert.deepEqual(await detail(creditId), creditReceipt);
        assert.deepEqual(await detail(splitId), splitReceipt);
      });

      await t.test('simultaneous repayments cannot overpay the same debt', async () => {
        const second = await makeCustomer('0770000002');
        const id = await checkout(2, { customer_id: second, payment_type: 'credit' });
        const saved = await detail(id);
        const before = await stock();
        assert.ok(db.pool.options.max >= 3,
          'Concurrent repayments need at least three pool connections');
        const blocker = await db.getClient();
        const repaymentRequests = [];
        let coordinationError;
        let waitingReaders = [];
        let completedCount = 0;
        try {
          await blocker.query('BEGIN');
          await blocker.query('SELECT id FROM customers WHERE id=$1 FOR UPDATE', [second]);
          // Hold the customer row until both HTTP handlers are waiting to read it.
          repaymentRequests.push(
            Promise.resolve(pay(second, '30.00').timeout({ response: 15000, deadline: 20000 })),
            Promise.resolve(pay(second, '30.00').timeout({ response: 15000, deadline: 20000 }))
          );
          // Observe early rejections without abandoning the other request.
          for (const repayment of repaymentRequests) {
            void repayment.then(
              () => { completedCount++; },
              () => { completedCount++; }
            );
          }
          const deadline = Date.now() + 8000;
          do {
            // Activity statistics otherwise retain the first snapshot in this transaction.
            await blocker.query('SELECT pg_stat_clear_snapshot()');
            const activity = await blocker.query(
              'SELECT pid, query FROM pg_stat_activity ' +
              "WHERE datname=current_database() AND wait_event_type='Lock' " +
              'AND pid <> pg_backend_pid()');
            waitingReaders = activity.rows.filter(row => /^\s*SELECT\b/i.test(row.query));
            if (waitingReaders.length === 2) break;
            await new Promise(resolve => setTimeout(resolve, 20));
          } while (Date.now() < deadline && completedCount === 0);
          assert.equal(waitingReaders.length, 2,
            'Both repayment transactions must wait on the held customer row before release');
          assert.equal(completedCount, 0, 'Neither repayment may complete before release');
          const payments = await blocker.query(
            'SELECT count(*)::int AS n FROM credit_payments WHERE customer_id=$1', [second]);
          assert.equal(payments.rows[0].n, 0);
        } catch (error) {
          coordinationError = error;
        } finally {
          try {
            await blocker.query('ROLLBACK');
          } catch (error) {
            coordinationError = coordinationError
              ? new AggregateError([coordinationError, error], 'Coordination and rollback failed')
              : error;
          } finally {
            blocker.release();
          }
        }
        // Always wait for each request after releasing the row, including failures.
        const outcomes = await Promise.allSettled(repaymentRequests);
        const failures = outcomes.filter(outcome => outcome.status === 'rejected')
          .map(outcome => outcome.reason);
        if (failures.length > 0) {
          if (coordinationError) failures.push(coordinationError);
          throw new AggregateError(failures, 'Repayment requests failed after both settled');
        }
        if (coordinationError) throw coordinationError;
        const results = outcomes.map(outcome => outcome.value);
        assert.deepEqual(results.map(r => r.status).sort(), [201, 400]);
        assert.equal(await balance(second), 10);
        assert.equal((await storedPayments(second)).length, 1);
        await pay(second, '10.00', 'card').expect(201);
        assert.equal(await balance(second), 0);
        assert.equal((await storedPayments(second)).length, 2);
        assert.deepEqual(await stock(), before);
        assert.deepEqual(await detail(id), saved);
        assert.equal(Number((await outstanding()).meta.total), 0);
      });
    } finally {
      await db.pool.end();
    }
  });

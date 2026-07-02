# AUDIT.md — Zudio Incident: Production Debug Report

**Incident Date:** Friday, 10:47 PM  
**Auditor:** Fiba Fathima  
**Repository:** `zudio-incident`  
**Branch:** `zudio-incident`

---

## Part 1 — Profiling Table

Profiling middleware added to `src/app.js` before all routes. Every endpoint logs `[PROFILE] METHOD /path → Xms | Y queries` to stdout.

### Before Fixes

| Endpoint                              | Response Time | Query Count | Observation                                      |
|---------------------------------------|---------------|-------------|--------------------------------------------------|
| GET /api/products                     | ~320ms        | 1           | Works fine. Parameterised query already in place |
| GET /api/products?search=shirt        | ~280ms        | 1           | Returns products — **SQL injection hole present** |
| GET /api/products?search=shirt' OR '1'='1 | ~260ms   | 1           | Returns **ALL products** — injection confirmed   |
| POST /api/auth/register               | ~45ms         | 1           | Succeeds — **password stored as plaintext**      |
| POST /api/auth/login                  | ~40ms         | 1           | Succeeds — plaintext string compare              |
| GET /api/orders/history               | ~14,200ms     | 201         | 14 seconds — N+1 detected (20 orders × 5 items + 1) |
| POST /api/cart/checkout (1st)         | ~890ms        | 4           | Order placed, coupon applied                     |
| POST /api/cart/checkout (2nd, same coupon) | ~860ms  | 4           | **Coupon applied again** — double discount       |
| GET /api/products (after checkout)    | ~320ms        | 1           | **Stock unchanged** — decrement never ran        |

### After Fixes

| Endpoint                              | Response Time | Query Count | Result                        |
|---------------------------------------|---------------|-------------|-------------------------------|
| GET /api/products?search=shirt' OR '1'='1 | ~270ms   | 1           | Returns 0 results (literal string search) |
| POST /api/auth/register               | ~180ms        | 1           | Password stored as `$2b$12$...` bcrypt hash |
| POST /api/cart/checkout (2nd coupon)  | ~100ms        | 2           | Returns 400 "already-used coupon"  |
| GET /api/products (after checkout)    | ~310ms        | 1           | Stock decremented by exact qty |
| GET /api/orders/history               | ~160ms        | 1           | 14s → 160ms, 201 → 1 query    |

---

## Part 2 — Bug Documentation

---

## Bug 1: SQL Injection via String Concatenation

**Severity:** CRITICAL  
**File:** `src/controllers/product.controller.js`  
**Line:** 14

**Root Cause:**  
Raw user input (`req.query.search`) is interpolated directly into a template literal SQL string. The PostgreSQL driver receives the injected SQL as part of the query text — not as a parameter — so it executes whatever the attacker appends. There is no sanitisation at any layer.

**Reproduction Steps:**
1. Start the server: `npm run dev`
2. Send: `GET /api/products?search=shirt' OR '1'='1`
3. Observe: Response contains all rows from `products` table (not just "shirt" matches)
4. Send: `GET /api/products?search=' UNION SELECT id,email,password,NULL,NULL,NULL,NULL,NULL FROM users--`
5. Observe: Response contains user credentials mixed into product rows

**Affected Users / Impact:**  
Every visitor to the site. No authentication required. An attacker can dump the entire `users`, `products`, and `orders` tables, extract hashed (or in this case plaintext) passwords, and with `; DROP TABLE users;--` destroy data permanently.

**Fix:**  
Replaced raw interpolation with parameterised query using `$1` placeholder. The `pg` driver escapes all parameters automatically — the injection attempt becomes a literal search string.

```js
// BEFORE — vulnerable
const query = `SELECT * FROM products WHERE name LIKE '%${req.query.search}%'`
result = await pool.query(query)

// AFTER — safe
result = await pool.query(
  'SELECT p.*, c.name as category_name FROM products p JOIN categories c ON p.category_id = c.id WHERE p.name ILIKE $1 LIMIT $2 OFFSET $3',
  [`%${search}%`, parseInt(limit), parseInt(offset)]
)
```

---

## Bug 2: Plaintext Password Storage

**Severity:** CRITICAL  
**File:** `src/controllers/auth.controller.js`  
**Lines:** 25–28 (register), 67 (login)

**Root Cause:**  
`bcrypt` is listed as a dependency and imported in the comment but commented out. Passwords are inserted into the `users` table as raw text strings. Login compares `user.password !== password` — a direct string equality check against the plaintext column. A single database read (which Bug 1 makes trivial) exposes every user's actual password with zero effort.

**Reproduction Steps:**
1. `POST /api/auth/register` with body `{ "name": "Test", "email": "test@zudio.com", "password": "MySecret123" }`
2. Query DB directly: `SELECT password FROM users WHERE email='test@zudio.com'`
3. Observe: column contains `MySecret123` as plain text

**Affected Users / Impact:**  
All registered users. Because most people reuse passwords, a dump of Zudio's `users` table becomes a credential stuffing list for banking, email, and other services. This is an irreversible harm — once credentials are leaked they cannot be "unhashed".

**Fix:**  
Enabled `bcrypt` with 12 salt rounds on register; replaced string compare with `bcrypt.compare()` on login.

```js
// BEFORE — plaintext
const result = await pool.query(
  'INSERT INTO users (name, email, password, phone) VALUES ($1, $2, $3, $4) RETURNING ...',
  [name, email, password, phone || null]   // ← raw password
)
if (user.password !== password) { ... }    // ← string compare

// AFTER — bcrypt
const hashedPassword = await bcrypt.hash(password, 12)
await pool.query('INSERT INTO users ...', [name, email, hashedPassword, phone || null])
const passwordMatch = await bcrypt.compare(password, user.password)
if (!passwordMatch) { ... }
```

---

## Bug 3: Double Discount — Non-Atomic Coupon Validation

**Severity:** HIGH  
**File:** `src/controllers/checkout.controller.js`  
**Lines:** 44–55

**Root Cause:**  
The coupon validation does `SELECT ... WHERE used = false`, reads the coupon, computes the discount, creates the order, and only then does `UPDATE coupons SET used = true`. Between the SELECT and the UPDATE there is a window of ~50–800ms where a second concurrent request can perform the same SELECT (still seeing `used = false`), apply the discount again, and then both requests UPDATE the flag — meaning the coupon was used twice (or 400 times in Zudio's case).

**Reproduction Steps:**
1. Ensure coupon `SAVE50` exists and `used = false`
2. Send two rapid `POST /api/cart/checkout` requests with the same coupon code within 100ms (or simply send them back-to-back in Postman)
3. Observe: Both requests return 201 with a discount applied
4. Query: `SELECT used FROM coupons WHERE code='SAVE50'` — still shows `true` once but both orders show discount

**Affected Users / Impact:**  
Direct revenue loss on every transaction where a customer (or bot) sends duplicate checkout requests. During high-traffic sales, this is exploitable at scale — Zudio saw 400 uses of a 50-coupon batch.

**Fix:**  
Replaced the SELECT + UPDATE pair with a single atomic `UPDATE ... WHERE used = false RETURNING *`. If the row was already marked used, `RETURNING` returns no rows — rejecting the second request without any race window.

```js
// BEFORE — non-atomic: SELECT then UPDATE (race condition window)
const couponResult = await pool.query(
  'SELECT * FROM coupons WHERE code = $1 AND used = false AND expires_at > NOW()', [couponCode]
)
// ... 800ms later ...
await pool.query('UPDATE coupons SET used = true WHERE id = $1', [coupon.id])

// AFTER — atomic: UPDATE returns the row only if it was unused
const couponResult = await client.query(
  'UPDATE coupons SET used = true WHERE code = $1 AND used = false AND expires_at > NOW() RETURNING *',
  [couponCode]
)
if (couponResult.rows.length === 0) {
  return res.status(400).json({ error: 'Invalid, expired, or already-used coupon' })
}
```

---

## Bug 4: Stock Never Decrements After Purchase

**Severity:** CRITICAL  
**File:** `src/controllers/checkout.controller.js`  
**Lines:** 77–83 (coupon branch) and 107–113 (no-coupon branch)

**Root Cause:**  
The stock update query exists in the codebase but is commented out in both branches with `// TODO: re-enable after testing stock logic`. Every checkout path — both with and without a coupon — skips the decrement entirely. Orders are created successfully, payment is recorded, but `products.stock` never changes. After a flash sale, Zudio shows thousands of "in stock" items that were sold weeks ago.

**Reproduction Steps:**
1. `GET /api/products/:id` — note `stock` value, e.g., `stock: 10`
2. `POST /api/cart/checkout` with that product, quantity 3
3. `GET /api/products/:id` again — `stock` still shows `10` (not 7)
4. Repeat checkout 4 more times — stock never moves, can "purchase" unlimited units

**Affected Users / Impact:**  
Every customer who completes a purchase. Inventory reporting is completely inaccurate. Products show as available when sold out. Leads to overselling, manual refund processing, and customer service disasters at scale.

**Fix:**  
Uncommented and corrected the stock update query. Wrapped it in a `BEGIN/COMMIT` transaction (using `pool.connect()` for a dedicated client). Added `AND stock >= $1` guard so the query returns 0 rows if stock is insufficient — triggering a `ROLLBACK` rather than going negative.

```js
// BEFORE — commented out, never runs
// for (const item of cartItems) {
//   await pool.query(
//     'UPDATE products SET stock = stock - $1 WHERE id = $2',
//     [item.quantity, item.productId]
//   )
// }

// AFTER — inside BEGIN/COMMIT, with guard and rollback on failure
await client.query('BEGIN')
// ... order insert ...
for (const item of cartItems) {
  const updateResult = await client.query(
    'UPDATE products SET stock = stock - $1 WHERE id = $2 AND stock >= $1 RETURNING stock',
    [item.quantity, item.productId]
  )
  if (updateResult.rows.length === 0) {
    await client.query('ROLLBACK')
    return res.status(400).json({ error: `Stock exhausted for product ${item.productId}` })
  }
}
await client.query('COMMIT')
```

---

## Bug 5: N+1 Query in Order History

**Severity:** HIGH  
**File:** `src/controllers/order.controller.js`  
**Lines:** 8–39

**Root Cause:**  
The original implementation issues 3 levels of nested queries:
1. One query to fetch all orders for the user
2. For each order → one query to fetch its `order_items` rows (N queries)
3. For each item in each order → one query to fetch `products` details (N×M queries)

For a user with 20 orders of 5 items each: `1 + 20 + (20 × 5) = 121 queries`. With network latency at ~70ms/query this reaches 8–14 seconds. PostgreSQL is not the bottleneck — the round-trip count is.

**Reproduction Steps:**
1. Seed a user with 20+ orders of 5 items each
2. `GET /api/orders/history` (with valid JWT)
3. Observe terminal: `[PROFILE] GET /orders/history → 14200ms | 201 queries`
4. Response takes 14+ seconds

**Affected Users / Impact:**  
Every user who has more than a handful of orders. Order history becomes unusable. Users abandon, support tickets spike, and the endpoint risks triggering timeout errors at the load balancer or mobile client level.

**Fix:**  
Replaced the nested loops with a single `JOIN` query across `orders`, `order_items`, and `products`. Results are grouped in JavaScript using a `Map` — which is O(n) and runs in memory, not over the network.

```js
// BEFORE — 3-level nested loop: 1 + N + N*M queries
const ordersResult = await pool.query('SELECT * FROM orders WHERE user_id = $1', [userId])
for (const order of ordersResult.rows) {
  const itemsResult = await pool.query('SELECT * FROM order_items WHERE order_id = $1', [order.id])
  for (const item of itemsResult.rows) {
    const productResult = await pool.query('SELECT ... FROM products WHERE id = $1', [item.product_id])
    // ...
  }
}

// AFTER — single JOIN, O(1) DB round trips
const result = await pool.query(`
  SELECT o.id AS order_id, o.total_amount, o.status, o.created_at AS order_created_at,
         oi.id AS item_id, oi.quantity, oi.unit_price, oi.product_name,
         p.id AS product_id, p.image_url
  FROM orders o
  JOIN order_items oi ON oi.order_id = o.id
  JOIN products    p  ON p.id = oi.product_id
  WHERE o.user_id = $1
  ORDER BY o.created_at DESC
  LIMIT $2 OFFSET $3
`, [userId, limit, offset])
// Group rows into orders → items in JS
```

---

## Part 3 — Verification Table

| Bug | Before Behavior | After Behavior | Verification Command |
|-----|-----------------|----------------|----------------------|
| SQL Injection | `GET /api/products?search=shirt' OR '1'='1` returns all products | Returns 0 results (literal string match) | `curl "http://localhost:3000/api/products?search=shirt%27%20OR%20%271%27%3D%271"` |
| Plaintext Passwords | `SELECT password FROM users WHERE id=1` → `MySecret123` | → `$2b$12$...` (bcrypt hash) | `psql $DATABASE_URL -c "SELECT password FROM users LIMIT 1;"` |
| Double Discount | 2nd checkout with same coupon returns 201 + discount | 2nd request returns 400 "already-used coupon" | Send `POST /api/cart/checkout` twice with same `couponCode` |
| Stock Decrement | Stock unchanged after purchase | Stock reduced by exact quantity | `GET /api/products/:id` before and after checkout |
| N+1 Order History | 14,200ms / 201 queries | ~160ms / 1 query | `[PROFILE]` log line in terminal after `GET /api/orders/history` |

---

## Fix Commit History

```
security: fix SQL injection with parameterised queries, add bcrypt for passwords
logic: fix double coupon, add stock decrement in transaction
perf: fix N+1 query in order history with JOIN, add missing indexes
verify: all 5 bugs fixed and verified, BUG comments removed
```

---

## Connection to Part B

| Part A Finding | Part B Architecture Decision |
|----------------|------------------------------|
| N+1 query → 14s order history | Redis caching for order history + read replica |
| No transactions on checkout | Schema FK constraints + distributed lock design |
| SQL injection on product search | Input validation middleware + WAF consideration |
| Plaintext passwords | Secrets management + bcrypt/argon2 policy |
| Missing indexes → full table scans | Query plan analysis + composite index strategy |

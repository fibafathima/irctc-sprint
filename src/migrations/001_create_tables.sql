-- Migration: 001_create_tables
-- Zudio e-commerce schema

-- clean up if re-running (handy during dev)
DROP TABLE IF EXISTS order_items CASCADE;
DROP TABLE IF EXISTS orders CASCADE;
DROP TABLE IF EXISTS coupons CASCADE;
DROP TABLE IF EXISTS products CASCADE;
DROP TABLE IF EXISTS categories CASCADE;
DROP TABLE IF EXISTS users CASCADE;

-- ------------------------------------------------------------
-- categories
-- ------------------------------------------------------------
CREATE TABLE categories (
  id          SERIAL PRIMARY KEY,
  name        VARCHAR(100) UNIQUE NOT NULL,
  description TEXT,
  created_at  TIMESTAMP DEFAULT NOW()
);

-- ------------------------------------------------------------
-- users
-- password stored as bcrypt hash (min 60 chars)
-- ------------------------------------------------------------
CREATE TABLE users (
  id         SERIAL PRIMARY KEY,
  name       VARCHAR(255),
  email      VARCHAR(255) UNIQUE NOT NULL,
  password   TEXT NOT NULL,
  phone      VARCHAR(20),
  role       VARCHAR(20) DEFAULT 'customer' CHECK (role IN ('customer', 'admin')),
  created_at TIMESTAMP DEFAULT NOW()
);

-- ------------------------------------------------------------
-- products
-- stock has CHECK so it cannot go negative
-- ------------------------------------------------------------
CREATE TABLE products (
  id          SERIAL PRIMARY KEY,
  name        VARCHAR(255),
  description TEXT,
  price       NUMERIC(10, 2),
  stock       INTEGER DEFAULT 0 CHECK (stock >= 0),
  category_id INTEGER REFERENCES categories(id),
  image_url   TEXT,
  created_at  TIMESTAMP DEFAULT NOW()
);
-- FIX: index for category browsing (was a full table scan)
CREATE INDEX idx_products_category_id ON products(category_id);

-- ------------------------------------------------------------
-- orders
-- user_id NOT NULL enforced
-- ------------------------------------------------------------
CREATE TABLE orders (
  id               SERIAL PRIMARY KEY,
  user_id          INTEGER NOT NULL REFERENCES users(id),
  total_amount     NUMERIC(10, 2),
  discount         NUMERIC(10, 2) DEFAULT 0,
  shipping_address TEXT,
  status           VARCHAR(50) DEFAULT 'pending',
  created_at       TIMESTAMP DEFAULT NOW(),
  updated_at       TIMESTAMP DEFAULT NOW()
);
-- FIX: index so order history lookup is O(log n), not O(n)
CREATE INDEX idx_orders_user_id ON orders(user_id);

-- ------------------------------------------------------------
-- order_items
-- quantity CHECK prevents negative values
-- ------------------------------------------------------------
CREATE TABLE order_items (
  id            SERIAL PRIMARY KEY,
  order_id      INTEGER NOT NULL REFERENCES orders(id),
  product_id    INTEGER REFERENCES products(id),
  product_name  VARCHAR(255),
  product_price NUMERIC(10, 2),
  quantity      INTEGER CHECK (quantity > 0),
  unit_price    NUMERIC(10, 2),
  created_at    TIMESTAMP DEFAULT NOW()
);
-- FIX: index so JOIN on order_id is O(log n), not O(n)
CREATE INDEX idx_order_items_order_id ON order_items(order_id);

-- ------------------------------------------------------------
-- coupons
-- single-use coupons — atomic update prevents double-use race condition
-- ------------------------------------------------------------
CREATE TABLE coupons (
  id              SERIAL PRIMARY KEY,
  code            VARCHAR(50) UNIQUE NOT NULL,
  discount_amount NUMERIC(10, 2),
  used            BOOLEAN DEFAULT false,
  expires_at      TIMESTAMP,
  created_at      TIMESTAMP DEFAULT NOW()
);

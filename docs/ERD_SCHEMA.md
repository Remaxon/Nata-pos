# NATA POS — ERD Fisik & Skema Database (Drift SQLite + Supabase PostgreSQL)

Seluruh skema memakai **UUID v4 (`TEXT` di SQLite, `UUID` di PostgreSQL)** sebagai primary key, **`INTEGER`** untuk semua nilai Rupiah dan stok dasar, serta timestamp **ISO-8601 UTC**.

## 1. Diagram ERD (Mermaid)

```mermaid
erDiagram
    stores ||--o{ users : "memiliki"
    stores ||--o{ products : "menyimpan"
    stores ||--o{ transactions : "mencatat"
    stores ||--o{ kasbon_records : "mengelola"
    stores ||--o{ stock_price_logs : "merekam"

    users ||--o{ transactions : "melayani (cashier_id)"
    users ||--o{ kasbon_payments : "menerima"
    users ||--o{ stock_price_logs : "melakukan (actor)"

    products ||--o{ product_units : "memiliki satuan"
    products ||--o{ transaction_items : "terjual pada"
    products ||--o{ stock_price_logs : "dicatat mutasinya"

    transactions ||--|{ transaction_items : "berisi"
    transactions ||--o| kasbon_records : "membuat piutang"
    kasbon_records ||--o{ kasbon_payments : "dicicil melalui"

    stores {
        text store_id PK
        text store_name
        text address
        text phone
        text logo_path
        text qris_image_path
        text plan_type "FREE | PRO"
        text cloud_account_email
        text receipt_header
        text receipt_footer
        int paper_size "58 | 80"
        int min_stock_default
        text device_code "D1..Dn"
        text updated_at
    }

    users {
        text user_id PK
        text store_id FK
        text full_name
        text role "MASTER | KASIR"
        text pin_hash
        text pin_salt
        bool is_active
        int failed_attempts
        text locked_until
        text device_id
        text last_login_at
        text updated_at
    }

    products {
        text product_id PK
        text store_id FK
        text barcode "nullable"
        text name
        text category
        text base_unit
        int cost_price "HPP"
        int sell_price
        int stock_qty "base unit"
        int min_stock
        text expired_date
        bool is_archived "soft delete"
        text archived_at
        text sync_status
        text updated_at
    }

    product_units {
        text unit_id PK
        text product_id FK
        text unit_name
        int conversion_qty
        int unit_price
        bool is_base
        text updated_at
    }

    transactions {
        text trx_id PK
        text store_id FK
        text invoice_no UK
        text cashier_id FK
        text trx_date
        int subtotal
        int discount_amount
        int total_amount
        int paid_amount
        int change_amount
        text payment_method "TUNAI|TRANSFER|QRIS|KASBON"
        text status "COMPLETED | VOID"
        text void_reason
        text void_by_user_id
        text void_at
        text sync_status
        text updated_at
    }

    transaction_items {
        text item_id PK
        text trx_id FK
        text product_id FK
        text product_name_snapshot
        text unit_name_snapshot
        int conversion_qty_snapshot
        int qty
        int sell_price_snapshot
        int cost_price_snapshot "HPP snapshot"
        int item_discount
        int line_subtotal
    }

    kasbon_records {
        text kasbon_id PK
        text store_id FK
        text trx_id FK
        text customer_name
        text customer_phone
        int total_debt
        int paid_debt
        text status "BELUM_LUNAS|LUNAS|VOID"
        text sync_status
        text updated_at
    }

    kasbon_payments {
        text payment_id PK
        text kasbon_id FK
        text store_id FK
        int amount
        text payment_method "TUNAI|TRANSFER|QRIS"
        text received_by_user_id FK
        text paid_at
        text note
        text sync_status
    }

    stock_price_logs {
        text log_id PK
        text store_id FK
        text product_id FK
        text actor_user_id FK
        text actor_role "MASTER | KASIR"
        text action_type "RESTOCK|PRICE_UPDATE|RETUR|SALE|VOID_RESTORE"
        int stock_delta
        int old_value
        int new_value
        text note
        text created_at
        text sync_status
    }

    sync_queue {
        text queue_id PK
        text entity_type
        text entity_id
        text operation "UPSERT | DELTA"
        text payload_json
        int retry_count
        text last_error
        text status "PENDING|SYNCING|FAILED"
        text created_at
    }
```

## 2. DDL SQLite (Drift + FTS5) — Acuan Implementasi Lokal

```sql
-- 1. Stores
CREATE TABLE stores (
  store_id TEXT PRIMARY KEY,
  store_name TEXT NOT NULL,
  address TEXT DEFAULT '',
  phone TEXT DEFAULT '',
  logo_path TEXT,
  qris_image_path TEXT,
  plan_type TEXT NOT NULL DEFAULT 'FREE' CHECK (plan_type IN ('FREE', 'PRO')),
  cloud_account_email TEXT,
  receipt_header TEXT DEFAULT '',
  receipt_footer TEXT DEFAULT 'Terima kasih telah berbelanja!',
  paper_size INTEGER NOT NULL DEFAULT 58 CHECK (paper_size IN (58, 80)),
  min_stock_default INTEGER NOT NULL DEFAULT 5,
  device_code TEXT NOT NULL DEFAULT 'D1',
  updated_at TEXT NOT NULL
);

-- 2. Users (Master & Kasir, PIN 4 Digit)
CREATE TABLE users (
  user_id TEXT PRIMARY KEY,
  store_id TEXT NOT NULL REFERENCES stores(store_id),
  full_name TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('MASTER', 'KASIR')),
  pin_hash TEXT NOT NULL,
  pin_salt TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 1,
  failed_attempts INTEGER NOT NULL DEFAULT 0,
  locked_until TEXT,
  device_id TEXT,
  last_login_at TEXT,
  updated_at TEXT NOT NULL
);
CREATE INDEX idx_users_store_role ON users(store_id, role, is_active);

-- 3. Products (Soft-Delete via is_archived)
CREATE TABLE products (
  product_id TEXT PRIMARY KEY,
  store_id TEXT NOT NULL REFERENCES stores(store_id),
  barcode TEXT,
  name TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'Umum',
  base_unit TEXT NOT NULL DEFAULT 'Pcs',
  cost_price INTEGER NOT NULL CHECK (cost_price >= 0),
  sell_price INTEGER NOT NULL CHECK (sell_price >= 0),
  stock_qty INTEGER NOT NULL DEFAULT 0,
  min_stock INTEGER NOT NULL DEFAULT 5,
  expired_date TEXT,
  is_archived INTEGER NOT NULL DEFAULT 0,
  archived_at TEXT,
  sync_status TEXT NOT NULL DEFAULT 'SYNCED',
  updated_at TEXT NOT NULL
);
CREATE UNIQUE INDEX idx_products_barcode_active
  ON products(store_id, barcode)
  WHERE barcode IS NOT NULL AND is_archived = 0;

-- Virtual Table FTS5 untuk Autocomplete < 100ms
CREATE VIRTUAL TABLE products_fts USING fts5(
  product_id UNINDEXED,
  name,
  barcode,
  category,
  tokenize = 'unicode61'
);

-- 4. Product Units (Multi-Satuan)
CREATE TABLE product_units (
  unit_id TEXT PRIMARY KEY,
  product_id TEXT NOT NULL REFERENCES products(product_id),
  unit_name TEXT NOT NULL,
  conversion_qty INTEGER NOT NULL CHECK (conversion_qty >= 1),
  unit_price INTEGER NOT NULL CHECK (unit_price >= 0),
  is_base INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL
);
CREATE INDEX idx_product_units_product ON product_units(product_id);

-- 5. Transactions (No Hard-Delete)
CREATE TABLE transactions (
  trx_id TEXT PRIMARY KEY,
  store_id TEXT NOT NULL REFERENCES stores(store_id),
  invoice_no TEXT NOT NULL,
  cashier_id TEXT NOT NULL REFERENCES users(user_id),
  trx_date TEXT NOT NULL,
  subtotal INTEGER NOT NULL CHECK (subtotal >= 0),
  discount_amount INTEGER NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  total_amount INTEGER NOT NULL CHECK (total_amount >= 0),
  paid_amount INTEGER NOT NULL CHECK (paid_amount >= 0),
  change_amount INTEGER NOT NULL DEFAULT 0 CHECK (change_amount >= 0),
  payment_method TEXT NOT NULL CHECK (payment_method IN ('TUNAI', 'TRANSFER', 'QRIS', 'KASBON')),
  status TEXT NOT NULL DEFAULT 'COMPLETED' CHECK (status IN ('COMPLETED', 'VOID')),
  void_reason TEXT,
  void_by_user_id TEXT REFERENCES users(user_id),
  void_at TEXT,
  sync_status TEXT NOT NULL DEFAULT 'SYNCED',
  updated_at TEXT NOT NULL,
  UNIQUE(store_id, invoice_no)
);
CREATE INDEX idx_trx_store_date ON transactions(store_id, trx_date, status);

-- 6. Transaction Items (HPP & Price Snapshot)
CREATE TABLE transaction_items (
  item_id TEXT PRIMARY KEY,
  trx_id TEXT NOT NULL REFERENCES transactions(trx_id),
  product_id TEXT NOT NULL REFERENCES products(product_id),
  product_name_snapshot TEXT NOT NULL,
  unit_name_snapshot TEXT NOT NULL,
  conversion_qty_snapshot INTEGER NOT NULL CHECK (conversion_qty_snapshot >= 1),
  qty INTEGER NOT NULL CHECK (qty >= 1),
  sell_price_snapshot INTEGER NOT NULL CHECK (sell_price_snapshot >= 0),
  cost_price_snapshot INTEGER NOT NULL CHECK (cost_price_snapshot >= 0),
  item_discount INTEGER NOT NULL DEFAULT 0 CHECK (item_discount >= 0),
  line_subtotal INTEGER NOT NULL CHECK (line_subtotal >= 0)
);
CREATE INDEX idx_trx_items_trx ON transaction_items(trx_id);

-- 7. Kasbon Records
CREATE TABLE kasbon_records (
  kasbon_id TEXT PRIMARY KEY,
  store_id TEXT NOT NULL REFERENCES stores(store_id),
  trx_id TEXT NOT NULL UNIQUE REFERENCES transactions(trx_id),
  customer_name TEXT NOT NULL,
  customer_phone TEXT,
  total_debt INTEGER NOT NULL CHECK (total_debt >= 0),
  paid_debt INTEGER NOT NULL DEFAULT 0 CHECK (paid_debt >= 0),
  status TEXT NOT NULL DEFAULT 'BELUM_LUNAS' CHECK (status IN ('BELUM_LUNAS', 'LUNAS', 'VOID')),
  sync_status TEXT NOT NULL DEFAULT 'SYNCED',
  updated_at TEXT NOT NULL
);

-- 8. Kasbon Payments (Riwayat Cicilan)
CREATE TABLE kasbon_payments (
  payment_id TEXT PRIMARY KEY,
  kasbon_id TEXT NOT NULL REFERENCES kasbon_records(kasbon_id),
  store_id TEXT NOT NULL REFERENCES stores(store_id),
  amount INTEGER NOT NULL CHECK (amount > 0),
  payment_method TEXT NOT NULL CHECK (payment_method IN ('TUNAI', 'TRANSFER', 'QRIS')),
  received_by_user_id TEXT NOT NULL REFERENCES users(user_id),
  paid_at TEXT NOT NULL,
  note TEXT,
  sync_status TEXT NOT NULL DEFAULT 'SYNCED'
);

-- 9. Stock & Price Audit Logs (Master & Kasir + Stock Delta)
CREATE TABLE stock_price_logs (
  log_id TEXT PRIMARY KEY,
  store_id TEXT NOT NULL REFERENCES stores(store_id),
  product_id TEXT NOT NULL REFERENCES products(product_id),
  actor_user_id TEXT NOT NULL REFERENCES users(user_id),
  actor_role TEXT NOT NULL CHECK (actor_role IN ('MASTER', 'KASIR')),
  action_type TEXT NOT NULL CHECK (action_type IN ('RESTOCK', 'PRICE_UPDATE', 'RETUR', 'SALE', 'VOID_RESTORE')),
  stock_delta INTEGER NOT NULL DEFAULT 0,
  old_value INTEGER NOT NULL DEFAULT 0,
  new_value INTEGER NOT NULL DEFAULT 0,
  note TEXT DEFAULT '',
  created_at TEXT NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'SYNCED'
);

-- 10. Local Outbox Sync Queue (Khusus Plan Pro)
CREATE TABLE sync_queue (
  queue_id TEXT PRIMARY KEY,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  operation TEXT NOT NULL CHECK (operation IN ('UPSERT', 'DELTA')),
  payload_json TEXT NOT NULL,
  retry_count INTEGER NOT NULL DEFAULT 0,
  last_error TEXT,
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'SYNCING', 'FAILED')),
  created_at TEXT NOT NULL
);
```

## 3. Fungsi Atomik Stock Delta & Kebijakan RLS (Supabase PostgreSQL — Plan Pro)

```sql
-- Idempotent stock delta RPC agar 2 kasir offline tidak saling menimpa stok
CREATE OR REPLACE FUNCTION apply_stock_delta(
  p_log_id UUID,
  p_store_id UUID,
  p_product_id UUID,
  p_actor_user_id UUID,
  p_actor_role TEXT,
  p_action_type TEXT,
  p_stock_delta INT,
  p_old_value INT,
  p_new_value INT,
  p_note TEXT,
  p_created_at TIMESTAMPTZ
) RETURNS VOID LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
  INSERT INTO stock_price_logs (
    log_id, store_id, product_id, actor_user_id, actor_role,
    action_type, stock_delta, old_value, new_value, note, created_at
  ) VALUES (
    p_log_id, p_store_id, p_product_id, p_actor_user_id, p_actor_role,
    p_action_type, p_stock_delta, p_old_value, p_new_value, p_note, p_created_at
  ) ON CONFLICT (log_id) DO NOTHING;

  IF FOUND AND p_stock_delta <> 0 THEN
    UPDATE products
    SET stock_qty = stock_qty + p_stock_delta,
        updated_at = NOW()
    WHERE product_id = p_product_id AND store_id = p_store_id;
  END IF;
END;
$$;
```

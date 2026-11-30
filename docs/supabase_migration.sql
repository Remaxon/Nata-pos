-- =============================================================================
-- NATA POS — Migrasi Supabase PostgreSQL (Plan Pro Cloud & Multi-Device)
-- =============================================================================
-- Cara memasang:
-- 1. Buka Dashboard Supabase Free -> SQL Editor -> New Query.
-- 2. Tempel seluruh isi file ini lalu klik RUN.
-- 3. Aktifkan Email/Password & (opsional) Google OAuth pada Authentication -> Providers.
--
-- Skema ini 100% selaras dengan Drift SQLite lokal v3 (UUID v4 PK, INTEGER
-- untuk seluruh nominal Rupiah & stok dasar, soft-delete is_archived,
-- customer_address pada kasbon_records, RLS ketat per store_id, dan RPC
-- idempoten apply_stock_delta agar stok 2+ perangkat offline bebas konflik).
-- =============================================================================

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- =============================================================================
-- 1. TABEL UTAMA (9 Tabel Cloud — sync_queue & local_settings khusus lokal HP)
-- =============================================================================

-- 1.1 Stores
CREATE TABLE IF NOT EXISTS public.stores (
  store_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_auth_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  store_name TEXT NOT NULL,
  address TEXT NOT NULL DEFAULT '',
  phone TEXT NOT NULL DEFAULT '',
  logo_path TEXT,
  qris_image_path TEXT,
  plan_type TEXT NOT NULL DEFAULT 'PRO' CHECK (plan_type IN ('FREE', 'PRO')),
  cloud_account_email TEXT,
  receipt_header TEXT NOT NULL DEFAULT '',
  receipt_footer TEXT NOT NULL DEFAULT 'Terima kasih telah berbelanja!',
  paper_size INTEGER NOT NULL DEFAULT 58 CHECK (paper_size IN (58, 80)),
  min_stock_default INTEGER NOT NULL DEFAULT 5,
  device_code TEXT NOT NULL DEFAULT 'D1',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 1.2 Store Members (Pemetaan akun Supabase Auth -> store_id untuk isolasi RLS)
CREATE TABLE IF NOT EXISTS public.store_members (
  member_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL REFERENCES public.stores(store_id) ON DELETE CASCADE,
  auth_user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role TEXT NOT NULL DEFAULT 'MASTER' CHECK (role IN ('MASTER', 'KASIR')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (store_id, auth_user_id)
);
CREATE INDEX IF NOT EXISTS idx_store_members_auth
  ON public.store_members(auth_user_id, store_id);

-- Trigger otomatis mendaftarkan owner_auth_id ke store_members saat toko dibuat
CREATE OR REPLACE FUNCTION public.handle_new_store_owner()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.owner_auth_id IS NOT NULL THEN
    INSERT INTO public.store_members (store_id, auth_user_id, role)
    VALUES (NEW.store_id, NEW.owner_auth_id, 'MASTER')
    ON CONFLICT (store_id, auth_user_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_stores_add_owner_member ON public.stores;
CREATE TRIGGER trg_stores_add_owner_member
AFTER INSERT OR UPDATE OF owner_auth_id ON public.stores
FOR EACH ROW
EXECUTE FUNCTION public.handle_new_store_owner();

-- 1.3 Users (Master & Kasir dengan PIN 4 digit salted SHA-256)
CREATE TABLE IF NOT EXISTS public.users (
  user_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL REFERENCES public.stores(store_id) ON DELETE CASCADE,
  full_name TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('MASTER', 'KASIR')),
  pin_hash TEXT NOT NULL,
  pin_salt TEXT NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  failed_attempts INTEGER NOT NULL DEFAULT 0,
  locked_until TIMESTAMPTZ,
  device_id TEXT,
  last_login_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_users_store_role
  ON public.users(store_id, role, is_active);

-- 1.4 Products (INTEGER Rupiah & stok dasar, soft-delete is_archived)
CREATE TABLE IF NOT EXISTS public.products (
  product_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL REFERENCES public.stores(store_id) ON DELETE CASCADE,
  barcode TEXT,
  name TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'Umum',
  base_unit TEXT NOT NULL DEFAULT 'Pcs',
  cost_price INTEGER NOT NULL CHECK (cost_price >= 0),
  sell_price INTEGER NOT NULL CHECK (sell_price >= 0),
  stock_qty INTEGER NOT NULL DEFAULT 0,
  min_stock INTEGER NOT NULL DEFAULT 5,
  expired_date DATE,
  is_archived BOOLEAN NOT NULL DEFAULT FALSE,
  archived_at TIMESTAMPTZ,
  sync_status TEXT NOT NULL DEFAULT 'SYNCED',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_products_barcode_active
  ON public.products(store_id, barcode)
  WHERE barcode IS NOT NULL AND is_archived = FALSE;
CREATE INDEX IF NOT EXISTS idx_products_store_active
  ON public.products(store_id, is_archived, name);

-- 1.5 Product Units (Konversi multi-satuan)
CREATE TABLE IF NOT EXISTS public.product_units (
  unit_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id UUID NOT NULL REFERENCES public.products(product_id) ON DELETE CASCADE,
  unit_name TEXT NOT NULL,
  conversion_qty INTEGER NOT NULL CHECK (conversion_qty >= 1),
  unit_price INTEGER NOT NULL CHECK (unit_price >= 0),
  is_base BOOLEAN NOT NULL DEFAULT FALSE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_product_units_product
  ON public.product_units(product_id);

-- 1.6 Transactions (Larangan Hard-Delete, Void via Master)
CREATE TABLE IF NOT EXISTS public.transactions (
  trx_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL REFERENCES public.stores(store_id) ON DELETE CASCADE,
  invoice_no TEXT NOT NULL,
  cashier_id UUID NOT NULL REFERENCES public.users(user_id),
  trx_date TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  subtotal INTEGER NOT NULL CHECK (subtotal >= 0),
  discount_amount INTEGER NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  total_amount INTEGER NOT NULL CHECK (total_amount >= 0),
  paid_amount INTEGER NOT NULL CHECK (paid_amount >= 0),
  change_amount INTEGER NOT NULL DEFAULT 0 CHECK (change_amount >= 0),
  payment_method TEXT NOT NULL CHECK (payment_method IN ('TUNAI', 'TRANSFER', 'QRIS', 'KASBON')),
  status TEXT NOT NULL DEFAULT 'COMPLETED' CHECK (status IN ('COMPLETED', 'VOID')),
  void_reason TEXT,
  void_by_user_id UUID REFERENCES public.users(user_id),
  void_at TIMESTAMPTZ,
  sync_status TEXT NOT NULL DEFAULT 'SYNCED',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (store_id, invoice_no)
);
CREATE INDEX IF NOT EXISTS idx_trx_store_date
  ON public.transactions(store_id, trx_date DESC, status);

-- 1.7 Transaction Items (HPP & Price Snapshot historis)
CREATE TABLE IF NOT EXISTS public.transaction_items (
  item_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  trx_id UUID NOT NULL REFERENCES public.transactions(trx_id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(product_id),
  product_name_snapshot TEXT NOT NULL,
  unit_name_snapshot TEXT NOT NULL,
  conversion_qty_snapshot INTEGER NOT NULL CHECK (conversion_qty_snapshot >= 1),
  qty INTEGER NOT NULL CHECK (qty >= 1),
  sell_price_snapshot INTEGER NOT NULL CHECK (sell_price_snapshot >= 0),
  cost_price_snapshot INTEGER NOT NULL CHECK (cost_price_snapshot >= 0),
  item_discount INTEGER NOT NULL DEFAULT 0 CHECK (item_discount >= 0),
  line_subtotal INTEGER NOT NULL CHECK (line_subtotal >= 0)
);
CREATE INDEX IF NOT EXISTS idx_trx_items_trx
  ON public.transaction_items(trx_id);

-- 1.8 Kasbon Records (termasuk customer_address opsional v3)
CREATE TABLE IF NOT EXISTS public.kasbon_records (
  kasbon_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL REFERENCES public.stores(store_id) ON DELETE CASCADE,
  trx_id UUID NOT NULL UNIQUE REFERENCES public.transactions(trx_id) ON DELETE CASCADE,
  customer_name TEXT NOT NULL,
  customer_phone TEXT,
  customer_address TEXT,
  total_debt INTEGER NOT NULL CHECK (total_debt >= 0),
  paid_debt INTEGER NOT NULL DEFAULT 0 CHECK (paid_debt >= 0),
  status TEXT NOT NULL DEFAULT 'BELUM_LUNAS' CHECK (status IN ('BELUM_LUNAS', 'LUNAS', 'VOID')),
  sync_status TEXT NOT NULL DEFAULT 'SYNCED',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_kasbon_store_status
  ON public.kasbon_records(store_id, status);

-- 1.9 Kasbon Payments (Riwayat cicilan kasbon)
CREATE TABLE IF NOT EXISTS public.kasbon_payments (
  payment_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  kasbon_id UUID NOT NULL REFERENCES public.kasbon_records(kasbon_id) ON DELETE CASCADE,
  store_id UUID NOT NULL REFERENCES public.stores(store_id) ON DELETE CASCADE,
  amount INTEGER NOT NULL CHECK (amount > 0),
  payment_method TEXT NOT NULL CHECK (payment_method IN ('TUNAI', 'TRANSFER', 'QRIS')),
  received_by_user_id UUID NOT NULL REFERENCES public.users(user_id),
  paid_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  note TEXT,
  sync_status TEXT NOT NULL DEFAULT 'SYNCED'
);
CREATE INDEX IF NOT EXISTS idx_kasbon_payments_kasbon
  ON public.kasbon_payments(kasbon_id, paid_at DESC);

-- 1.10 Stock & Price Audit Logs (Audit penuh Master + Kasir & sumber Stock Delta)
CREATE TABLE IF NOT EXISTS public.stock_price_logs (
  log_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL REFERENCES public.stores(store_id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(product_id),
  actor_user_id UUID NOT NULL REFERENCES public.users(user_id),
  actor_role TEXT NOT NULL CHECK (actor_role IN ('MASTER', 'KASIR')),
  action_type TEXT NOT NULL CHECK (action_type IN ('RESTOCK', 'PRICE_UPDATE', 'RETUR', 'SALE', 'VOID_RESTORE')),
  stock_delta INTEGER NOT NULL DEFAULT 0,
  old_value INTEGER NOT NULL DEFAULT 0,
  new_value INTEGER NOT NULL DEFAULT 0,
  note TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  sync_status TEXT NOT NULL DEFAULT 'SYNCED'
);
CREATE INDEX IF NOT EXISTS idx_stock_logs_store_date
  ON public.stock_price_logs(store_id, created_at DESC);

-- =============================================================================
-- 2. HELPER OTORISASI & ROW LEVEL SECURITY (RLS PER STORE_ID)
-- =============================================================================

CREATE OR REPLACE FUNCTION public.is_store_member(p_store_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.store_members sm
    WHERE sm.store_id = p_store_id
      AND sm.auth_user_id = auth.uid()
  ) OR EXISTS (
    SELECT 1
    FROM public.stores s
    WHERE s.store_id = p_store_id
      AND s.owner_auth_id = auth.uid()
  );
$$;

ALTER TABLE public.stores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.store_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_units ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transaction_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kasbon_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kasbon_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_price_logs ENABLE ROW LEVEL SECURITY;

-- Policy: stores
DROP POLICY IF EXISTS "stores_member_access" ON public.stores;
CREATE POLICY "stores_member_access" ON public.stores
  FOR ALL
  TO authenticated
  USING (public.is_store_member(store_id))
  WITH CHECK (owner_auth_id = auth.uid() OR public.is_store_member(store_id));

-- Policy: store_members
DROP POLICY IF EXISTS "store_members_self_access" ON public.store_members;
CREATE POLICY "store_members_self_access" ON public.store_members
  FOR ALL
  TO authenticated
  USING (auth_user_id = auth.uid() OR public.is_store_member(store_id))
  WITH CHECK (public.is_store_member(store_id));

-- Policy: users
DROP POLICY IF EXISTS "users_store_isolation" ON public.users;
CREATE POLICY "users_store_isolation" ON public.users
  FOR ALL
  TO authenticated
  USING (public.is_store_member(store_id))
  WITH CHECK (public.is_store_member(store_id));

-- Policy: products
DROP POLICY IF EXISTS "products_store_isolation" ON public.products;
CREATE POLICY "products_store_isolation" ON public.products
  FOR ALL
  TO authenticated
  USING (public.is_store_member(store_id))
  WITH CHECK (public.is_store_member(store_id));

-- Policy: product_units (berdasarkan store_id produk induk)
DROP POLICY IF EXISTS "product_units_store_isolation" ON public.product_units;
CREATE POLICY "product_units_store_isolation" ON public.product_units
  FOR ALL
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.product_id = product_units.product_id
        AND public.is_store_member(p.store_id)
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.product_id = product_units.product_id
        AND public.is_store_member(p.store_id)
    )
  );

-- Policy: transactions (tidak menyediakan DELETE permanen bagi pengguna aplikasi)
DROP POLICY IF EXISTS "transactions_store_select" ON public.transactions;
CREATE POLICY "transactions_store_select" ON public.transactions
  FOR SELECT
  TO authenticated
  USING (public.is_store_member(store_id));

DROP POLICY IF EXISTS "transactions_store_insert" ON public.transactions;
CREATE POLICY "transactions_store_insert" ON public.transactions
  FOR INSERT
  TO authenticated
  WITH CHECK (public.is_store_member(store_id));

DROP POLICY IF EXISTS "transactions_store_update" ON public.transactions;
CREATE POLICY "transactions_store_update" ON public.transactions
  FOR UPDATE
  TO authenticated
  USING (public.is_store_member(store_id))
  WITH CHECK (public.is_store_member(store_id));

-- Policy: transaction_items
DROP POLICY IF EXISTS "transaction_items_store_isolation" ON public.transaction_items;
CREATE POLICY "transaction_items_store_isolation" ON public.transaction_items
  FOR ALL
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.transactions t
      WHERE t.trx_id = transaction_items.trx_id
        AND public.is_store_member(t.store_id)
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.transactions t
      WHERE t.trx_id = transaction_items.trx_id
        AND public.is_store_member(t.store_id)
    )
  );

-- Policy: kasbon_records
DROP POLICY IF EXISTS "kasbon_records_store_isolation" ON public.kasbon_records;
CREATE POLICY "kasbon_records_store_isolation" ON public.kasbon_records
  FOR ALL
  TO authenticated
  USING (public.is_store_member(store_id))
  WITH CHECK (public.is_store_member(store_id));

-- Policy: kasbon_payments
DROP POLICY IF EXISTS "kasbon_payments_store_isolation" ON public.kasbon_payments;
CREATE POLICY "kasbon_payments_store_isolation" ON public.kasbon_payments
  FOR ALL
  TO authenticated
  USING (public.is_store_member(store_id))
  WITH CHECK (public.is_store_member(store_id));

-- Policy: stock_price_logs
DROP POLICY IF EXISTS "stock_price_logs_store_isolation" ON public.stock_price_logs;
CREATE POLICY "stock_price_logs_store_isolation" ON public.stock_price_logs
  FOR ALL
  TO authenticated
  USING (public.is_store_member(store_id))
  WITH CHECK (public.is_store_member(store_id));

-- =============================================================================
-- 3. FUNGSI RPC ATOMIK & IDEMPOTEN: apply_stock_delta (ANTI-KONFLIK MULTI-DEVICE)
-- =============================================================================
-- Mencegah "lost update" ketika 2+ kasir bertransaksi offline secara bersamaan
-- lalu melakukan sinkronisasi ke Cloud. Pengiriman ulang dengan p_log_id yang
-- sama akan diabaikan secara idempoten (ON CONFLICT DO NOTHING).

CREATE OR REPLACE FUNCTION public.apply_stock_delta(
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
)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_updated_stock INT;
BEGIN
  -- Pastikan pemanggil memiliki akses ke store_id terkait
  IF auth.uid() IS NOT NULL AND NOT public.is_store_member(p_store_id) THEN
    RAISE EXCEPTION 'Akses ditolak: akun ini bukan anggota toko %', p_store_id;
  END IF;

  INSERT INTO public.stock_price_logs (
    log_id, store_id, product_id, actor_user_id, actor_role,
    action_type, stock_delta, old_value, new_value, note, created_at, sync_status
  ) VALUES (
    p_log_id, p_store_id, p_product_id, p_actor_user_id, p_actor_role,
    p_action_type, p_stock_delta, p_old_value, p_new_value,
    COALESCE(p_note, ''), p_created_at, 'SYNCED'
  )
  ON CONFLICT (log_id) DO NOTHING;

  IF FOUND AND p_stock_delta <> 0 THEN
    UPDATE public.products
    SET stock_qty = stock_qty + p_stock_delta,
        updated_at = NOW()
    WHERE product_id = p_product_id
      AND store_id = p_store_id
    RETURNING stock_qty INTO v_updated_stock;
  ELSE
    SELECT stock_qty
    INTO v_updated_stock
    FROM public.products
    WHERE product_id = p_product_id
      AND store_id = p_store_id;
  END IF;

  RETURN v_updated_stock;
END;
$$;

GRANT EXECUTE ON FUNCTION public.apply_stock_delta(
  UUID, UUID, UUID, UUID, TEXT, TEXT, INT, INT, INT, TEXT, TIMESTAMPTZ
) TO authenticated;

-- =============================================================================
-- Migrasi 001: Extensions dan Custom ENUM Types
-- Proyek: LaporWarga (Supabase PostgreSQL)
-- Selaras dengan lib/data/models/enums.dart
-- =============================================================================

-- Extension untuk pencarian trigram (judul/kode laporan) dan enkripsi (seed auth)
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Peran pengguna (UserRole: resident, admin)
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'user_role') THEN
    CREATE TYPE public.user_role AS ENUM (
      'resident',
      'admin'
    );
  END IF;
END
$$;

-- Kategori laporan (ReportCategory.code)
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'report_category') THEN
    CREATE TYPE public.report_category AS ENUM (
      'drainage',        -- Drainase / Saluran air
      'waste',           -- Sampah
      'road',            -- Jalan / Akses
      'street_lighting', -- Penerangan jalan
      'public_facility', -- Fasilitas umum
      'other'            -- Lainnya
    );
  END IF;
END
$$;

-- Status siklus hidup laporan (ReportStatus.code)
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'report_status') THEN
    CREATE TYPE public.report_status AS ENUM (
      'draft',       -- Draft (hanya terlihat oleh pelapor)
      'submitted',   -- Baru
      'reviewing',   -- Ditinjau
      'in_progress', -- Diproses
      'resolved',    -- Selesai
      'rejected'     -- Ditolak / Duplikat
    );
  END IF;
END
$$;

-- Prioritas laporan (ReportPriority.code)
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'report_priority') THEN
    CREATE TYPE public.report_priority AS ENUM (
      'low',    -- Rendah
      'normal', -- Normal
      'urgent'  -- Mendesak
    );
  END IF;
END
$$;

-- Jenis lampiran foto (foto laporan warga vs foto bukti selesai oleh pengurus)
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'attachment_kind') THEN
    CREATE TYPE public.attachment_kind AS ENUM (
      'report',           -- Lampiran foto saat warga membuat laporan (maks. 3)
      'resolution_proof'  -- Foto bukti selesai saat pengurus menandai resolved
    );
  END IF;
END
$$;

-- =============================================================================
-- Migrasi 006: Indeks Performa, Pencarian, dan Views Pendukung Frontend
-- Proyek: LaporWarga (Supabase PostgreSQL)
--
-- Mengoptimalkan seluruh pola query di:
-- - ResidentHomePage (4 laporan terbaru, filter status & kategori)
-- - ReportListPage (pagination 10, cari judul/kode, filter status & kategori, termasuk draft sendiri)
-- - AdminDashboardPage (antrean submitted, statistik per status)
-- - AdminQueuePage (pagination 10, filter status/kategori/prioritas, sort terbaru/terlama)
-- - AdminHistoryPage (pagination 20, timeline lintas laporan berdasarkan rentang tanggal)
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Indeks Komposit untuk Filter & Pagination Server-Side
-- -----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_profiles_community_role
  ON public.profiles (community_id, role);

-- Feed utama per komunitas diurutkan terbaru dulu
CREATE INDEX IF NOT EXISTS idx_reports_community_created_desc
  ON public.reports (community_id, created_at DESC);

-- Filter status + urutan waktu (AdminQueuePage, ResidentHomePage, statistik)
CREATE INDEX IF NOT EXISTS idx_reports_community_status_created
  ON public.reports (community_id, status, created_at DESC);

-- Filter kategori & prioritas (AdminQueuePage, ReportListPage)
CREATE INDEX IF NOT EXISTS idx_reports_community_category_priority
  ON public.reports (community_id, category, priority, created_at DESC);

-- Daftar draft milik pelapor
CREATE INDEX IF NOT EXISTS idx_reports_own_drafts
  ON public.reports (created_by, updated_at DESC)
  WHERE status = 'draft';

-- Pencarian parsial judul, deskripsi, dan kode laporan (ILIKE '%query%')
-- Pastikan operator class pg_trgm ditemukan baik di schema public maupun extensions (Supabase Cloud)
SET search_path = public, extensions;

CREATE INDEX IF NOT EXISTS idx_reports_title_trgm
  ON public.reports USING gin (title gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_reports_code_trgm
  ON public.reports USING gin (code gin_trgm_ops);

-- Lampiran per laporan
CREATE INDEX IF NOT EXISTS idx_report_attachments_report_order
  ON public.report_attachments (report_id, attachment_kind, sort_order, created_at);

-- Timeline per laporan (urutan kronologis di ReportDetailPage)
CREATE INDEX IF NOT EXISTS idx_report_updates_report_created_asc
  ON public.report_updates (report_id, created_at ASC);

-- Riwayat pengurus per komunitas berdasarkan rentang tanggal (AdminHistoryPage)
CREATE INDEX IF NOT EXISTS idx_report_updates_community_created_desc
  ON public.report_updates (community_id, created_at DESC);

-- Dukungan warga terdampak per user (cek isSupported saat load)
CREATE INDEX IF NOT EXISTS idx_report_affected_users_user_report
  ON public.report_affected_users (user_id, report_id);

-- Rate limit AI per user per jendela waktu
CREATE INDEX IF NOT EXISTS idx_ai_usage_logs_user_created_desc
  ON public.ai_usage_logs (user_id, created_at DESC);

-- -----------------------------------------------------------------------------
-- 2. Views Pendukung Frontend (security_invoker = true agar RLS tetap berlaku!)
-- -----------------------------------------------------------------------------

-- 2a. Profil lengkap beserta nama komunitas (memetakan langsung ke model Profile)
CREATE OR REPLACE VIEW public.v_my_profile
WITH (security_invoker = true)
AS
SELECT
  p.id,
  p.display_name,
  p.role,
  p.community_id,
  c.name AS community_name,
  c.code AS community_code,
  p.notify_status,
  p.motion_enabled,
  p.created_at,
  p.updated_at
FROM public.profiles p
JOIN public.communities c ON c.id = p.community_id
WHERE p.id = auth.uid();

-- 2b. Riwayat aktivitas pengurus (memudahkan pagination server-side AdminHistoryPage)
CREATE OR REPLACE VIEW public.v_admin_history
WITH (security_invoker = true)
AS
SELECT
  u.id,
  u.report_id,
  u.community_id,
  r.code AS report_code,
  CASE
    WHEN btrim(r.title) <> '' THEN r.title
    ELSE r.description
  END AS report_display_title,
  r.category AS report_category,
  u.previous_status,
  u.status,
  u.priority,
  u.note,
  u.changed_by_label AS changed_by,
  u.proof_attachment_id,
  u.created_at AS at
FROM public.report_updates u
JOIN public.reports r ON r.id = u.report_id
WHERE r.status <> 'draft';

-- 2c. Hak baca view untuk pengguna terautentikasi
GRANT SELECT ON public.v_my_profile TO authenticated;
GRANT SELECT ON public.v_admin_history TO authenticated;

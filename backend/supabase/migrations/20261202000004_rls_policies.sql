-- =============================================================================
-- Migrasi 004: Row Level Security (RLS) Lintas Komunitas dan Peran
-- Proyek: LaporWarga (Supabase PostgreSQL)
--
-- Prinsip keamanan & privasi:
-- 1. Isolasi ketat per community_id (tidak ada kebocoran lintas RT/RW).
-- 2. Draft hanya boleh dilihat, diubah, dan dihapus oleh pemiliknya (bahkan admin
--    tidak dapat melihat draft milik warga lain).
-- 3. Identitas warga dilindungi: warga hanya dapat melihat baris profil miliknya
--    sendiri dan baris report_affected_users miliknya sendiri.
-- 4. Timeline (report_updates) bersifat append-only (tanpa UPDATE/DELETE).
-- =============================================================================

ALTER TABLE public.communities           ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles              ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reports               ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.report_attachments    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.report_ai_analyses    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.report_updates        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.report_affected_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_usage_logs         ENABLE ROW LEVEL SECURITY;

-- -----------------------------------------------------------------------------
-- 1. communities
-- -----------------------------------------------------------------------------
CREATE POLICY communities_select_own
  ON public.communities
  FOR SELECT
  TO authenticated
  USING (id = public.current_community_id());

-- -----------------------------------------------------------------------------
-- 2. profiles
--    Warga hanya melihat profil sendiri (menjaga anonimitas pelapor di feed).
--    Pengurus dapat melihat profil di komunitasnya jika diperlukan untuk administrasi.
-- -----------------------------------------------------------------------------
CREATE POLICY profiles_select_self
  ON public.profiles
  FOR SELECT
  TO authenticated
  USING (id = auth.uid());

CREATE POLICY profiles_select_admin_same_community
  ON public.profiles
  FOR SELECT
  TO authenticated
  USING (
    public.is_community_admin()
    AND community_id = public.current_community_id()
  );

CREATE POLICY profiles_update_self
  ON public.profiles
  FOR UPDATE
  TO authenticated
  USING (id = auth.uid())
  WITH CHECK (
    id = auth.uid()
    AND community_id = public.current_community_id()
    AND role = public.current_user_role()
  );

-- -----------------------------------------------------------------------------
-- 3. reports
-- -----------------------------------------------------------------------------
-- Visibilitas: laporan di komunitas sendiri yang sudah dikirim, ATAU draft milik sendiri
CREATE POLICY reports_select_visible
  ON public.reports
  FOR SELECT
  TO authenticated
  USING (
    community_id = public.current_community_id()
    AND (status <> 'draft' OR created_by = auth.uid())
  );

-- Pembuatan laporan: hanya sebagai draft di komunitas sendiri
CREATE POLICY reports_insert_draft_own
  ON public.reports
  FOR INSERT
  TO authenticated
  WITH CHECK (
    created_by = auth.uid()
    AND community_id = public.current_community_id()
    AND status = 'draft'
  );

-- Update oleh pelapor: hanya saat status masih draft (edit draft atau kirim -> submitted)
CREATE POLICY reports_update_draft_own
  ON public.reports
  FOR UPDATE
  TO authenticated
  USING (
    created_by = auth.uid()
    AND community_id = public.current_community_id()
    AND status = 'draft'
  )
  WITH CHECK (
    created_by = auth.uid()
    AND community_id = public.current_community_id()
    AND status IN ('draft', 'submitted')
  );

-- Update oleh pengurus: hanya laporan non-draft di komunitasnya sendiri
CREATE POLICY reports_update_admin_community
  ON public.reports
  FOR UPDATE
  TO authenticated
  USING (
    public.is_community_admin()
    AND community_id = public.current_community_id()
    AND status <> 'draft'
  )
  WITH CHECK (
    public.is_community_admin()
    AND community_id = public.current_community_id()
    AND status <> 'draft'
  );

-- Hapus laporan: hanya pemilik dan hanya selama masih draft
CREATE POLICY reports_delete_draft_own
  ON public.reports
  FOR DELETE
  TO authenticated
  USING (
    created_by = auth.uid()
    AND community_id = public.current_community_id()
    AND status = 'draft'
  );

-- -----------------------------------------------------------------------------
-- 4. report_attachments
-- -----------------------------------------------------------------------------
CREATE POLICY attachments_select_visible
  ON public.report_attachments
  FOR SELECT
  TO authenticated
  USING (
    community_id = public.current_community_id()
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = report_attachments.report_id
        AND r.community_id = public.current_community_id()
        AND (r.status <> 'draft' OR r.created_by = auth.uid())
    )
  );

-- Pelapor menambahkan foto ke draft miliknya
CREATE POLICY attachments_insert_draft_own
  ON public.report_attachments
  FOR INSERT
  TO authenticated
  WITH CHECK (
    uploaded_by = auth.uid()
    AND community_id = public.current_community_id()
    AND attachment_kind = 'report'
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = report_attachments.report_id
        AND r.community_id = public.current_community_id()
        AND r.created_by = auth.uid()
        AND r.status = 'draft'
    )
  );

-- Pengurus menambahkan foto bukti selesai pada laporan non-draft di komunitasnya
CREATE POLICY attachments_insert_admin_proof
  ON public.report_attachments
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_community_admin()
    AND uploaded_by = auth.uid()
    AND community_id = public.current_community_id()
    AND attachment_kind = 'resolution_proof'
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = report_attachments.report_id
        AND r.community_id = public.current_community_id()
        AND r.status <> 'draft'
    )
  );

-- Pelapor menghapus foto dari draft miliknya
CREATE POLICY attachments_delete_draft_own
  ON public.report_attachments
  FOR DELETE
  TO authenticated
  USING (
    uploaded_by = auth.uid()
    AND community_id = public.current_community_id()
    AND attachment_kind = 'report'
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = report_attachments.report_id
        AND r.created_by = auth.uid()
        AND r.status = 'draft'
    )
  );

-- -----------------------------------------------------------------------------
-- 5. report_ai_analyses
-- -----------------------------------------------------------------------------
CREATE POLICY ai_analyses_select_visible
  ON public.report_ai_analyses
  FOR SELECT
  TO authenticated
  USING (
    community_id = public.current_community_id()
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = report_ai_analyses.report_id
        AND r.community_id = public.current_community_id()
        AND (r.status <> 'draft' OR r.created_by = auth.uid())
    )
  );

CREATE POLICY ai_analyses_insert_draft_own
  ON public.report_ai_analyses
  FOR INSERT
  TO authenticated
  WITH CHECK (
    community_id = public.current_community_id()
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = report_ai_analyses.report_id
        AND r.community_id = public.current_community_id()
        AND r.created_by = auth.uid()
        AND r.status = 'draft'
    )
  );

CREATE POLICY ai_analyses_update_draft_own
  ON public.report_ai_analyses
  FOR UPDATE
  TO authenticated
  USING (
    community_id = public.current_community_id()
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = report_ai_analyses.report_id
        AND r.created_by = auth.uid()
        AND r.status = 'draft'
    )
  )
  WITH CHECK (
    community_id = public.current_community_id()
  );

-- Warga dapat membuang saran AI ("Hasil AI kurang tepat") selama masih draft
CREATE POLICY ai_analyses_delete_draft_own
  ON public.report_ai_analyses
  FOR DELETE
  TO authenticated
  USING (
    community_id = public.current_community_id()
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = report_ai_analyses.report_id
        AND r.created_by = auth.uid()
        AND r.status = 'draft'
    )
  );

-- -----------------------------------------------------------------------------
-- 6. report_updates (Timeline append-only)
-- -----------------------------------------------------------------------------
CREATE POLICY report_updates_select_community
  ON public.report_updates
  FOR SELECT
  TO authenticated
  USING (
    community_id = public.current_community_id()
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = report_updates.report_id
        AND r.community_id = public.current_community_id()
        AND r.status <> 'draft'
    )
  );

-- Insert timeline oleh pengurus (entri awal 'submitted' dibuat oleh trigger SECURITY DEFINER)
CREATE POLICY report_updates_insert_admin
  ON public.report_updates
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_community_admin()
    AND changed_by_id = auth.uid()
    AND community_id = public.current_community_id()
    AND status <> 'draft'
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = report_updates.report_id
        AND r.community_id = public.current_community_id()
        AND r.status <> 'draft'
    )
  );

-- Tidak ada policy UPDATE/DELETE pada report_updates agar riwayat tidak bisa dimodifikasi

-- -----------------------------------------------------------------------------
-- 7. report_affected_users ("Saya juga terdampak")
-- -----------------------------------------------------------------------------
-- Privasi: user hanya melihat baris miliknya sendiri; total agregat ada di reports.affected_count
CREATE POLICY affected_select_self
  ON public.report_affected_users
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY affected_insert_resident
  ON public.report_affected_users
  FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND public.current_user_role() = 'resident'
    AND community_id = public.current_community_id()
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = report_affected_users.report_id
        AND r.community_id = public.current_community_id()
        AND r.status <> 'draft'
    )
  );

CREATE POLICY affected_delete_self
  ON public.report_affected_users
  FOR DELETE
  TO authenticated
  USING (user_id = auth.uid());

-- -----------------------------------------------------------------------------
-- 8. ai_usage_logs (Insert oleh Edge Function menggunakan service_role)
-- -----------------------------------------------------------------------------
CREATE POLICY ai_usage_logs_select_self
  ON public.ai_usage_logs
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

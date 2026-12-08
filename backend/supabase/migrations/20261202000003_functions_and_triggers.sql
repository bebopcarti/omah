-- =============================================================================
-- Migrasi 003: Helper Auth, Trigger Siklus Hidup, dan RPC Transaksional
-- Proyek: LaporWarga (Supabase PostgreSQL)
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Helper Keamanan Anti-Rekursi (dipakai oleh Trigger dan RLS)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.current_community_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT p.community_id
  FROM public.profiles p
  WHERE p.id = auth.uid()
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.current_user_role()
RETURNS public.user_role
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT p.role
  FROM public.profiles p
  WHERE p.id = auth.uid()
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.is_community_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    (SELECT p.role = 'admin' FROM public.profiles p WHERE p.id = auth.uid() LIMIT 1),
    false
  );
$$;

-- -----------------------------------------------------------------------------
-- 2. Trigger Generik updated_at
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_communities_updated_at
  BEFORE UPDATE ON public.communities
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_profiles_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_report_ai_analyses_updated_at
  BEFORE UPDATE ON public.report_ai_analyses
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

-- -----------------------------------------------------------------------------
-- 3. Pembuatan Profil Otomatis saat Registrasi Supabase Auth
--    Selaras dengan AuthRepository.register(name, email, password):
--    - Role SELALU 'resident' (admin tidak pernah dibuat lewat pendaftaran publik).
--    - Komunitas diambil dari metadata community_id atau fallback ke komunitas default.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_display_name text;
  v_community_id uuid;
  v_meta_comm    text;
BEGIN
  v_display_name := NULLIF(btrim(COALESCE(NEW.raw_user_meta_data ->> 'display_name', '')), '');
  IF v_display_name IS NULL OR char_length(v_display_name) < 2 THEN
    v_display_name := COALESCE(NULLIF(split_part(COALESCE(NEW.email, ''), '@', 1), ''), 'Warga');
    IF char_length(v_display_name) < 2 THEN
      v_display_name := 'Warga';
    END IF;
  END IF;
  v_display_name := left(v_display_name, 80);

  v_meta_comm := NULLIF(btrim(COALESCE(NEW.raw_user_meta_data ->> 'community_id', '')), '');
  IF v_meta_comm IS NOT NULL AND v_meta_comm ~* '^[0-9a-f-]{36}$' THEN
    SELECT c.id INTO v_community_id
    FROM public.communities c
    WHERE c.id = v_meta_comm::uuid
    LIMIT 1;
  END IF;

  IF v_community_id IS NULL THEN
    SELECT c.id INTO v_community_id
    FROM public.communities c
    WHERE c.is_default = true
    LIMIT 1;
  END IF;

  IF v_community_id IS NULL THEN
    SELECT c.id INTO v_community_id
    FROM public.communities c
    ORDER BY c.created_at ASC
    LIMIT 1;
  END IF;

  IF v_community_id IS NULL THEN
    RAISE EXCEPTION 'Belum ada data komunitas (communities) yang dikonfigurasi di server.';
  END IF;

  INSERT INTO public.profiles (id, community_id, display_name, role)
  VALUES (NEW.id, v_community_id, v_display_name, 'resident')
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user();

-- -----------------------------------------------------------------------------
-- 4. Cegah Eskalasi Hak Akses pada Tabel profiles
--    User hanya boleh mengubah display_name, notify_status, motion_enabled.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.prevent_profile_privilege_escalation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND COALESCE(auth.role(), '') <> 'service_role' THEN
    IF NEW.id <> OLD.id
       OR NEW.role <> OLD.role
       OR NEW.community_id <> OLD.community_id
       OR NEW.created_at <> OLD.created_at THEN
      RAISE EXCEPTION 'Tidak diizinkan mengubah role atau komunitas secara langsung.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_profiles_prevent_escalation
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.prevent_profile_privilege_escalation();

-- -----------------------------------------------------------------------------
-- 5. Generator Kode Laporan Server-Side (Format: LW-XXXXXXXX, 8 hex uppercase)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.generate_report_code()
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_code     text;
  v_attempts integer := 0;
BEGIN
  LOOP
    v_attempts := v_attempts + 1;
    v_code := 'LW-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.reports r WHERE r.code = v_code);
    IF v_attempts >= 20 THEN
      RAISE EXCEPTION 'Gagal menghasilkan kode laporan unik.';
    END IF;
  END LOOP;
  RETURN v_code;
END;
$$;

-- -----------------------------------------------------------------------------
-- 6. Validasi State Machine Transisi Status (ReportStatus.nextAllowed)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.is_valid_status_transition(
  p_from public.report_status,
  p_to   public.report_status
)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_from = 'draft'       AND p_to = 'submitted'                   THEN true
    WHEN p_from = 'submitted'   AND p_to IN ('reviewing', 'rejected')    THEN true
    WHEN p_from = 'reviewing'   AND p_to IN ('in_progress', 'rejected')  THEN true
    WHEN p_from = 'in_progress' AND p_to = 'resolved'                    THEN true
    ELSE false
  END;
$$;

-- -----------------------------------------------------------------------------
-- 7. Trigger Penjaga Siklus Hidup Laporan (reports)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_reports_lifecycle()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_is_client boolean;
  v_trimmed   text;
BEGIN
  v_is_client := auth.uid() IS NOT NULL AND COALESCE(auth.role(), '') <> 'service_role';

  IF TG_OP = 'INSERT' THEN
    IF v_is_client THEN
      IF NEW.status <> 'draft' THEN
        RAISE EXCEPTION 'Laporan baru harus dibuat sebagai draft terlebih dahulu.';
      END IF;
      NEW.code := NULL;
      NEW.submitted_at := NULL;
      NEW.affected_count := 0;
    END IF;
    RETURN NEW;
  END IF;

  -- TG_OP = 'UPDATE'
  -- Izinkan pembaruan internal affected_count dari trigger sync_report_affected_count
  -- tanpa mengubah updated_at atau melanggar aturan edit laporan warga.
  IF pg_trigger_depth() > 1
     AND current_setting('laporwarga.affected_sync', true) = '1'
     AND NEW.id = OLD.id
     AND NEW.community_id = OLD.community_id
     AND NEW.created_by = OLD.created_by
     AND NEW.code IS NOT DISTINCT FROM OLD.code
     AND NEW.title IS NOT DISTINCT FROM OLD.title
     AND NEW.description IS NOT DISTINCT FROM OLD.description
     AND NEW.category IS NOT DISTINCT FROM OLD.category
     AND NEW.priority IS NOT DISTINCT FROM OLD.priority
     AND NEW.status IS NOT DISTINCT FROM OLD.status
     AND NEW.location IS NOT DISTINCT FROM OLD.location
     AND NEW.human_confirmed_ai IS NOT DISTINCT FROM OLD.human_confirmed_ai
     AND NEW.submitted_at IS NOT DISTINCT FROM OLD.submitted_at
     AND NEW.created_at = OLD.created_at THEN
    RETURN NEW;
  END IF;

  NEW.updated_at := now();

  -- Kolom affected_count tidak boleh dimanipulasi langsung oleh client
  IF v_is_client AND NEW.affected_count <> OLD.affected_count THEN
    RAISE EXCEPTION 'affected_count dikelola otomatis oleh sistem.';
  END IF;

  IF NOT v_is_client THEN
    -- Jalur internal/service_role: tetap generate kode otomatis saat transisi ke submitted
    IF OLD.status = 'draft' AND NEW.status = 'submitted' THEN
      IF NEW.code IS NULL THEN
        NEW.code := public.generate_report_code();
      END IF;
      NEW.submitted_at := COALESCE(NEW.submitted_at, now());
    END IF;
    RETURN NEW;
  END IF;

  -- Penguncian kolom identitas permanen
  IF NEW.id <> OLD.id
     OR NEW.community_id <> OLD.community_id
     OR NEW.created_by <> OLD.created_by
     OR NEW.created_at <> OLD.created_at THEN
    RAISE EXCEPTION 'Kolom identitas laporan tidak dapat diubah.';
  END IF;

  -- Kasus A: Laporan masih DRAFT -> hanya pemilik yang boleh ubah atau kirim
  IF OLD.status = 'draft' THEN
    IF OLD.created_by <> auth.uid() THEN
      RAISE EXCEPTION 'Kamu tidak memiliki akses ke draft ini.';
    END IF;

    IF NEW.status = 'draft' THEN
      NEW.code := NULL;
      NEW.submitted_at := NULL;
      RETURN NEW;
    ELSIF NEW.status = 'submitted' THEN
      v_trimmed := btrim(NEW.description);
      IF char_length(v_trimmed) < 10 OR NEW.category IS NULL THEN
        RAISE EXCEPTION 'Deskripsi (minimal 10 karakter) dan kategori wajib diisi sebelum mengirim.';
      END IF;

      IF btrim(NEW.title) = '' THEN
        NEW.title := CASE
          WHEN char_length(v_trimmed) > 48 THEN left(v_trimmed, 45) || '...'
          ELSE v_trimmed
        END;
      END IF;

      NEW.code := COALESCE(OLD.code, public.generate_report_code());
      NEW.submitted_at := now();
      RETURN NEW;
    ELSE
      RAISE EXCEPTION 'Draft hanya dapat dikirim menjadi status submitted.';
    END IF;
  END IF;

  -- Kasus B: Laporan sudah terkirim -> hanya admin komunitas yang boleh menindaklanjuti
  IF NOT public.is_community_admin() OR OLD.community_id <> public.current_community_id() THEN
    RAISE EXCEPTION 'Laporan yang sudah dikirim tidak bisa diubah oleh warga.';
  END IF;

  -- Pengurus tidak boleh mengubah konten asli laporan warga
  IF NEW.title IS DISTINCT FROM OLD.title
     OR NEW.description IS DISTINCT FROM OLD.description
     OR NEW.category IS DISTINCT FROM OLD.category
     OR NEW.location IS DISTINCT FROM OLD.location
     OR NEW.code IS DISTINCT FROM OLD.code
     OR NEW.human_confirmed_ai IS DISTINCT FROM OLD.human_confirmed_ai
     OR NEW.submitted_at IS DISTINCT FROM OLD.submitted_at THEN
    RAISE EXCEPTION 'Pengurus hanya dapat memperbarui status dan prioritas laporan.';
  END IF;

  IF NEW.status <> OLD.status AND NOT public.is_valid_status_transition(OLD.status, NEW.status) THEN
    RAISE EXCEPTION 'Transisi status dari "%" ke "%" tidak diizinkan.', OLD.status, NEW.status;
  END IF;

  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_reports_lifecycle
  BEFORE INSERT OR UPDATE ON public.reports
  FOR EACH ROW
  EXECUTE FUNCTION public.guard_reports_lifecycle();

-- -----------------------------------------------------------------------------
-- 8. Trigger Timeline Otomatis saat Laporan Dikirim (draft -> submitted)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_initial_report_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF OLD.status = 'draft' AND NEW.status = 'submitted' THEN
    INSERT INTO public.report_updates (
      report_id,
      community_id,
      previous_status,
      status,
      priority,
      note,
      changed_by_id,
      changed_by_label,
      created_at
    ) VALUES (
      NEW.id,
      NEW.community_id,
      'draft',
      'submitted',
      NEW.priority,
      'Laporan dikirim.',
      NEW.created_by,
      'Warga',
      COALESCE(NEW.submitted_at, now())
    );
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_reports_on_submitted
  AFTER UPDATE OF status ON public.reports
  FOR EACH ROW
  WHEN (OLD.status = 'draft' AND NEW.status = 'submitted')
  EXECUTE FUNCTION public.create_initial_report_update();

-- -----------------------------------------------------------------------------
-- 9. Trigger Batas Maksimal 3 Foto Laporan (ReportFormController.maxPhotos = 3)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.enforce_report_attachment_limit()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  v_count integer;
BEGIN
  IF NEW.attachment_kind = 'report' THEN
    SELECT count(*) INTO v_count
    FROM public.report_attachments a
    WHERE a.report_id = NEW.report_id
      AND a.attachment_kind = 'report';

    IF v_count >= 3 THEN
      RAISE EXCEPTION 'Maksimal 3 foto per laporan.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_report_attachments_limit
  BEFORE INSERT ON public.report_attachments
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_report_attachment_limit();

-- -----------------------------------------------------------------------------
-- 10. Trigger Sinkronisasi affected_count (Fitur "Saya juga terdampak")
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.sync_report_affected_count()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  PERFORM set_config('laporwarga.affected_sync', '1', true);

  IF TG_OP = 'INSERT' THEN
    UPDATE public.reports
    SET affected_count = affected_count + 1
    WHERE id = NEW.report_id;
    PERFORM set_config('laporwarga.affected_sync', '0', true);
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    UPDATE public.reports
    SET affected_count = GREATEST(affected_count - 1, 0)
    WHERE id = OLD.report_id;
    PERFORM set_config('laporwarga.affected_sync', '0', true);
    RETURN OLD;
  END IF;

  PERFORM set_config('laporwarga.affected_sync', '0', true);
  RETURN NULL;
END;
$$;

CREATE TRIGGER trg_report_affected_sync
  AFTER INSERT OR DELETE ON public.report_affected_users
  FOR EACH ROW
  EXECUTE FUNCTION public.sync_report_affected_count();

-- =============================================================================
-- 11. RPC Transaksional untuk Frontend (ReportRepository & AffectedReports)
-- =============================================================================

-- 11a. submit_report(report_id)
--      Idempotent seperti MockReportRepository.submit():
--      kirim ulang pada laporan yang sudah terkirim tidak membuat duplikat.
CREATE OR REPLACE FUNCTION public.submit_report(p_report_id uuid)
RETURNS public.reports
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
  v_report public.reports;
  v_has_ai boolean;
BEGIN
  SELECT * INTO v_report
  FROM public.reports
  WHERE id = p_report_id
  FOR UPDATE;

  IF NOT FOUND OR v_report.created_by <> auth.uid() THEN
    RAISE EXCEPTION 'Laporan tidak ditemukan atau bukan milikmu.';
  END IF;

  -- Idempotent: jika sudah dikirim, kembalikan langsung
  IF v_report.status <> 'draft' THEN
    RETURN v_report;
  END IF;

  IF char_length(btrim(v_report.description)) < 10 OR v_report.category IS NULL THEN
    RAISE EXCEPTION 'Deskripsi dan kategori wajib diisi sebelum mengirim.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.report_ai_analyses a WHERE a.report_id = p_report_id
  ) INTO v_has_ai;

  IF v_has_ai AND NOT v_report.human_confirmed_ai THEN
    RAISE EXCEPTION 'Centang konfirmasi bahwa isi laporan sudah benar.';
  END IF;

  UPDATE public.reports
  SET status = 'submitted'
  WHERE id = p_report_id
  RETURNING * INTO v_report;

  RETURN v_report;
END;
$$;

-- 11b. update_report_status(...)
--      Khusus pengurus: mengubah status (sesuai nextAllowed), opsional prioritas & foto bukti,
--      dan wajib menambahkan catatan timeline secara atomik.
CREATE OR REPLACE FUNCTION public.update_report_status(
  p_report_id           uuid,
  p_status              public.report_status,
  p_note                text,
  p_priority            public.report_priority DEFAULT NULL,
  p_proof_attachment_id uuid                   DEFAULT NULL
)
RETURNS public.reports
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
  v_actor      public.profiles;
  v_report     public.reports;
  v_prev       public.report_status;
  v_clean_note text;
BEGIN
  v_clean_note := btrim(COALESCE(p_note, ''));
  IF v_clean_note = '' THEN
    RAISE EXCEPTION 'Catatan tindak lanjut wajib diisi.';
  END IF;

  SELECT * INTO v_actor
  FROM public.profiles
  WHERE id = auth.uid();

  IF NOT FOUND OR v_actor.role <> 'admin' THEN
    RAISE EXCEPTION 'Hanya pengurus lingkungan ini yang bisa mengubah laporan.';
  END IF;

  SELECT * INTO v_report
  FROM public.reports
  WHERE id = p_report_id
    AND community_id = v_actor.community_id
  FOR UPDATE;

  IF NOT FOUND OR v_report.status = 'draft' THEN
    RAISE EXCEPTION 'Hanya pengurus lingkungan ini yang bisa mengubah laporan.';
  END IF;

  v_prev := v_report.status;

  IF NOT public.is_valid_status_transition(v_prev, p_status) THEN
    RAISE EXCEPTION 'Status "%" tidak bisa diubah ke "%".', v_prev, p_status;
  END IF;

  IF p_proof_attachment_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.report_attachments a
      WHERE a.id = p_proof_attachment_id
        AND a.report_id = p_report_id
        AND a.community_id = v_actor.community_id
    ) THEN
      RAISE EXCEPTION 'Lampiran bukti tidak valid untuk laporan ini.';
    END IF;
  END IF;

  UPDATE public.reports
  SET status   = p_status,
      priority = COALESCE(p_priority, priority)
  WHERE id = p_report_id
  RETURNING * INTO v_report;

  INSERT INTO public.report_updates (
    report_id,
    community_id,
    previous_status,
    status,
    priority,
    note,
    changed_by_id,
    changed_by_label,
    proof_attachment_id
  ) VALUES (
    v_report.id,
    v_report.community_id,
    v_prev,
    v_report.status,
    v_report.priority,
    v_clean_note,
    v_actor.id,
    v_actor.display_name,
    p_proof_attachment_id
  );

  RETURN v_report;
END;
$$;

-- 11c. add_report_note(...)
--      Khusus pengurus: menambah catatan tindak lanjut tanpa mengubah status.
CREATE OR REPLACE FUNCTION public.add_report_note(
  p_report_id uuid,
  p_note      text,
  p_priority  public.report_priority DEFAULT NULL
)
RETURNS public.reports
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
  v_actor      public.profiles;
  v_report     public.reports;
  v_clean_note text;
BEGIN
  v_clean_note := btrim(COALESCE(p_note, ''));
  IF v_clean_note = '' THEN
    RAISE EXCEPTION 'Catatan tindak lanjut wajib diisi.';
  END IF;

  SELECT * INTO v_actor
  FROM public.profiles
  WHERE id = auth.uid();

  IF NOT FOUND OR v_actor.role <> 'admin' THEN
    RAISE EXCEPTION 'Hanya pengurus lingkungan ini yang bisa mengubah laporan.';
  END IF;

  SELECT * INTO v_report
  FROM public.reports
  WHERE id = p_report_id
    AND community_id = v_actor.community_id
  FOR UPDATE;

  IF NOT FOUND OR v_report.status = 'draft' THEN
    RAISE EXCEPTION 'Hanya pengurus lingkungan ini yang bisa mengubah laporan.';
  END IF;

  UPDATE public.reports
  SET priority   = COALESCE(p_priority, priority),
      updated_at = now()
  WHERE id = p_report_id
  RETURNING * INTO v_report;

  INSERT INTO public.report_updates (
    report_id,
    community_id,
    previous_status,
    status,
    priority,
    note,
    changed_by_id,
    changed_by_label
  ) VALUES (
    v_report.id,
    v_report.community_id,
    v_report.status,
    v_report.status,
    v_report.priority,
    v_clean_note,
    v_actor.id,
    v_actor.display_name
  );

  RETURN v_report;
END;
$$;

-- 11d. toggle_report_affected(report_id)
--      Warga menandai / membatalkan "Saya juga terdampak" pada laporan non-draft.
CREATE OR REPLACE FUNCTION public.toggle_report_affected(p_report_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
  v_community_id uuid;
  v_role         public.user_role;
  v_report_comm  uuid;
  v_status       public.report_status;
  v_supported    boolean;
  v_count        integer;
BEGIN
  SELECT p.community_id, p.role
  INTO v_community_id, v_role
  FROM public.profiles p
  WHERE p.id = auth.uid();

  IF v_community_id IS NULL THEN
    RAISE EXCEPTION 'Pengguna belum terautentikasi.';
  END IF;

  IF v_role <> 'resident' THEN
    RAISE EXCEPTION 'Fitur terdampak hanya untuk warga.';
  END IF;

  SELECT r.community_id, r.status
  INTO v_report_comm, v_status
  FROM public.reports r
  WHERE r.id = p_report_id;

  IF NOT FOUND OR v_report_comm <> v_community_id OR v_status = 'draft' THEN
    RAISE EXCEPTION 'Laporan tidak ditemukan atau belum dikirim.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.report_affected_users u
    WHERE u.report_id = p_report_id
      AND u.user_id = auth.uid()
  ) THEN
    DELETE FROM public.report_affected_users
    WHERE report_id = p_report_id
      AND user_id = auth.uid();
    v_supported := false;
  ELSE
    INSERT INTO public.report_affected_users (report_id, community_id, user_id)
    VALUES (p_report_id, v_community_id, auth.uid());
    v_supported := true;
  END IF;

  SELECT r.affected_count INTO v_count
  FROM public.reports r
  WHERE r.id = p_report_id;

  RETURN jsonb_build_object(
    'report_id', p_report_id,
    'supported', v_supported,
    'affected_count', v_count
  );
END;
$$;

-- 11e. get_community_report_stats()
--      Statistik ringkas untuk ResidentHomePage & AdminDashboardPage tanpa memuat semua baris.
CREATE OR REPLACE FUNCTION public.get_community_report_stats()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  SELECT jsonb_build_object(
    'published_total', count(*) FILTER (WHERE status <> 'draft'),
    'draft_own',       count(*) FILTER (WHERE status = 'draft' AND created_by = auth.uid()),
    'submitted',       count(*) FILTER (WHERE status = 'submitted'),
    'reviewing',       count(*) FILTER (WHERE status = 'reviewing'),
    'in_progress',     count(*) FILTER (WHERE status = 'in_progress'),
    'resolved',        count(*) FILTER (WHERE status = 'resolved'),
    'rejected',        count(*) FILTER (WHERE status = 'rejected')
  )
  FROM public.reports
  WHERE community_id = public.current_community_id()
    AND (status <> 'draft' OR created_by = auth.uid());
$$;

-- 11f. Hak eksekusi RPC untuk pengguna terautentikasi
REVOKE ALL ON FUNCTION public.submit_report(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_report(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.update_report_status(uuid, public.report_status, text, public.report_priority, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_report_status(uuid, public.report_status, text, public.report_priority, uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.add_report_note(uuid, text, public.report_priority) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_report_note(uuid, text, public.report_priority) TO authenticated;

REVOKE ALL ON FUNCTION public.toggle_report_affected(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.toggle_report_affected(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.get_community_report_stats() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_community_report_stats() TO authenticated;

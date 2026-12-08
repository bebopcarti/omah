-- =============================================================================
-- Migrasi 002: Tabel Inti (Core Tables)
-- Proyek: LaporWarga (Supabase PostgreSQL)
-- Selaras dengan lib/data/models/*.dart, lib/state/affected_reports.dart,
-- lib/features/profile/profile_page.dart, dan lib/features/admin/status_update_panel.dart
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. communities (Lingkungan RT/RW / Komplek - batas multi-tenant)
-- -----------------------------------------------------------------------------
CREATE TABLE public.communities (
  id         uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  code       text        NOT NULL UNIQUE,
  name       text        NOT NULL,
  is_default boolean     NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),

  CONSTRAINT communities_code_format CHECK (code ~ '^[a-z0-9][a-z0-9_-]{1,48}$'),
  CONSTRAINT communities_name_length CHECK (char_length(btrim(name)) BETWEEN 2 AND 100)
);

-- Pastikan hanya ada paling banyak satu komunitas default untuk pendaftaran warga baru
CREATE UNIQUE INDEX communities_single_default_idx
  ON public.communities (is_default)
  WHERE is_default = true;

COMMENT ON TABLE public.communities IS 'Lingkungan RT/RW atau komplek perumahan sebagai batas isolasi data (multi-tenant).';

-- -----------------------------------------------------------------------------
-- 2. profiles (Profil pengguna, 1-to-1 dengan auth.users)
--    Prinsip privasi: hanya nama panggilan, tanpa NIK / telepon / alamat rumah.
-- -----------------------------------------------------------------------------
CREATE TABLE public.profiles (
  id             uuid             PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  community_id   uuid             NOT NULL REFERENCES public.communities(id) ON DELETE RESTRICT,
  display_name   text             NOT NULL,
  role           public.user_role NOT NULL DEFAULT 'resident',
  -- Preferensi dari ProfilePage (lib/features/profile/profile_page.dart)
  notify_status  boolean          NOT NULL DEFAULT true,
  motion_enabled boolean          NOT NULL DEFAULT true,
  created_at     timestamptz      NOT NULL DEFAULT now(),
  updated_at     timestamptz      NOT NULL DEFAULT now(),

  CONSTRAINT profiles_display_name_length CHECK (char_length(btrim(display_name)) BETWEEN 2 AND 80)
);

COMMENT ON TABLE public.profiles IS 'Profil minimal pengguna. Role default selalu resident; admin hanya ditetapkan lewat proses tepercaya.';

-- -----------------------------------------------------------------------------
-- 3. reports (Laporan pengaduan warga)
-- -----------------------------------------------------------------------------
CREATE TABLE public.reports (
  id                 uuid                   PRIMARY KEY DEFAULT gen_random_uuid(),
  community_id       uuid                   NOT NULL REFERENCES public.communities(id) ON DELETE RESTRICT,
  created_by         uuid                   NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  -- Kode laporan dibuat otomatis oleh server saat status berubah ke submitted, mis. LW-7A31C4F2
  code               text                   UNIQUE,
  title              text                   NOT NULL DEFAULT '',
  description        text                   NOT NULL,
  -- Boleh NULL saat draft, wajib terisi saat dikirim (status <> draft)
  category           public.report_category,
  priority           public.report_priority NOT NULL DEFAULT 'normal',
  status             public.report_status   NOT NULL DEFAULT 'draft',
  -- Label lokasi umum singkat (mis. "Gang 3 dekat pos ronda"), tanpa GPS
  location           text,
  human_confirmed_ai boolean                NOT NULL DEFAULT false,
  -- Jumlah agregat warga yang menekan "Saya juga terdampak" (dijaga oleh trigger)
  affected_count     integer                NOT NULL DEFAULT 0,
  submitted_at       timestamptz,
  created_at         timestamptz            NOT NULL DEFAULT now(),
  updated_at         timestamptz            NOT NULL DEFAULT now(),

  -- Kunci unik komposit untuk menjamin integritas community_id pada tabel anak
  CONSTRAINT reports_id_community_unique UNIQUE (id, community_id),
  CONSTRAINT reports_code_format CHECK (code IS NULL OR code ~ '^LW-[0-9A-F]{8}$'),
  CONSTRAINT reports_title_length CHECK (char_length(title) <= 80),
  CONSTRAINT reports_description_length CHECK (
    char_length(btrim(description)) >= 1
    AND char_length(description) <= 1000
  ),
  CONSTRAINT reports_location_length CHECK (location IS NULL OR char_length(location) <= 120),
  CONSTRAINT reports_affected_count_non_negative CHECK (affected_count >= 0),
  CONSTRAINT reports_draft_vs_published_rules CHECK (
    (status = 'draft' AND code IS NULL)
    OR
    (
      status <> 'draft'
      AND code IS NOT NULL
      AND category IS NOT NULL
      AND char_length(btrim(description)) >= 10
    )
  )
);

COMMENT ON TABLE public.reports IS 'Data laporan warga (draft dan terkirim). Kode LW-XXXXXXXX digenerate server saat submit.';

-- -----------------------------------------------------------------------------
-- 4. report_attachments (Metadata foto di bucket privat Supabase Storage)
-- -----------------------------------------------------------------------------
CREATE TABLE public.report_attachments (
  id              uuid                   PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id       uuid                   NOT NULL,
  community_id    uuid                   NOT NULL,
  uploaded_by     uuid                   NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  attachment_kind public.attachment_kind NOT NULL DEFAULT 'report',
  file_name       text                   NOT NULL,
  storage_path    text                   NOT NULL UNIQUE,
  mime_type       text                   NOT NULL DEFAULT 'image/jpeg',
  size_bytes      integer,
  sort_order      smallint               NOT NULL DEFAULT 0,
  created_at      timestamptz            NOT NULL DEFAULT now(),

  CONSTRAINT report_attachments_report_fk
    FOREIGN KEY (report_id, community_id)
    REFERENCES public.reports(id, community_id)
    ON DELETE CASCADE,
  CONSTRAINT report_attachments_file_name_length CHECK (char_length(btrim(file_name)) BETWEEN 1 AND 180),
  CONSTRAINT report_attachments_size_valid CHECK (size_bytes IS NULL OR (size_bytes > 0 AND size_bytes <= 5242880)),
  CONSTRAINT report_attachments_mime_valid CHECK (mime_type IN ('image/jpeg', 'image/png', 'image/webp')),
  CONSTRAINT report_attachments_sort_order_valid CHECK (sort_order >= 0)
);

COMMENT ON TABLE public.report_attachments IS 'Metadata foto laporan warga (maks. 3) dan foto bukti selesai pengurus di bucket privat report-photos.';

-- -----------------------------------------------------------------------------
-- 5. report_ai_analyses (Hasil saran AI per laporan - kontrak AiAnalysis)
--    Selaras dengan lib/data/models/ai_analysis.dart (blueprint 8.5 & 8.6)
-- -----------------------------------------------------------------------------
CREATE TABLE public.report_ai_analyses (
  id                  uuid                   PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id           uuid                   NOT NULL UNIQUE,
  community_id        uuid                   NOT NULL,
  title               text                   NOT NULL,
  description         text                   NOT NULL,
  category            public.report_category NOT NULL,
  summary             text                   NOT NULL,
  priority            public.report_priority NOT NULL,
  observations        text[]                 NOT NULL DEFAULT '{}',
  possible_issue      text,
  limitations         text,
  next_step           text,
  missing_information text[]                 NOT NULL DEFAULT '{}',
  model_name          text,
  raw_response        jsonb,
  created_at          timestamptz            NOT NULL DEFAULT now(),
  updated_at          timestamptz            NOT NULL DEFAULT now(),

  CONSTRAINT report_ai_analyses_report_fk
    FOREIGN KEY (report_id, community_id)
    REFERENCES public.reports(id, community_id)
    ON DELETE CASCADE,
  CONSTRAINT report_ai_analyses_title_length CHECK (char_length(btrim(title)) BETWEEN 1 AND 120),
  CONSTRAINT report_ai_analyses_summary_length CHECK (char_length(btrim(summary)) >= 1)
);

COMMENT ON TABLE public.report_ai_analyses IS 'Saran terstruktur dari Edge Function analyze-report (Gemini). Dihapus jika warga memilih "Hasil AI kurang tepat".';

-- -----------------------------------------------------------------------------
-- 6. report_updates (Timeline / riwayat perubahan status dan catatan tindak lanjut)
--    Append-only (immutable). Selaras dengan ReportUpdate & AdminHistoryPage.
-- -----------------------------------------------------------------------------
CREATE TABLE public.report_updates (
  id                  uuid                   PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id           uuid                   NOT NULL,
  community_id        uuid                   NOT NULL,
  previous_status     public.report_status,
  status              public.report_status   NOT NULL,
  priority            public.report_priority,
  note                text                   NOT NULL,
  changed_by_id       uuid                   NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  -- Label aman privasi: 'Warga' untuk pelapor, display_name pengurus untuk admin
  changed_by_label    text                   NOT NULL,
  proof_attachment_id uuid                   REFERENCES public.report_attachments(id) ON DELETE SET NULL,
  created_at          timestamptz            NOT NULL DEFAULT now(),

  CONSTRAINT report_updates_report_fk
    FOREIGN KEY (report_id, community_id)
    REFERENCES public.reports(id, community_id)
    ON DELETE CASCADE,
  CONSTRAINT report_updates_no_draft_status CHECK (status <> 'draft'),
  CONSTRAINT report_updates_note_length CHECK (char_length(btrim(note)) BETWEEN 1 AND 300),
  CONSTRAINT report_updates_changed_by_label_non_empty CHECK (char_length(btrim(changed_by_label)) >= 1)
);

COMMENT ON TABLE public.report_updates IS 'Timeline perubahan status dan catatan tindak lanjut (append-only). Identitas pelapor disimpan sebagai label "Warga".';

-- -----------------------------------------------------------------------------
-- 7. report_affected_users (Fitur "Saya juga terdampak")
--    Selaras dengan lib/state/affected_reports.dart & ReportDetailPage
-- -----------------------------------------------------------------------------
CREATE TABLE public.report_affected_users (
  report_id    uuid        NOT NULL,
  community_id uuid        NOT NULL,
  user_id      uuid        NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at   timestamptz NOT NULL DEFAULT now(),

  PRIMARY KEY (report_id, user_id),
  CONSTRAINT report_affected_users_report_fk
    FOREIGN KEY (report_id, community_id)
    REFERENCES public.reports(id, community_id)
    ON DELETE CASCADE
);

COMMENT ON TABLE public.report_affected_users IS 'Mencatat warga yang menekan tombol "Saya juga terdampak". Baris hanya terlihat oleh pemiliknya; agregat ada di reports.affected_count.';

-- -----------------------------------------------------------------------------
-- 8. ai_usage_logs (Audit & rate limiting untuk Edge Function analyze-report)
-- -----------------------------------------------------------------------------
CREATE TABLE public.ai_usage_logs (
  id           uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      uuid        NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  community_id uuid        NOT NULL REFERENCES public.communities(id) ON DELETE CASCADE,
  report_id    uuid        REFERENCES public.reports(id) ON DELETE SET NULL,
  photo_count  smallint    NOT NULL DEFAULT 0,
  succeeded    boolean     NOT NULL DEFAULT true,
  latency_ms   integer,
  error_code   text,
  created_at   timestamptz NOT NULL DEFAULT now(),

  CONSTRAINT ai_usage_logs_photo_count_valid CHECK (photo_count BETWEEN 0 AND 3),
  CONSTRAINT ai_usage_logs_latency_valid CHECK (latency_ms IS NULL OR latency_ms >= 0)
);

COMMENT ON TABLE public.ai_usage_logs IS 'Log pemanggilan Edge Function analyze-report untuk rate limiting dan pemantauan keandalan AI.';

-- =============================================================================
-- Migrasi 005: Bucket Privat Supabase Storage & Publikasi Realtime
-- Proyek: LaporWarga (Supabase PostgreSQL)
--
-- Konvensi path objek di bucket privat `report-photos`:
--   {community_id}/{report_id}/{file_name}
-- Contoh:
--   11111111-1111-4111-8111-111111111111/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/photo-1.jpg
--
-- Akses baca di Flutter menggunakan createSignedUrl (bucket public = false).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Bucket Privat `report-photos`
-- -----------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'report-photos',
  'report-photos',
  false,
  5242880, -- 5 MiB (foto sudah dikompres sisi panjang 1280px JPEG 75-85 di client)
  ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO UPDATE
SET public             = EXCLUDED.public,
    file_size_limit    = EXCLUDED.file_size_limit,
    allowed_mime_types = EXCLUDED.allowed_mime_types;

-- -----------------------------------------------------------------------------
-- 2. Kebijakan RLS pada storage.objects untuk `report-photos`
--    storage.foldername(name) mengembalikan array segmen folder:
--      [1] = community_id, [2] = report_id
-- -----------------------------------------------------------------------------

-- READ / createSignedUrl: hanya jika user berada di komunitas yang sama
-- dan laporan tersebut boleh dilihat (bukan draft orang lain)
CREATE POLICY report_photos_select_visible
  ON storage.objects
  FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'report-photos'
    AND (storage.foldername(name))[1] = public.current_community_id()::text
    AND (storage.foldername(name))[2] ~* '^[0-9a-f-]{36}$'
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = ((storage.foldername(name))[2])::uuid
        AND r.community_id = public.current_community_id()
        AND (r.status <> 'draft' OR r.created_by = auth.uid())
    )
  );

-- UPLOAD:
-- - Pelapor boleh unggah foto ke folder draft miliknya.
-- - Pengurus boleh unggah foto bukti selesai ke folder laporan non-draft di komunitasnya.
CREATE POLICY report_photos_insert_authorized
  ON storage.objects
  FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'report-photos'
    AND (storage.foldername(name))[1] = public.current_community_id()::text
    AND (storage.foldername(name))[2] ~* '^[0-9a-f-]{36}$'
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = ((storage.foldername(name))[2])::uuid
        AND r.community_id = public.current_community_id()
        AND (
          (r.status = 'draft' AND r.created_by = auth.uid())
          OR
          (r.status <> 'draft' AND public.is_community_admin())
        )
    )
  );

-- DELETE: hanya pemilik draft selama status laporan masih draft
CREATE POLICY report_photos_delete_draft_own
  ON storage.objects
  FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'report-photos'
    AND (storage.foldername(name))[1] = public.current_community_id()::text
    AND (storage.foldername(name))[2] ~* '^[0-9a-f-]{36}$'
    AND EXISTS (
      SELECT 1
      FROM public.reports r
      WHERE r.id = ((storage.foldername(name))[2])::uuid
        AND r.community_id = public.current_community_id()
        AND r.created_by = auth.uid()
        AND r.status = 'draft'
    )
  );

-- -----------------------------------------------------------------------------
-- 3. Supabase Realtime (untuk ReportRepository.changes Stream<void>)
-- -----------------------------------------------------------------------------
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'reports'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.reports;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'report_updates'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.report_updates;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'report_attachments'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.report_attachments;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'report_ai_analyses'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.report_ai_analyses;
    END IF;
  END IF;
END
$$;

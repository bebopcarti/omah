-- =============================================================================
-- Seed Data Lokal untuk LaporWarga (Supabase)
-- Selaras dengan lib/data/repositories/mock_auth_repository.dart
-- dan lib/data/repositories/seed_reports.dart
--
-- Akun demo (kata sandi semua akun: demo123):
--   - warga@demo.id      (Warga 01, resident, RT 04 / RW 02)
--   - admin@demo.id      (Ketua RT, admin,    RT 04 / RW 02)
--   - warga2@demo.id     (Warga 02, resident, RT 04 / RW 02)
--   - warga.rt05@demo.id (Warga RT 05, resident, RT 05 / RW 02 — uji isolasi RLS)
-- =============================================================================

BEGIN;

-- Pastikan fungsi pgcrypto (crypt, gen_salt) ditemukan baik di Supabase Cloud (schema extensions) maupun lokal
SET LOCAL search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Komunitas (Multi-tenant RT/RW)
-- -----------------------------------------------------------------------------
INSERT INTO public.communities (id, code, name, is_default)
VALUES
  ('11111111-1111-4111-8111-111111111111', 'rt04-rw02', 'RT 04 / RW 02', true),
  ('22222222-2222-4222-8222-222222222222', 'rt05-rw02', 'RT 05 / RW 02', false)
ON CONFLICT (id) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 2. Akun Demo di auth.users & auth.identities (Trigger membuat profiles)
-- -----------------------------------------------------------------------------
DO $$
DECLARE
  v_pw_hash text := crypt('demo123', gen_salt('bf'));
  v_users   jsonb := jsonb_build_array(
    jsonb_build_object(
      'id', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000001',
      'email', 'warga@demo.id',
      'display_name', 'Warga 01',
      'role', 'resident',
      'community_id', '11111111-1111-4111-8111-111111111111'
    ),
    jsonb_build_object(
      'id', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000002',
      'email', 'admin@demo.id',
      'display_name', 'Ketua RT',
      'role', 'admin',
      'community_id', '11111111-1111-4111-8111-111111111111'
    ),
    jsonb_build_object(
      'id', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000003',
      'email', 'warga2@demo.id',
      'display_name', 'Warga 02',
      'role', 'resident',
      'community_id', '11111111-1111-4111-8111-111111111111'
    ),
    jsonb_build_object(
      'id', 'bbbbbbbb-bbbb-4bbb-8bbb-000000000001',
      'email', 'warga.rt05@demo.id',
      'display_name', 'Warga RT 05',
      'role', 'resident',
      'community_id', '22222222-2222-4222-8222-222222222222'
    )
  );
  v_u jsonb;
  v_uid uuid;
BEGIN
  FOR v_u IN SELECT * FROM jsonb_array_elements(v_users)
  LOOP
    v_uid := (v_u ->> 'id')::uuid;

    INSERT INTO auth.users (
      instance_id,
      id,
      aud,
      role,
      email,
      encrypted_password,
      email_confirmed_at,
      raw_app_meta_data,
      raw_user_meta_data,
      created_at,
      updated_at,
      confirmation_token,
      email_change,
      email_change_token_new,
      recovery_token
    )
    VALUES (
      '00000000-0000-0000-0000-000000000000',
      v_uid,
      'authenticated',
      'authenticated',
      v_u ->> 'email',
      v_pw_hash,
      now(),
      jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email')),
      jsonb_build_object(
        'display_name', v_u ->> 'display_name',
        'community_id', v_u ->> 'community_id'
      ),
      now(),
      now(),
      '',
      '',
      '',
      ''
    )
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO auth.identities (
      id,
      user_id,
      provider_id,
      identity_data,
      provider,
      last_sign_in_at,
      created_at,
      updated_at
    )
    VALUES (
      gen_random_uuid(),
      v_uid,
      v_u ->> 'email',
      jsonb_build_object(
        'sub', v_uid::text,
        'email', v_u ->> 'email',
        'email_verified', true,
        'phone_verified', false
      ),
      'email',
      now(),
      now(),
      now()
    )
    ON CONFLICT DO NOTHING;

    -- Pastikan role & community_id profil sesuai seed (karena trigger default = resident)
    UPDATE public.profiles
    SET role         = (v_u ->> 'role')::public.user_role,
        community_id = (v_u ->> 'community_id')::uuid,
        display_name = v_u ->> 'display_name'
    WHERE id = v_uid;
  END LOOP;
END
$$;

-- -----------------------------------------------------------------------------
-- 3. 6 Laporan Seed RT 04 / RW 02 (identik dengan seed_reports.dart)
--    + 1 Laporan di RT 05 / RW 02 untuk uji isolasi RLS lintas komunitas
-- -----------------------------------------------------------------------------
INSERT INTO public.reports (
  id, community_id, created_by, code, title, description, category,
  priority, status, location, submitted_at, created_at, updated_at
)
VALUES
  (
    '10000000-0000-4000-8000-000000000001',
    '11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-aaaa-4aaa-8aaa-000000000001',
    'LW-7A31E3E1',
    'Saluran air tersumbat',
    'Selokan depan gang penuh daun dan plastik.',
    'drainage',
    'urgent',
    'reviewing',
    'Gang 3 dekat pos ronda',
    now() - interval '1 minute',
    now() - interval '1 minute',
    now() - interval '1 minute'
  ),
  (
    '10000000-0000-4000-8000-000000000002',
    '11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-aaaa-4aaa-8aaa-000000000001',
    'LW-7A3202D0',
    'Lampu jalan mati',
    'Lampu di tikungan sudah tiga malam tidak menyala.',
    'street_lighting',
    'normal',
    'resolved',
    'Gang 2',
    now() - interval '1 day 2 minutes',
    now() - interval '1 day 2 minutes',
    now() - interval '1 day 2 minutes'
  ),
  (
    '10000000-0000-4000-8000-000000000003',
    '11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-aaaa-4aaa-8aaa-000000000003',
    'LW-7A3221BF',
    'Sampah menumpuk',
    'Tumpukan sampah di samping lapangan belum diangkut.',
    'waste',
    'normal',
    'submitted',
    'Samping lapangan',
    now() - interval '1 day 3 minutes',
    now() - interval '1 day 3 minutes',
    now() - interval '1 day 3 minutes'
  ),
  (
    '10000000-0000-4000-8000-000000000004',
    '11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-aaaa-4aaa-8aaa-000000000001',
    'LW-7A3240AE',
    'Paving rusak',
    'Beberapa paving lepas dan membuat anak tersandung.',
    'road',
    'normal',
    'in_progress',
    'Depan taman',
    now() - interval '3 days 4 minutes',
    now() - interval '3 days 4 minutes',
    now() - interval '3 days 4 minutes'
  ),
  (
    '10000000-0000-4000-8000-000000000005',
    '11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-aaaa-4aaa-8aaa-000000000003',
    'LW-7A325F9D',
    'Bangku taman patah',
    'Sandaran bangku taman patah.',
    'public_facility',
    'low',
    'resolved',
    'Taman warga',
    now() - interval '6 days 5 minutes',
    now() - interval '6 days 5 minutes',
    now() - interval '6 days 5 minutes'
  ),
  (
    '10000000-0000-4000-8000-000000000006',
    '11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-aaaa-4aaa-8aaa-000000000003',
    'LW-7A327E8C',
    'Genangan di jalan',
    'Air tergenang setelah hujan.',
    'drainage',
    'normal',
    'rejected',
    'Gang 3',
    now() - interval '8 days 6 minutes',
    now() - interval '8 days 6 minutes',
    now() - interval '8 days 6 minutes'
  ),
  -- Laporan milik RT 05 / RW 02 (TIDAK boleh muncul pada user RT 04 / RW 02)
  (
    '20000000-0000-4000-8000-000000000001',
    '22222222-2222-4222-8222-222222222222',
    'bbbbbbbb-bbbb-4bbb-8bbb-000000000001',
    'LW-9B050001',
    'Portal gerbang macet',
    'Engsel portal pintu masuk RT 05 berkarat dan sulit ditutup.',
    'public_facility',
    'normal',
    'submitted',
    'Gerbang utama RT 05',
    now() - interval '2 hours',
    now() - interval '2 hours',
    now() - interval '2 hours'
  )
ON CONFLICT (id) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 4. Timeline (report_updates) untuk seluruh laporan seed
-- -----------------------------------------------------------------------------
INSERT INTO public.report_updates (
  id, report_id, community_id, previous_status, status, priority,
  note, changed_by_id, changed_by_label, created_at
)
VALUES
  -- Seed 1 (reviewing)
  ('30000000-0000-4000-8000-000000000011', '10000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'draft', 'submitted', 'urgent', 'Laporan dikirim.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000001', 'Warga', now() - interval '1 minute'),
  ('30000000-0000-4000-8000-000000000012', '10000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'submitted', 'reviewing', 'urgent', 'Pengurus akan mengecek lokasi.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000002', 'Ketua RT', now()),

  -- Seed 2 (resolved)
  ('30000000-0000-4000-8000-000000000021', '10000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'draft', 'submitted', 'normal', 'Laporan dikirim.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000001', 'Warga', now() - interval '1 day 2 minutes'),
  ('30000000-0000-4000-8000-000000000022', '10000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'submitted', 'reviewing', 'normal', 'Pengurus akan mengecek lokasi.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000002', 'Ketua RT', now() - interval '23 hours 32 minutes'),
  ('30000000-0000-4000-8000-000000000023', '10000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'reviewing', 'in_progress', 'normal', 'Sudah diteruskan ke petugas lingkungan.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000002', 'Ketua RT', now() - interval '23 hours 2 minutes'),
  ('30000000-0000-4000-8000-000000000024', '10000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'in_progress', 'resolved', 'normal', 'Pengurus menandai masalah sudah ditangani.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000002', 'Ketua RT', now() - interval '22 hours 32 minutes'),

  -- Seed 3 (submitted)
  ('30000000-0000-4000-8000-000000000031', '10000000-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111', 'draft', 'submitted', 'normal', 'Laporan dikirim.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000003', 'Warga', now() - interval '1 day 3 minutes'),

  -- Seed 4 (in_progress)
  ('30000000-0000-4000-8000-000000000041', '10000000-0000-4000-8000-000000000004', '11111111-1111-4111-8111-111111111111', 'draft', 'submitted', 'normal', 'Laporan dikirim.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000001', 'Warga', now() - interval '3 days 4 minutes'),
  ('30000000-0000-4000-8000-000000000042', '10000000-0000-4000-8000-000000000004', '11111111-1111-4111-8111-111111111111', 'submitted', 'reviewing', 'normal', 'Pengurus akan mengecek lokasi.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000002', 'Ketua RT', now() - interval '2 days 23 hours 34 minutes'),
  ('30000000-0000-4000-8000-000000000043', '10000000-0000-4000-8000-000000000004', '11111111-1111-4111-8111-111111111111', 'reviewing', 'in_progress', 'normal', 'Sudah diteruskan ke petugas lingkungan.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000002', 'Ketua RT', now() - interval '2 days 23 hours 4 minutes'),

  -- Seed 5 (resolved)
  ('30000000-0000-4000-8000-000000000051', '10000000-0000-4000-8000-000000000005', '11111111-1111-4111-8111-111111111111', 'draft', 'submitted', 'low', 'Laporan dikirim.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000003', 'Warga', now() - interval '6 days 5 minutes'),
  ('30000000-0000-4000-8000-000000000052', '10000000-0000-4000-8000-000000000005', '11111111-1111-4111-8111-111111111111', 'submitted', 'reviewing', 'low', 'Pengurus akan mengecek lokasi.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000002', 'Ketua RT', now() - interval '5 days 23 hours 35 minutes'),
  ('30000000-0000-4000-8000-000000000053', '10000000-0000-4000-8000-000000000005', '11111111-1111-4111-8111-111111111111', 'reviewing', 'in_progress', 'low', 'Sudah diteruskan ke petugas lingkungan.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000002', 'Ketua RT', now() - interval '5 days 23 hours 5 minutes'),
  ('30000000-0000-4000-8000-000000000054', '10000000-0000-4000-8000-000000000005', '11111111-1111-4111-8111-111111111111', 'in_progress', 'resolved', 'low', 'Pengurus menandai masalah sudah ditangani.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000002', 'Ketua RT', now() - interval '5 days 22 hours 35 minutes'),

  -- Seed 6 (rejected)
  ('30000000-0000-4000-8000-000000000061', '10000000-0000-4000-8000-000000000006', '11111111-1111-4111-8111-111111111111', 'draft', 'submitted', 'normal', 'Laporan dikirim.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000003', 'Warga', now() - interval '8 days 6 minutes'),
  ('30000000-0000-4000-8000-000000000062', '10000000-0000-4000-8000-000000000006', '11111111-1111-4111-8111-111111111111', 'submitted', 'rejected', 'normal', 'Duplikat dengan laporan sebelumnya.', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000002', 'Ketua RT', now() - interval '7 days 23 hours 36 minutes'),

  -- Seed RT 05 (uji isolasi RLS)
  ('40000000-0000-4000-8000-000000000011', '20000000-0000-4000-8000-000000000001', '22222222-2222-4222-8222-222222222222', 'draft', 'submitted', 'normal', 'Laporan dikirim.', 'bbbbbbbb-bbbb-4bbb-8bbb-000000000001', 'Warga', now() - interval '2 hours')
ON CONFLICT (id) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 5. Contoh Dukungan Warga Terdampak (trigger otomatis menghitung affected_count)
-- -----------------------------------------------------------------------------
INSERT INTO public.report_affected_users (report_id, community_id, user_id)
VALUES
  ('10000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000001'),
  ('10000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000003'),
  ('10000000-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111', 'aaaaaaaa-aaaa-4aaa-8aaa-000000000001')
ON CONFLICT (report_id, user_id) DO NOTHING;

COMMIT;

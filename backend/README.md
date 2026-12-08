# Backend Supabase PostgreSQL — LaporWarga

Skema basis data PostgreSQL, kebijakan Row Level Security (RLS), trigger siklus hidup, fungsi RPC, konfigurasi Storage bucket privat, dan seed data untuk aplikasi Flutter Android **LaporWarga**.

Seluruh rancangan ini disusun berdasarkan analisis kode frontend di `../lib/`.

---

## 1. Struktur Folder

```text
backend/
├── README.md
├── .env.example
└── supabase/
    ├── config.toml
    ├── seed.sql
    └── migrations/
        ├── 20261202000001_extensions_and_enums.sql
        ├── 20261202000002_core_tables.sql
        ├── 20261202000003_functions_and_triggers.sql
        ├── 20261202000004_rls_policies.sql
        ├── 20261202000005_storage_and_realtime.sql
        └── 20261202000006_views_and_indexes.sql
```

---

## 2. Diagram Relasi Entitas (ERD)

```mermaid
erDiagram
    communities ||--o{ profiles : "has members"
    communities ||--o{ reports : "scopes (multi-tenant)"
    profiles ||--o{ reports : "created_by"
    reports ||--o{ report_attachments : "has photos (max 3 report + proof)"
    reports ||--o| report_ai_analyses : "optional AI suggestion"
    reports ||--o{ report_updates : "append-only timeline"
    reports ||--o{ report_affected_users : "affected residents"
    profiles ||--o{ report_affected_users : "supports"
    profiles ||--o{ report_updates : "changed_by_id"
    report_attachments ||--o{ report_updates : "proof_attachment_id"
    profiles ||--o{ ai_usage_logs : "rate-limit audit"

    communities {
        uuid id PK
        text code UK
        text name
        boolean is_default
    }

    profiles {
        uuid id PK
        uuid community_id FK
        text display_name
        user_role role
        boolean notify_status
        boolean motion_enabled
    }

    reports {
        uuid id PK
        uuid community_id FK
        uuid created_by FK
        text code UK
        text title
        text description
        report_category category
        report_priority priority
        report_status status
        text location
        boolean human_confirmed_ai
        integer affected_count
        timestamptz submitted_at
    }

    report_attachments {
        uuid id PK
        uuid report_id FK
        uuid community_id FK
        uuid uploaded_by FK
        attachment_kind attachment_kind
        text file_name
        text storage_path UK
        text mime_type
        integer size_bytes
        smallint sort_order
    }

    report_ai_analyses {
        uuid id PK
        uuid report_id FK
        uuid community_id FK
        text title
        text description
        report_category category
        text summary
        report_priority priority
        text[] observations
        text possible_issue
        text limitations
        text next_step
        text[] missing_information
    }

    report_updates {
        uuid id PK
        uuid report_id FK
        uuid community_id FK
        report_status previous_status
        report_status status
        report_priority priority
        text note
        uuid changed_by_id FK
        text changed_by_label
        uuid proof_attachment_id FK
    }

    report_affected_users {
        uuid report_id PK
        uuid user_id PK
        uuid community_id FK
    }

    ai_usage_logs {
        uuid id PK
        uuid user_id FK
        uuid community_id FK
        uuid report_id FK
        smallint photo_count
        boolean succeeded
        integer latency_ms
        text error_code
    }
```

---

## 3. Pemetaan Frontend Flutter ke Backend Supabase

| Kontrak / Fitur Frontend | Sumber Kode Flutter | Implementasi Supabase PostgreSQL |
|---|---|---|
| `AuthRepository` (`signIn`, `register`, `signOut`) | `lib/data/repositories/auth_repository.dart`, `lib/data/models/profile.dart` | Supabase Auth (`auth.users`) + trigger `handle_new_user()` otomatis membuat `profiles` (`role = 'resident'`) + baca profil lewat `v_my_profile`. |
| Preferensi profil (`notifikasi`, `latar bergerak`) | `lib/features/profile/profile_page.dart` | Kolom `profiles.notify_status` & `profiles.motion_enabled` (boleh di-update pemilik sendiri, sementara `role` & `community_id` terkunci oleh trigger). |
| `ReportRepository.fetchVisible()` | `lib/data/repositories/report_repository.dart` | Query `reports` dengan nested select `report_attachments(*)`, `report_ai_analyses(*)`, `report_updates(*)`. RLS otomatis menyaring komunitas sendiri dan menyembunyikan draft orang lain. |
| `ReportRepository.saveDraft()` | `lib/state/report_form_controller.dart` | `upsert` ke `reports` dengan `status = 'draft'` (hanya pemilik draft; tidak bisa mengubah laporan terkirim). |
| `ReportRepository.submit()` | `lib/data/repositories/mock_report_repository.dart` | Panggil RPC `submit_report(p_report_id)`. Idempotent, validasi deskripsi >= 10 karakter + kategori + `human_confirmed_ai`, generate kode unik `LW-XXXXXXXX`, serta trigger otomatis menulis entri timeline awal `'Laporan dikirim.'` dengan label `'Warga'`. |
| `ReportRepository.deleteDraft()` | `lib/features/report/create_report_page.dart` | `DELETE FROM reports WHERE id = ...` (RLS hanya mengizinkan pemilik saat `status = 'draft'`; `ON DELETE CASCADE` membersihkan lampiran & analisis AI). |
| `ReportRepository.updateStatus()` | `lib/features/admin/status_update_panel.dart` | Panggil RPC `update_report_status(p_report_id, p_status, p_note, p_priority, p_proof_attachment_id)`. Memvalidasi state machine `nextAllowed`, mewajibkan catatan, dan mencatat timeline secara atomik. |
| `ReportRepository.addNote()` | `lib/features/admin/status_update_panel.dart` | Panggil RPC `add_report_note(p_report_id, p_note, p_priority)`. Menambah entri timeline tanpa mengubah status. |
| `ReportRepository.changes` | `lib/state/reports_controller.dart` | Supabase Realtime (`supabase_realtime` pada `reports`, `report_updates`, `report_attachments`, `report_ai_analyses`). |
| `AiService` (`AiAnalysis`) | `lib/data/models/ai_analysis.dart`, `lib/data/services/ai_service.dart` | Edge Function `analyze-report` menyimpan hasil ke `report_ai_analyses` dan mencatat audit/rate-limit di `ai_usage_logs`. Tombol *"Hasil AI kurang tepat"* menghapus baris di `report_ai_analyses`. |
| `PhotoService` (`ReportAttachment`) | `lib/data/services/photo_service.dart`, `lib/features/admin/status_update_panel.dart` | Upload ke bucket privat `report-photos` dengan path `{community_id}/{report_id}/{file_name}`, simpan metadata di `report_attachments` (trigger membatasi maks. 3 foto `report`), tampilkan via `createSignedUrl`. |
| `AffectedReports` ("Saya juga terdampak") | `lib/state/affected_reports.dart`, `lib/features/report/report_detail_page.dart` | Panggil RPC `toggle_report_affected(p_report_id)`. Status pribadi dicek dari `report_affected_users` (RLS hanya menampilkan milik sendiri), jumlah agregat tersimpan di `reports.affected_count`. |
| Statistik & Riwayat Pengurus | `lib/features/resident/resident_home_page.dart`, `lib/features/admin/admin_dashboard_page.dart`, `lib/features/admin/admin_history_page.dart` | RPC `get_community_report_stats()` dan view `v_admin_history` (mendukung filter rentang tanggal & pagination server-side). |

---

## 4. Menjalankan Migrasi

### Opsi A — Menggunakan Supabase CLI (Disarankan untuk Development Lokal)

```bash
cd backend
supabase start
supabase db reset
```

`supabase db reset` akan menjalankan seluruh migrasi di `supabase/migrations/` secara berurutan lalu mengisi data contoh dari `supabase/seed.sql`.

Untuk mendorong migrasi ke proyek Supabase Cloud:

```bash
cd backend
supabase link --project-ref <PROJECT_REF>
supabase db push
```

### Opsi B — Langsung melalui Supabase Dashboard (SQL Editor)

Jalankan isi file migrasi secara berurutan:
1. `supabase/migrations/20261202000001_extensions_and_enums.sql`
2. `supabase/migrations/20261202000002_core_tables.sql`
3. `supabase/migrations/20261202000003_functions_and_triggers.sql`
4. `supabase/migrations/20261202000004_rls_policies.sql`
5. `supabase/migrations/20261202000005_storage_and_realtime.sql`
6. `supabase/migrations/20261202000006_views_and_indexes.sql`
7. *(Opsional untuk demo/pengujian)* `supabase/seed.sql`

---

## 5. Daftar Periksa Keamanan & Pengujian RLS

Seed data menyediakan dua komunitas (`RT 04 / RW 02` dan `RT 05 / RW 02`) dengan akun demo berikut (kata sandi: `demo123`):

| Email | Nama Tampilan | Role | Komunitas |
|---|---|---|---|
| `warga@demo.id` | Warga 01 | `resident` | RT 04 / RW 02 |
| `admin@demo.id` | Ketua RT | `admin` | RT 04 / RW 02 |
| `warga2@demo.id` | Warga 02 | `resident` | RT 04 / RW 02 |
| `warga.rt05@demo.id` | Warga RT 05 | `resident` | RT 05 / RW 02 |

Skenario penting yang sudah ditegakkan di level database:
1. **Isolasi lintas komunitas**: `warga@demo.id` dan `admin@demo.id` tidak bisa membaca `LW-9B050001` milik `RT 05 / RW 02`.
2. **Privasi draft**: Draft milik `warga@demo.id` tidak terlihat oleh `warga2@demo.id` maupun `admin@demo.id`.
3. **Anonimitas pelapor**: `report_updates.changed_by_label` menyimpan `'Warga'` untuk pelapor dan warga tidak bisa membaca baris `profiles` milik tetangga lain.
4. **Anti eskalasi role**: `UPDATE profiles SET role = 'admin'` dari sesi warga ditolak oleh RLS dan trigger `trg_profiles_prevent_escalation`.
5. **State machine status**: Transisi di luar `submitted -> reviewing|rejected`, `reviewing -> in_progress|rejected`, `in_progress -> resolved` otomatis ditolak server.
6. **Bucket foto privat**: Akses foto tanpa signed URL atau lintas `community_id` ditolak oleh kebijakan RLS pada `storage.objects`.

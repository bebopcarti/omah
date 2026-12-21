# OmahSaya Integrated AI & OCR Backend

Dockerized FastAPI backend combining **RapidOCR** (local receipt text extraction & spatial grouping) and **Google Gemini (`google-genai`)** for all AI features in the **OmahSaya** Flutter Android app.

## Features & Endpoints

| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/health` | Health check (`ocr_ready`, `gemini_configured`, `gemini_model`) |
| `POST` | `/extract` | Legacy RapidOCR receipt extraction endpoint |
| `POST` | `/api/v1/receipt/scan` | **Scan Receipt**: RapidOCR + Gemini multimodal item normalization, inventory matching, category & shelf-life estimation |
| `POST` | `/api/v1/stock/parse-nl` | **AI Quick Stock Log**: Natural-language `IN` / `OUT` parsing with unit conversion & inventory matching |
| `POST` | `/api/v1/usage/parse-nl` | **Daily Usage Log (AI Quick Text)**: Natural-language consumption (`OUT`) parsing matched to existing stock |
| `POST` | `/api/v1/restock/suggest` | **Suggested Restock**: Prioritized restock recommendations from low stock, expiry, and 30-day usage burn rate |

## Running with Docker Compose

1. Create `backend/.env` from `backend/.env.example`:
   ```bash
   cd backend
   cp .env.example .env
   ```
2. Set your `GEMINI_API_KEY` in `backend/.env`:
   ```dotenv
   GEMINI_API_KEY=your-real-gemini-api-key
   GEMINI_MODEL=gemini-2.5-flash
   PORT=2323
   ```
3. Build and start the container:
   ```bash
   docker compose up --build -d
   ```
4. Verify health:
   ```bash
   curl http://localhost:2323/health
   ```

## Connecting from the OmahSaya Android App

- **Android Emulator**: Default URL is `http://10.0.2.2:2323` (automatically configured on Android).
- **Physical Android Device (same Wi-Fi)**: Find your computer's LAN IP (e.g., `http://192.168.1.10:2323`), open OmahSaya, tap the **AI Server Settings** icon on the Home screen, enter the URL, tap **Test Connection**, and **Save**.
- You can also override the default at build time:
  ```bash
  flutter run --dart-define=BACKEND_URL=http://192.168.1.10:2323
  ```

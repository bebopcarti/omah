# OmahSaya Integrated AI & OCR Backend

Stateless Dockerized FastAPI backend combining **RapidOCR** (local receipt OCR + spatial grouping) and **Google Gemini (`google-genai`)**, configured directly around the **OmahSaya** Flutter app's SQLite v2 data models (`Item`, `ItemCategory`, `StockBatch`, `StockTransaction`, `ShoppingItem`, `Receipt`, `ReceiptLine`).

All household inventory data lives in SQLite on the Android device and is passed to these endpoints as structured request context.

## Features & Endpoints

| Method | Endpoint | App Data Sent | Purpose |
|---|---|---|---|
| `GET` | `/health` | — | Health check (`ocr_ready`, `gemini_configured`, `gemini_model`) |
| `POST` | `/extract` | `file` | Legacy RapidOCR receipt extraction |
| `POST` | `/api/v1/receipt/scan` | `file`, `items_json`, `categories_json` | **Scan Receipt**: RapidOCR + Gemini item normalization, `item_id` matching, `category_id` assignment, and `expiry_date` estimation |
| `POST` | `/api/v1/stock/parse-nl` | `text`, `items`, `categories` | **AI Quick Stock Log**: Natural-language `IN`/`OUT` parsing with unit conversion & SQLite item/category matching |
| `POST` | `/api/v1/usage/parse-nl` | `text`, `available_items` | **Daily Usage Log (AI Quick Text)**: Consumption (`OUT`) parsing strictly matched to available stock |
| `POST` | `/api/v1/restock/suggest` | `items`, `expiring_batches`, `usage_stats`, `shopping_list` | **Suggested Restock**: Prioritized restock recommendations from low stock, FEFO expiry, and 30-day `OUT` burn rate |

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

- **Android Emulator**: Default URL is `http://10.0.2.2:2323`.
- **Physical Android Device (same Wi-Fi)**: Tap the **AI Backend Server** icon on the Home screen header, enter `http://<PC_LAN_IP>:2323`, tap **Test**, and **Save Server URL**.
- Optional build-time override:
  ```bash
  flutter run --dart-define=BACKEND_URL=http://192.168.1.10:2323
  ```

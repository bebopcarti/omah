import os
from pathlib import Path
from typing import Optional

from dotenv import load_dotenv

_BACKEND_ENV = Path(__file__).resolve().parents[1] / ".env"
load_dotenv(dotenv_path=_BACKEND_ENV)
load_dotenv()

DEFAULT_CATEGORIES: list[str] = [
    "Kitchen",
    "Cleaning",
    "Bathroom",
    "Essentials",
    "Food & Beverages",
]

_PLACEHOLDER_KEYS = {
    "",
    "your-gemini-api-key",
    "YOUR_GEMINI_API_KEY",
    "changeme",
}


def get_gemini_api_key() -> Optional[str]:
    """Return configured Gemini API key, or None if unset/placeholder."""
    key = os.getenv("GEMINI_API_KEY", "").strip()
    if key in _PLACEHOLDER_KEYS:
        return None
    return key


def get_gemini_model() -> str:
    """Return configured Gemini model name."""
    model = os.getenv("GEMINI_MODEL", "gemini-2.5-flash").strip()
    return model or "gemini-2.5-flash"


def is_gemini_configured() -> bool:
    """True when a real GEMINI_API_KEY is available."""
    return get_gemini_api_key() is not None

import os
from dotenv import load_dotenv

load_dotenv() # Load env vars before importing routers

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from app.api.v1.auth import router as auth_router
from app.api.v1.invoices import router as invoices_router
from app.api.v1.ai import router as ai_router
from app.api.v1.etims import router as etims_router
from app.core.database import init_db

app = FastAPI()

# CORS configuration
raw_origins = os.getenv("ALLOWED_ORIGINS", "").strip()
default_origins = [
    "http://localhost:3000",
    "http://localhost:8000",
    "http://127.0.0.1:3000",
    "http://127.0.0.1:8000",
    "http://10.0.2.2:8000",
]
allowed_origins = [origin.strip() for origin in raw_origins.split(",") if origin.strip()]
if not allowed_origins:
    allowed_origins = default_origins
is_wildcard = "*" in allowed_origins

# Dev clients (Flutter web, Vite, ...) bind to a random port, so a fixed origin
# list can never cover them and their preflight would get a 400 from
# CORSMiddleware. Allow loopback / emulator / LAN origins by default; override
# with CORS_ORIGIN_REGEX, or set it to "none" to disable the pattern.
default_origin_regex = (
    r"^https?://(localhost|127\.0\.0\.1|10\.0\.2\.2|192\.168\.\d{1,3}\.\d{1,3})(:\d+)?$"
)
origin_regex = os.getenv("CORS_ORIGIN_REGEX", default_origin_regex).strip()
if origin_regex.lower() in ("", "none"):
    origin_regex = None

app.add_middleware(
    CORSMiddleware,
    allow_origins=allowed_origins,
    allow_origin_regex=origin_regex,
    # If using wildcard "*", allow_credentials MUST be False in FastAPI
    allow_credentials=not is_wildcard,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(auth_router, prefix="/api/v1/auth")
app.include_router(invoices_router, prefix="/api/v1")
app.include_router(ai_router, prefix="/api/v1")
app.include_router(etims_router, prefix="/api/v1")

@app.on_event("startup")
def startup_event():
    print("API is starting up...")
    init_db()
    print("API startup complete!")

@app.get("/test-cors")
async def test_cors():
    return {"message": "CORS is working! Connection successful."}

@app.get("/")
async def root():
    return {"message": "API is running"}

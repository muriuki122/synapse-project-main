import os
from dotenv import load_dotenv

load_dotenv() # Load env vars before importing routers

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from app.api.v1.auth import router as auth_router
from app.api.v1.invoices import router as invoices_router
from app.api.v1.ai import router as ai_router
from app.core.database import init_db

app = FastAPI()

# CORS configuration
allowed_origins = os.getenv("ALLOWED_ORIGINS", "*").split(",")
is_wildcard = "*" in allowed_origins
# If allowed_origins is just ["*"], CORSMiddleware handles it.
# We only want the fallback if the env var is completely empty.
if not os.getenv("ALLOWED_ORIGINS"):
    allowed_origins = ["http://localhost:3000", "http://localhost:8000", "http://10.0.2.2:8000"]
    is_wildcard = False

app.add_middleware(
    CORSMiddleware,
    allow_origins=allowed_origins,
    # If using wildcard "*", allow_credentials MUST be False in FastAPI
    allow_credentials=not is_wildcard,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(auth_router, prefix="/api/v1/auth")
app.include_router(invoices_router, prefix="/api/v1")
app.include_router(ai_router, prefix="/api/v1")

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
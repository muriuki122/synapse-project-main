# app/core/config.py

from typing import Optional
from pydantic_settings import BaseSettings
from pydantic import ConfigDict

class Settings(BaseSettings):
    """
    This configuration is designed to work with a standard string secret_key.
    """
    # The .env file MUST contain SECRET_KEY
    secret_key: str
    algorithm: str = "HS256"
    access_token_expire_minutes: int = 5256000  # 10 years (permanent login - never expires)
    openai_api_key: Optional[str] = None
    openai_base_url: Optional[str] = None  # Defaults to https://api.openai.com/v1
    openai_model: str = "gpt-4o-mini"

    # AI provider (DeepSeek - OpenAI-compatible API)
    deepseek_api_key: Optional[str] = None
    deepseek_base_url: str = 'https://api.deepseek.com'
    deepseek_model: str = 'deepseek-chat'

    # Background worker / email settings
    queue_db_url: str = 'sqlite:///./task_queue.db'
    app_name: str = 'InvoiceSnap'
    smtp_server: Optional[str] = None
    smtp_port: int = 587
    smtp_user: Optional[str] = None
    smtp_password: Optional[str] = None

    # eTIMS is an optional, per-business compliance integration. OSCU uses the
    # official KRA hosts below. A VSCU installation is reached through the
    # business's own private/loopback endpoint, which is validated separately.
    etims_oscu_sandbox_base_url: str = (
        'https://etims-api-sbx.kra.go.ke/etims-api'
    )
    etims_oscu_production_base_url: str = (
        'https://etims-api.kra.go.ke/etims-api'
    )
    etims_vscu_default_base_url: str = 'http://127.0.0.1:8088'
    # Dedicated key material for encrypting eTIMS device credentials at rest.
    # Any long random passphrase is accepted. When omitted, a separate key is
    # derived from SECRET_KEY so existing deployments keep working.
    etims_encryption_key: Optional[str] = None
    etims_request_timeout_seconds: float = 20.0
    etims_max_attempts: int = 10

    # --- Pydantic V2 Configuration ---
    # This tells Pydantic to load variables from the .env file
    model_config = ConfigDict(
        env_file='.env',
        extra='ignore'
    )

# Create a single settings instance to be used across the application
settings = Settings()

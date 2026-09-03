# app/schemas/token.py
from pydantic import BaseModel


class Token(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    user_id: str


class TokenRefresh(BaseModel):
    user_id: str
    refresh_token: str


class TokenLogout(BaseModel):
    user_id: str
    refresh_token: str
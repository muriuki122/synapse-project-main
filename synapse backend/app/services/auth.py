# in app/services/auth.py

import secrets
import base64
from datetime import datetime, timedelta
from typing import Optional, Tuple

from sqlalchemy.orm import Session
from fastapi import HTTPException, status

from app.models.models import User
from app.models.token import RefreshToken
from app.core.security import get_password_hash, verify_password, create_access_token
# The 'settings' import is kept for other potential uses, but we will bypass it for the refresh token expiry.
from app.core.config import settings


class AuthService:
    @staticmethod
    def register_user(
        db: Session, 
        email: str, 
        password: str,
        name: str,
        username: str,
        phone: str
    ) -> User:
        # Check if user already exists
        user = db.query(User).filter(User.email == email).first()
        if user:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Email already registered"
            )
        
        # Create new user with all the fields from the registration request
        hashed_password = get_password_hash(password)
        db_user = User(
            email=email, 
            password_hash=hashed_password,
            full_name=name,       # Maps "name" from Flutter to "full_name" in the DB
            username=username,     # Maps "username" from Flutter to "username" in the DB
            phone_number=phone    # Maps "phone" from Flutter to "phone_number" in the DB
        )
        db.add(db_user)
        db.commit()
        db.refresh(db_user)
        return db_user
    
    @staticmethod
    def authenticate_user(db: Session, email: str, password: str) -> Optional[User]:
        user = db.query(User).filter(User.email == email).first()
        if not user or not verify_password(password, user.password_hash):
            return None
        return user
    
    @staticmethod
    def create_refresh_token() -> Tuple[str, str, datetime]:
        # Generate a random token
        token_bytes = secrets.token_bytes(48)
        plain_token = base64.urlsafe_b64encode(token_bytes).decode('utf-8')
        
        # Hash the token for storage
        token_hash = get_password_hash(plain_token)
        
        # --- FINAL FIX: Hardcode the expiry to bypass the settings error ---
        expires_at = datetime.utcnow() + timedelta(days=7)
        
        return plain_token, token_hash, expires_at
    
    @staticmethod
    def issue_tokens(db: Session, user: User) -> dict:
        # --- KEY FIX: Use the modern API for creating tokens ---
        # Create a payload for the token. The 'sub' (subject) claim is standard.
        payload = {"sub": str(user.id)}
        
        # Create access token using the 'data' argument for modern JWT libraries
        access_token = create_access_token(data=payload)
        
        # Create refresh token using the corrected method
        plain_refresh_token, hashed_refresh_token, expires_at = AuthService.create_refresh_token()
        
        # Store refresh token in database
        db_refresh_token = RefreshToken(
            user_id=user.id,
            token_hash=hashed_refresh_token,
            expires_at=expires_at
        )
        db.add(db_refresh_token)
        db.commit()
        
        return {
            "access_token": access_token,
            "refresh_token": plain_refresh_token,
            "user_id": str(user.id)
        }
    
    @staticmethod
    def refresh_tokens(db: Session, user_id: str, refresh_token: str) -> dict:
        # Find valid refresh tokens for this user
        valid_tokens = db.query(RefreshToken).filter(
            RefreshToken.user_id == user_id,
            RefreshToken.revoked_at.is_(None),
            RefreshToken.expires_at > datetime.utcnow()
        ).all()
        
        # Verify the provided token against any valid token
        matched_token = None
        for token in valid_tokens:
            if verify_password(token.token_hash, refresh_token):
                matched_token = token
                break
        
        if not matched_token:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid refresh token"
            )
        
        # Revoke the old token
        matched_token.revoked_at = datetime.utcnow()
        db.commit()
        
        # Get user
        user = db.query(User).filter(User.id == user_id).first()
        if not user:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found"
            )
        
        # Issue new tokens
        return AuthService.issue_tokens(db, user)
    
    @staticmethod
    def revoke_token(db: Session, user_id: str, refresh_token: str) -> None:
        # Find the token to revoke
        tokens = db.query(RefreshToken).filter(
            RefreshToken.user_id == user_id,
            RefreshToken.revoked_at.is_(None)
        ).all()
        
        # Verify and revoke the matching token
        for token in tokens:
            if verify_password(token.token_hash, refresh_token):
                token.revoked_at = datetime.utcnow()
                db.commit()
                break
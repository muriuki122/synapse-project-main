# synapse backend/app/api/v1/auth.py

from datetime import timedelta
from typing import Any
from pydantic import BaseModel

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.core.security import (
    get_password_hash,
    authenticate_user,
    create_access_token,
    create_refresh_token,
    get_current_user,
    verify_token,
)
from app.models.models import User
from app.schemas.user import UserRegister, UserResponse, UserUpdate
from app.services.etims import EtimsService
from app.schemas.token import Token, TokenRefresh

# --- Router Definition ---
router = APIRouter()

# --- Login Schema ---
class UserLogin(BaseModel):
    email: str | None = None
    username: str | None = None
    identifier: str | None = None
    password: str

class UserGoogleLogin(BaseModel):
    id_token: str
    email: str
    name: str

# --- Registration Endpoint ---
@router.post("/register", status_code=status.HTTP_201_CREATED, response_model=UserResponse)
async def register_user(
    user_data: UserRegister,
    db: Session = Depends(get_db)
):
    """
    Register a new user in the system.
    """
    # 1. Check if a user with this EMAIL already exists
    existing_user_by_email = db.query(User).filter(User.email == user_data.email).first()
    if existing_user_by_email:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="A user with this email already exists."
        )
    
    # 2. Check if this USERNAME is already taken
    existing_user_by_username = db.query(User).filter(User.username == user_data.username).first()
    if existing_user_by_username:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="This username is already taken."
        )
    
    # 3. Hash the password
    hashed_password = get_password_hash(user_data.password)
    
    # 4. Create the new user object
    new_user = User(
        email=user_data.email,
        username=user_data.username,
        password_hash=hashed_password,
        full_name=user_data.name,
        phone_number=user_data.phone
    )
    
    # 5. Save to database
    db.add(new_user)
    db.commit()
    db.refresh(new_user)
    
    return new_user

# --- Login Endpoint ---
@router.post("/login", response_model=Token)
async def login_for_access_token(
    user_data: UserLogin,
    db: Session = Depends(get_db)
):
    # Resolve identifier
    identifier = user_data.email or user_data.username or user_data.identifier
    if not identifier:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Identifier (email or username) is required"
        )

    # Note: We use the resolved identifier as the username for the auth function
    user = authenticate_user(db, username=identifier, password=user_data.password)
    
    if not user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password",
            headers={"WWW-Authenticate": "Bearer"},
        )
    
    # Permanent login - tokens never expire (10 years)
    access_token_expires = timedelta(days=3650)
    access_token = create_access_token(
        data={"sub": str(user.id)},
        expires_delta=access_token_expires
    )
    
    refresh_token_expires = timedelta(days=3650)
    refresh_token = create_refresh_token(
        data={"sub": str(user.id)},
        expires_delta=refresh_token_expires
    )
    
    return {
        "access_token": access_token,
        "refresh_token": refresh_token,
        "token_type": "bearer",
        "user_id": str(user.id)
    }

# --- Token Refresh Endpoint ---
@router.post("/refresh", response_model=Token)
async def refresh_access_token(
    refresh_data: TokenRefresh,
    db: Session = Depends(get_db)
):
    """
    Issue a new access token using a valid refresh token.
    """
    token_data = verify_token(refresh_data.refresh_token)
    
    if not token_data or token_data.get("type") != "refresh":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired refresh token",
            headers={"WWW-Authenticate": "Bearer"},
        )
    
    user_id = token_data.get("sub")
    if user_id != refresh_data.user_id:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token does not match user ID",
            headers={"WWW-Authenticate": "Bearer"},
        )
    
    user = db.query(User).filter(User.id == user_id).first()
    if not user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User not found",
            headers={"WWW-Authenticate": "Bearer"},
        )

    # Issue new tokens (Access + Rotated Refresh) - Permanent login
    access_token_expires = timedelta(days=3650)
    access_token = create_access_token(
        data={"sub": str(user.id)},
        expires_delta=access_token_expires
    )
    
    # Optional: Rotate refresh token too for security
    refresh_token_expires = timedelta(days=3650)
    new_refresh_token = create_refresh_token(
        data={"sub": str(user.id)},
        expires_delta=refresh_token_expires
    )
    
    return {
        "access_token": access_token,
        "refresh_token": new_refresh_token,
        "token_type": "bearer",
        "user_id": str(user.id)
    }


# --- Google Social Login Endpoint ---
@router.post("/google", response_model=Token)
async def google_login(
    user_data: UserGoogleLogin,
    db: Session = Depends(get_db)
):
    """
    Handle Google Sign-In. Check if user exists, if not, create them.
    Then return access/refresh tokens.
    """
    print(f"DEBUG: Processing Google Login for {user_data.email}")
    # 1. Check if user exists by email
    user = db.query(User).filter(User.email == user_data.email).first()
    
    if not user:
        print(f"DEBUG: Creating NEW user for {user_data.email}")
        # Create a new user account if they don't exist
        import random
        import string
        username_suffix = ''.join(random.choices(string.ascii_lowercase + string.digits, k=4))
        # Handle case where email might be missing or malformed for username base
        base_username = user_data.email.split('@')[0] if '@' in user_data.email else "user"
        
        user = User(
            email=user_data.email,
            username=f"{base_username}_{username_suffix}",
            full_name=user_data.name,
            password_hash=get_password_hash('google_' + ''.join(random.choices(string.ascii_letters + string.digits, k=16))),
            is_active=True
        )
        db.add(user)
        try:
            db.commit()
            db.refresh(user)
            print(f"DEBUG: Successfully created user {user.username}")
        except Exception as e:
            db.rollback()
            print(f"DEBUG: Database error creating Google user: {e}")
            raise HTTPException(status_code=500, detail="Failed to create account")

    # 2. Generate tokens - Permanent login (10 years)
    access_token_expires = timedelta(days=3650)
    access_token = create_access_token(
        data={"sub": str(user.id)},
        expires_delta=access_token_expires
    )
    
    refresh_token_expires = timedelta(days=3650)
    refresh_token = create_refresh_token(
        data={"sub": str(user.id)},
        expires_delta=refresh_token_expires
    )
    
    return {
        "access_token": access_token,
        "refresh_token": refresh_token,
        "token_type": "bearer",
        "user_id": str(user.id)
    }

# --- Current User Endpoint ---
@router.get("/me", response_model=UserResponse)
async def read_users_me(current_user: User = Depends(get_current_user)):
    """
    Get the current authenticated user's profile information.
    """
    return current_user

# --- Update Profile Endpoint ---
@router.patch("/update-profile", response_model=UserResponse)
async def update_profile(
    profile_data: UserUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    # Update fields
    update_data = profile_data.model_dump(exclude_unset=True)
    
    # Check if eTIMS initialization is needed
    # We trigger it if KRA PIN is provided for the first time or if it changes
    needs_etims_init = False
    if "kra_pin" in update_data and update_data["kra_pin"] != current_user.kra_pin:
        needs_etims_init = True
    elif "etims_branch_id" in update_data and update_data["etims_branch_id"] != current_user.etims_branch_id:
        needs_etims_init = True
    
    # Apply initial updates
    for key, value in update_data.items():
        setattr(current_user, key, value)
    
    if needs_etims_init and current_user.kra_pin:
        from app.services.etims import EtimsService
        # Use default "00" if branch_id is not set
        branch_id = current_user.etims_branch_id or "00"
        
        init_result = await EtimsService.initialize_device(current_user.kra_pin, branch_id)
        
        if init_result["status"] == "SUCCESS":
            current_user.etims_device_sn = init_result["device_sn"]
            current_user.etims_vscu_key = init_result["vscu_key"]
        else:
            # We don't block the profile update, but we could log the error
            print(f"eTIMS Init Failed: {init_result.get('error')}")

    db.add(current_user)
    db.commit()
    db.refresh(current_user)
    return current_user

# --- eTIMS Sync Endpoint ---
@router.post("/etims/sync")
async def sync_etims_invoices(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db)
):
    """
    Simulates "detecting" invoices from eTIMS once a PIN is active.
    """
    if not current_user.kra_pin or not current_user.etims_vscu_key:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="eTIMS not initialized. Please set your KRA PIN in your profile."
        )
    
    # 1. Fetch detected invoices from sync service
    detected_invoices = await EtimsService.fetch_external_invoices(current_user.kra_pin)
    
    # 2. Return them to the client for confirmation/import
    return {
        "status": "SUCCESS",
        "message": f"Detected {len(detected_invoices)} invoices from eTIMS.",
        "invoices": detected_invoices
    }

# --- eTIMS Signing Endpoint ---
@router.post("/etims/sign")
async def sign_invoice_with_etims(
    invoice_data: dict,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db)
):
    """
    A mock endpoint to simulate eTIMS invoice signing.
    """
    if not current_user.etims_vscu_key:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="eTIMS device not initialized. Please complete your profile with KRA PIN and Branch ID."
        )
    
    result = await EtimsService.sign_invoice(invoice_data, current_user.etims_vscu_key)
    return result

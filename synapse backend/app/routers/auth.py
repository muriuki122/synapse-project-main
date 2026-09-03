# in app/routers/auth.py

from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.security import OAuth2PasswordRequestForm
from sqlalchemy.orm import Session

from app.services.auth import AuthService
from app.core.database import get_db
from app.schemas.token import Token

# Create a router for all authentication-related endpoints
router = APIRouter()

# --- LOGIN ENDPOINTS ---

# This is the standard OAuth2 login endpoint
@router.post("/login", response_model=Token, status_code=status.HTTP_200_OK)
def login_for_access_token(
    form_data: OAuth2PasswordRequestForm = Depends(),
    db: Session = Depends(get_db)
):
    user = AuthService.authenticate_user(db, form_data.username, form_data.password)
    if not user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password",
            headers={"WWW-Authenticate": "Bearer"},
        )
    tokens = AuthService.issue_tokens(db, user)
    return tokens

# This is the Flutter-friendly login endpoint that accepts JSON
@router.post("/login-json", response_model=Token, status_code=status.HTTP_200_OK)
def login_with_json(
    login_data: dict,
    db: Session = Depends(get_db)
):
    print(">>> DEBUG: login_with_json function was called!")

    email = login_data.get('identifier') or login_data.get('email') or login_data.get('username')
    password = login_data.get('password')

    print(f">>> DEBUG: Received email: {email}, password: [REDACTED]")

    if not email or not password:
        print(">>> DEBUG: Email or password was missing. Returning 400 error.")
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Identifier and password are required"
        )

    user = AuthService.authenticate_user(db, email, password)
    if not user:
        print(">>> DEBUG: User not found. Returning 401 error.")
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password",
        )
    
    tokens = AuthService.issue_tokens(db, user)
    print(f">>> DEBUG: Tokens issued successfully. Returning tokens.")
    return tokens

# --- REGISTRATION ENDPOINT ---

@router.post("/register", status_code=status.HTTP_201_CREATED)
def register_user(
    registration_data: dict,
    db: Session = Depends(get_db)
):
    print(">>> DEBUG: register_user function was called!")

    # Extract data from the JSON body sent by Flutter
    name = registration_data.get('name')
    email = registration_data.get('email')
    username = registration_data.get('username')
    password = registration_data.get('password')
    phone = registration_data.get('phone')

    print(f">>> DEBUG: Received data: name={name}, email={email}, username={username}, phone={phone}")

    # Basic validation
    if not all([name, email, username, password, phone]):
        print(">>> DEBUG: Missing fields. Returning 400 error.")
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="All fields are required for registration."
        )
    
    print(">>> DEBUG: About to call AuthService.register_user...")
    try:
        # This now calls the updated service method with all the fields
        new_user = AuthService.register_user(
            db, 
            email=email, 
            password=password,
            name=name,
            username=username,
            phone=phone
        )
        print(f">>> DEBUG: User registered successfully: {new_user.email}")
        return {"message": "User registered successfully. Please log in."}
    except HTTPException as e:
        print(f">>> DEBUG: AuthService raised an HTTPException: {e.detail}")
        raise e
    except Exception as e:
        print(f">>> DEBUG: An unexpected error occurred during registration: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="An unexpected error occurred during registration."
        )

@router.get("/test-router")
def test_router():
    return {"message": "The auth router is working!"}

@router.get("/canary")
def canary_endpoint():
    """A simple test to see if the auth router is loading."""
    return {"status": "The auth router is loaded and working."}            
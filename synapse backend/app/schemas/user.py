# app/schemas/user.py
from pydantic import BaseModel, EmailStr
from typing import Optional
from uuid import UUID

class UserRegister(BaseModel):
    name: str
    email: EmailStr
    username: str
    password: str
    phone: str

class UserCreate(BaseModel):
    email: EmailStr
    password: str
    full_name: str
    phone_number: str

class UserResponse(BaseModel):
    id: UUID
    email: str
    full_name: str
    phone_number: Optional[str] = None
    username: str
    company_name: Optional[str] = None
    address: Optional[str] = None
    logo_path: Optional[str] = None
    signature_path: Optional[str] = None
    kra_pin: Optional[str] = None
    etims_branch_id: Optional[str] = "00"
    etims_device_sn: Optional[str] = None
    etims_vscu_key: Optional[str] = None
    
    class Config:
        from_attributes = True

class UserUpdate(BaseModel):
    full_name: Optional[str] = None
    phone_number: Optional[str] = None
    company_name: Optional[str] = None
    address: Optional[str] = None
    kra_pin: Optional[str] = None
    etims_branch_id: Optional[str] = None
    etims_device_sn: Optional[str] = None
    etims_vscu_key: Optional[str] = None
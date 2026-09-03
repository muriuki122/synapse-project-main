# Synapse-app

AI-powered invoice app: Flutter mobile client (`invoicesnap-mobile`) with a FastAPI backend (`synapse backend`).

## Getting started
- Backend: copy `synapse backend/.env.example` to `synapse backend/.env` and fill in real values, then run the FastAPI app (see `run-dev.ps1`).
- Mobile: `flutter run` from `invoicesnap-mobile`.

## Security
- `.env` and other local secret files are gitignored - never commit real keys.

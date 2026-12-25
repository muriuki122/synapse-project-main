# Synapse-app

AI-powered invoice app: Flutter mobile client (`invoicesnap-mobile`) with a FastAPI backend (`synapse backend`).

## Local development
1. Backend: copy `synapse backend/.env.example` to `synapse backend/.env` and fill in real values. Create the backend environment and install its requirements:
   ```powershell
   cd "synapse backend"
   python -m venv .venv
   .\.venv\Scripts\python.exe -m pip install -r requirements.txt
   cd ..
   ```
   Then start it from the repository root:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\start_backend.ps1 -Reload
   ```
   This root launcher runs the backend with `synapse backend` as its working directory, which is required because `app` and the relative `.env` and SQLite paths live there.

   To invoke Uvicorn directly, enter the backend directory first:
   ```powershell
   cd "synapse backend"
   uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
   ```
   Running `uvicorn app.main:app` from the repository root causes `ModuleNotFoundError: No module named 'app'`.
   This binds the API for phone access and prints the URL to use.
2. For a phone on the same Wi-Fi, allow the local-network firewall rule once:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\allow_phone_firewall.ps1
   ```
   Over USB, create a tunnel instead:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\start_phone_usb.ps1
   ```
3. Background worker: in a second terminal run:
   ```powershell
   cd "synapse backend"
   python -m app.workers.worker
   ```
   The worker processes email jobs and optional eTIMS submissions. Invoice creation, editing,
   printing and sharing do not wait for this worker or for KRA.
4. Flutter: from `invoicesnap-mobile`, run `flutter run -d chrome --web-port 3001` (or
   `flutter run` for another device). Set the backend URL in the app to `http://localhost:8000`.

## eTIMS integration
- eTIMS is optional and configured separately for each business under Profile.
- Saving an invoice only writes the InvoiceSnap record and queues eTIMS after a successful commit.
- KRA/VSCU failures are recorded on the separate `etims_submissions` record and never block normal invoicing.
- `docker compose up --build` starts both the API and the background worker with a shared queue volume.
- Production submission requires a business-specific KRA PIN, branch, device serial, endpoint and any
  integration credentials supplied by KRA. Code alone does not make an invoice KRA-certified.

### Client onboarding requirements
- A valid business KRA PIN in `A123456789Z` format.
- The registered two-digit eTIMS branch ID, normally `00`.
- The registered eTIMS device serial number.
- OSCU: a KRA-registered OSCU device; verification returns and stores the device `cmcKey` encrypted.
- VSCU: the KRA VSCU application running locally, by default at `http://127.0.0.1:8088`.
- Registered KRA item codes and classification codes on invoice lines intended for eTIMS submission.
- Confirmation that the scanned/manual details belong to the business before KRA verification.

Scan to Connect is an onboarding assistant. It extracts only details visibly present in a supported
QR/document, requires review and confirmation, and never treats a scan as KRA authorization. KRA
verification remains authoritative. InvoiceSnap never asks for or stores an iTax password.

## Security
- `.env` and other local secret files are gitignored - never commit real keys.
"# synapse-project-main" 

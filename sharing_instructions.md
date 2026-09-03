# How to Share InvoiceSnap (Android APK)

To share this app with someone else so they can install it on their phone, you need to generate an **APK** file.

### 1. Build the APK
Open your terminal in the project folder and run:
```powershell
flutter build apk --release
```

### 2. Locate the File
Once the build is finished, the file will be located at:
`build/app/outputs/flutter-apk/app-release.apk`

### 3. Share the File
You can send this `app-release.apk` file via:
- **WhatsApp**: Send as a document.
- **Google Drive / Dropbox**: Upload and share the link.
- **Email**: Attach the file (if it's under 25MB).

> [!TIP]
> When the other person tries to install it, their phone might say "Unsafe app" or "Block by Play Protect". They should tap **"Install anyway"** since this is a private development build.

# Dubois Shop Finance

Offline-first Flutter project for Android and Windows. Shop data is stored in a local SQLite database. The first launch asks you to create an administrator password; keep it safe because it cannot be recovered. The password hash is salted and iterated, but the local SQLite database itself is not encrypted. Anyone with access to the device's app data may be able to read it.

## Features

- Password-protected administrator access (salted PBKDF2-HMAC-SHA256 password hash)
- Multiple shops, daily sales, cash additions, expenses, notes, and configurable profit percentage
- Profit, remaining sales cash, daily cash change, and closing cash calculations
- Per-shop opening cash balance and financial history with date range filters
- CSV export to the app documents directory
- Android SQLite and Windows SQLite FFI

## Build from a repository

Install Flutter and the Android SDK for Android builds. Windows release builds must run on a Windows machine/runner with Visual Studio's **Desktop development with C++** workload.

The included `.github/workflows/build.yml` builds both platforms when pushed to GitHub. From the repository's **Actions** tab, download the `dubois-shop-finance-android` and `dubois-shop-finance-windows` artifacts.

Local Android build:

```sh
flutter create --platforms=android,windows --org com.duboisfinance .
flutter pub get
flutter build apk --release
```

APK output: `build/app/outputs/flutter-apk/app-release.apk`.

Local Windows release build (run on Windows):

```powershell
flutter create --platforms=android,windows --org com.duboisfinance .
flutter pub get
flutter build windows --release
```

Windows output: `build/windows/x64/runner/Release/`.

## Data and backups

Android stores the SQLite database in the app's private database directory. Windows stores it in the current user's application support directory. Uninstalling the app or clearing its data may delete the database; export CSV files regularly. CSV exports are saved under the app documents directory.

This project is provided as source and has not been compiled or validated in the authoring environment. Review and test financial calculations and backup procedures against your ledger before production use.

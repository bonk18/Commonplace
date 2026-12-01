# Publishing Commonplace on GitHub

Current version: **1.0.0+1** (`v1.0.0`). The Android application ID is `com.example.notification_app` for compatibility with existing installations. Decide whether to keep that ID before a wider distribution; changing it creates a separate app and does not migrate local data automatically.

## Sign an Android APK

The release build **does not fall back to the debug key**. Create and keep a private key outside this repository; losing it prevents future in-place updates for people who install your release.

```bash
mkdir -p "$HOME/.config/commonplace"
keytool -genkeypair -v \
  -keystore "$HOME/.config/commonplace/release.jks" \
  -alias commonplace -keyalg RSA -keysize 4096 -validity 10000

export COMMONPLACE_KEYSTORE="$HOME/.config/commonplace/release.jks"
export COMMONPLACE_KEY_ALIAS=commonplace
read -rsp 'Keystore password: ' COMMONPLACE_STORE_PASSWORD; echo
export COMMONPLACE_STORE_PASSWORD
# If you used the same password for the key and keystore:
export COMMONPLACE_KEY_PASSWORD="$COMMONPLACE_STORE_PASSWORD"

flutter pub get
flutter build apk --release --build-name 1.0.0 --build-number 1
"$ANDROID_HOME/build-tools/36.0.0/apksigner" verify --print-certs \
  build/app/outputs/flutter-apk/app-release.apk
sha256sum build/app/outputs/flutter-apk/app-release.apk
```

Flutter may still print “Built app-release.apk” without a key, but that APK is **unsigned** and must not be uploaded. Check that `apksigner` verifies successfully and reports your **private release certificate**, not an Android debug certificate. If you chose a different key password, set `COMMONPLACE_KEY_PASSWORD` to that instead. Keep the `.jks` file and its credentials in a separate secure backup. Do not commit them, and do not upload personal `.notibak` files. The repository ignores these files and APK builds.

**Existing phone warning:** previously installed debug/profile APKs use a different signature. A privately signed release APK cannot install over them with `adb install -r`. Before changing signatures on any phone with data, export a `.notibak`, verify it and plan a separate restore. Do not uninstall or wipe an existing phone merely to test the release.

## Push the source and create a GitHub release

Install [GitHub CLI](https://cli.github.com/) (`gh`) first, or create the repository and release through the GitHub website. From the repository root, after reviewing `git status` and selecting your own GitHub repository name:

```bash
git add .
git diff --cached --stat
git commit -m "Release Commonplace 1.0.0"
gh auth login
gh repo create commonplace --public --source=. --remote=origin --push
git tag -a v1.0.0 -m "Commonplace 1.0.0"
git push origin v1.0.0
gh release create v1.0.0 build/app/outputs/flutter-apk/app-release.apk \
  --title "Commonplace 1.0.0" \
  --notes "First Android release: offline Habits, Todo, Calendar, Plans, portable backups and first-run tour."
```

If the GitHub repository already exists, use `git remote add origin git@github.com:YOUR_USERNAME/commonplace.git` and `git push -u origin main` instead of `gh repo create`. GitHub automatically offers source archives for tagged releases. Attach only the verified, privately signed APK. The five screenshots in [`demo_photos/`](../demo_photos/) contain mock data.

The project currently has **no license**; choose and add one before offering reuse rights. GitHub publication alone does not grant a software license.

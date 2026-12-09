#!/usr/bin/env bash
# Turns this folder (just your code) into an APK.
# Used by Codemagic and Buddy. (GitHub Actions has the same steps in its workflow file.)
# Needs Flutter and Python 3 on the build machine.
set -euo pipefail

# 1) Let Flutter create the Android project files without touching your code.
mkdir -p /tmp/keep
cp -r lib assets pubspec.yaml /tmp/keep/
flutter create --platforms=android --org com.scheduler --project-name scheduler_app .
rm -rf lib assets pubspec.yaml
cp -r /tmp/keep/lib /tmp/keep/assets /tmp/keep/pubspec.yaml .

# 2) Alarm permissions, app name, minimum Android version.
python3 tool/patch_android.py

# 3) Build.
flutter pub get
flutter build apk --release

echo "Done: build/app/outputs/flutter-apk/app-release.apk"

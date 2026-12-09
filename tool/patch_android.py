"""Sets up the generated Android project for the alarm plugin.
Run from the project root after `flutter create`."""
import pathlib
import re

PERMISSIONS = [
    "RECEIVE_BOOT_COMPLETED",
    "WAKE_LOCK",
    "VIBRATE",
    "USE_FULL_SCREEN_INTENT",
    "FOREGROUND_SERVICE",
    "ACCESS_NOTIFICATION_POLICY",
    "POST_NOTIFICATIONS",
    "READ_EXTERNAL_STORAGE",
    "FOREGROUND_SERVICE_MEDIA_PLAYBACK",
    "USE_EXACT_ALARM",
    "SCHEDULE_EXACT_ALARM",
]

# 1) Permissions + app name in the manifest.
manifest = pathlib.Path("android/app/src/main/AndroidManifest.xml")
text = manifest.read_text()
lines = "\n".join(
    f'    <uses-permission android:name="android.permission.{p}"/>'
    for p in PERMISSIONS
)
text = re.sub(r"(<manifest[^>]*>)", lambda m: m.group(1) + "\n" + lines, text, count=1)
text = text.replace('android:label="scheduler_app"', 'android:label="Scheduler"')
manifest.write_text(text)
print("Manifest patched.")

# 2) The alarm plugin needs Android 6.0 (API 23) or newer.
patched = False
for name in ("build.gradle.kts", "build.gradle"):
    path = pathlib.Path("android/app") / name
    if not path.exists():
        continue
    gradle = path.read_text()
    if "flutter.minSdkVersion" in gradle:
        path.write_text(
            gradle.replace("flutter.minSdkVersion", "Math.max(23, flutter.minSdkVersion)")
        )
        print(f"minSdk raised to at least 23 in {path}.")
        patched = True
    else:
        print(f"WARNING: no flutter.minSdkVersion found in {path}. File content:")
        print(gradle)
if not patched:
    print("WARNING: minSdk was not patched; the build may complain about it.")

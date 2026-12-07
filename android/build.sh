#!/usr/bin/env bash
set -euo pipefail
# Requires Android SDK platform 35, build-tools 35.0.0 and JDK 17+.
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"; test -n "$SDK" || { echo 'Set ANDROID_HOME to the Android SDK'; exit 1; }
ROOT="$(cd "$(dirname "$0")" && pwd)"; APP="$ROOT/app/src/main"; OUT="$ROOT/.build"; BT="$SDK/build-tools/35.0.0"; JAR="$SDK/platforms/android-35/android.jar"
APP_ID="${RITM_APPLICATION_ID:-kz.ritm.app}"; APP_LABEL="${RITM_APPLICATION_LABEL:-Ritm}"
[[ "$APP_ID" =~ ^[A-Za-z][A-Za-z0-9_.]*$ ]] || { echo 'Invalid RITM_APPLICATION_ID'; exit 1; }
mkdir -p "$OUT/gen" "$OUT/classes" "$OUT/dex" "$APP/assets"; cp "$ROOT/../ritm/index.html" "$APP/assets/index.html"
# Full component names let a side-by-side test package keep the existing Java namespace.
sed \
  -e "s/package=\"kz\\.ritm\\.app\"/package=\"$APP_ID\"/" \
  -e "s/android:label=\"Ritm\"/android:label=\"$APP_LABEL\"/" \
  -e 's/android:name="\.MainActivity"/android:name="kz.ritm.app.MainActivity"/' \
  -e 's/android:name="\.UpdateFiles"/android:name="kz.ritm.app.UpdateFiles"/' \
  -e 's/android:name="\.AlarmReceiver"/android:name="kz.ritm.app.AlarmReceiver"/' \
  -e 's/android:name="\.RebootReceiver"/android:name="kz.ritm.app.RebootReceiver"/' \
  -e "s/android:authorities=\"kz\\.ritm\\.app\\.updates\"/android:authorities=\"$APP_ID.updates\"/" \
  "$APP/AndroidManifest.xml" > "$OUT/AndroidManifest.xml"
"$BT/aapt" package -f -m -M "$OUT/AndroidManifest.xml" -S "$APP/res" -A "$APP/assets" -I "$JAR" -J "$OUT/gen" --min-sdk-version 26 --target-sdk-version 35 -F "$OUT/unsigned.apk"
find "$APP/java" "$OUT/gen" -name '*.java' > "$OUT/sources.txt"
javac -source 8 -target 8 -encoding UTF-8 -classpath "$JAR" -d "$OUT/classes" @"$OUT/sources.txt"
find "$OUT/classes" -name '*.class' > "$OUT/classes.txt"
"$BT/d8" --min-api 26 --lib "$JAR" --output "$OUT/dex" @"$OUT/classes.txt"
(cd "$OUT/dex" && "$BT/aapt" add "$OUT/unsigned.apk" classes.dex)
"$BT/zipalign" -f 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"
if [ ! -f "$ROOT/debug.keystore" ]; then keytool -genkeypair -keystore "$ROOT/debug.keystore" -storepass android -alias androiddebugkey -keypass android -dname 'CN=Ritm Development,O=Local Build,C=KZ' -keyalg RSA -keysize 2048 -validity 3650 >/dev/null 2>&1; fi
"$BT/apksigner" sign --ks "$ROOT/debug.keystore" --ks-pass pass:android --key-pass pass:android --out "$ROOT/ritm-debug.apk" "$OUT/aligned.apk"
"$BT/apksigner" verify "$ROOT/ritm-debug.apk"; echo "Built: $ROOT/ritm-debug.apk"

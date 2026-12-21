#!/usr/bin/env bash
# Builds MemeNakalStar.apk without Gradle: aapt2 -> javac -> d8 -> zipalign -> apksigner.
# Needs ANDROID_HOME (default /opt/android-sdk) with platforms;android-34 and build-tools;34.0.0.
set -euo pipefail
cd "$(dirname "$0")"
SDK="${ANDROID_HOME:-/opt/android-sdk}"
BT="$SDK/build-tools/35.0.0"
JAR="$SDK/platforms/android-34/android.jar"
OUT=build
rm -rf "$OUT" && mkdir -p "$OUT"/{res,gen,classes,dex}

"$BT/aapt2" compile --dir res -o "$OUT/res/compiled.zip"
"$BT/aapt2" link -o "$OUT/base.apk" -I "$JAR" --manifest AndroidManifest.xml \
  --java "$OUT/gen" -A assets "$OUT/res/compiled.zip" --min-sdk-version 24 --target-sdk-version 34

javac -source 8 -target 8 -nowarn -encoding UTF-8 -classpath "$JAR" -d "$OUT/classes" \
  $(find src "$OUT/gen" -name '*.java') 2>&1 | grep -v "bootstrap classpath\|obsolete\|To suppress" || true
"$BT/d8" --release --min-api 24 --lib "$JAR" --output "$OUT/dex" $(find "$OUT/classes" -name '*.class')

cp "$OUT/base.apk" "$OUT/unsigned.apk"
(cd "$OUT/dex" && zip -q -j ../unsigned.apk classes.dex)
"$BT/zipalign" -f -p 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"

KS="${KEYSTORE:-release.keystore}"
if [ ! -f "$KS" ]; then
  keytool -genkeypair -keystore "$KS" -alias memenakal -keyalg RSA -keysize 2048 -validity 10000 \
    -storepass memenakal -keypass memenakal -dname "CN=Meme Nakal Star" >/dev/null 2>&1
fi
"$BT/apksigner" sign --ks "$KS" --ks-pass pass:memenakal --key-pass pass:memenakal \
  --out MemeNakalStar.apk "$OUT/aligned.apk"
"$BT/apksigner" verify MemeNakalStar.apk && echo "Built: $(pwd)/MemeNakalStar.apk ($(du -h MemeNakalStar.apk | cut -f1))"

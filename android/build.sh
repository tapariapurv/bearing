#!/bin/bash
# Builds build/Bearing.apk with just the Android SDK command line tools and a JDK. No Gradle.
# The signing key lives in signing.local (not in git). Keep it: Android only installs updates signed with the same key.
set -euo pipefail
cd "$(dirname "$0")"
V=$(sed -n 's/^V=//p' ../build.sh); CODE=$(echo "$V" | awk -F. '{print $1*10000+$2*100+$3}')
SDK=${ANDROID_HOME:-$HOME/Library/Android/sdk}
export JAVA_HOME=${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}; export PATH="$JAVA_HOME/bin:$PATH"
BT=$(ls -d "$SDK"/build-tools/* | sort -V | tail -1); JAR=$(ls -d "$SDK"/platforms/*/android.jar | sort -V | tail -1)
rm -rf build; mkdir -p build/gen build/classes signing.local; chmod 700 signing.local
if [ ! -f signing.local/key.jks ]; then
  (umask 077; openssl rand -hex 24 > signing.local/pass)
  keytool -genkeypair -keystore signing.local/key.jks -alias bearing -keyalg RSA -keysize 4096 -validity 10000 -storepass:file signing.local/pass -keypass:file signing.local/pass -dname "CN=Bearing" 2>/dev/null
fi
"$BT/aapt2" compile --dir res -o build/res.zip
"$BT/aapt2" link build/res.zip -I "$JAR" --manifest AndroidManifest.xml --java build/gen --min-sdk-version 26 --target-sdk-version 36 --version-name "$V" --version-code "$CODE" -o build/base.apk
javac -nowarn --release 17 -cp "$JAR" -d build/classes src/*.java $(find build/gen -name '*.java') 2>&1 | grep -v '^Note' || true
"$BT/d8" --release --min-api 26 --lib "$JAR" --output build $(find build/classes -name '*.class')
(cd build && zip -qj base.apk classes.dex)
"$BT/zipalign" -f 4 build/base.apk build/aligned.apk
"$BT/apksigner" sign --ks signing.local/key.jks --ks-pass file:signing.local/pass --out build/Bearing.apk build/aligned.apk
"$BT/apksigner" verify build/Bearing.apk && echo "build/Bearing.apk $V"

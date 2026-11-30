#!/usr/bin/env bash
# Build installable Guise APKs from this source tree.
#
#   ./tools/build-apk.sh              # debug APK (installable immediately)
#   ./tools/build-apk.sh release      # release APK (R8) + zipalign + sign
#   ./tools/build-apk.sh both
#
# Requirements: JDK 17+ and an Android SDK with platform 37 / build-tools 37.0.0
# (ANDROID_HOME or ANDROID_SDK_ROOT, or a local.properties file).
#
# Signing (release only), any of:
#   GUISE_KEYSTORE=/path/to.jks GUISE_KEYSTORE_PASSWORD=... GUISE_KEY_ALIAS=... [GUISE_KEY_PASSWORD=...]
#   -> otherwise a throw-away key is generated in build/ci-signing/.
set -euo pipefail

variant="${1:-debug}"
case "$variant" in
  debug|release|both) ;;
  *) echo "usage: $0 [debug|release|both]" >&2; exit 2 ;;
esac

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

if ! command -v java >/dev/null 2>&1; then
  echo "error: no 'java' on PATH. Install JDK 17+ (e.g. Temurin 17) and retry." >&2
  exit 1
fi
java_major="$(java -version 2>&1 | sed -n 's/.*version "\([0-9]*\).*/\1/p' | head -1)"
if [[ -n "$java_major" && "$java_major" -lt 17 ]]; then
  echo "error: JDK 17+ required, found Java $java_major." >&2
  exit 1
fi

sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [[ -z "$sdk" && -f local.properties ]]; then
  sdk="$(sed -n 's/^sdk.dir=//p' local.properties | tr -d '\r')"
fi
if [[ -z "$sdk" || ! -d "$sdk" ]]; then
  echo "error: Android SDK not found. Set ANDROID_HOME (needs platforms;android-37 and build-tools;37.0.0)." >&2
  exit 1
fi
export ANDROID_HOME="$sdk" ANDROID_SDK_ROOT="$sdk"

version_name="$(sed -n 's/^versionName=//p' app/version.properties | tr -d '\r')"
version_code="$(sed -n 's/^versionCode=//p' app/version.properties | tr -d '\r')"
echo "==> Guise $version_name (versionCode $version_code), variant: $variant"

gradle_tasks=()
if [[ "$variant" == "debug" || "$variant" == "both" ]]; then
  gradle_tasks+=(":app:assembleDebug")
fi
if [[ "$variant" == "release" || "$variant" == "both" ]]; then
  gradle_tasks+=(":app:assembleRelease")
fi

./gradlew --no-daemon "${gradle_tasks[@]}"

mkdir -p dist

if [[ "$variant" == "debug" || "$variant" == "both" ]]; then
  cp app/build/outputs/apk/debug/app-debug.apk "dist/Guise-${version_name}-debug.apk"
  echo "==> dist/Guise-${version_name}-debug.apk (signed with the Android debug key)"
fi

if [[ "$variant" == "release" || "$variant" == "both" ]]; then
  build_tools="$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)"
  unsigned="app/build/outputs/apk/release/app-release-unsigned.apk"
  [[ -s "$unsigned" ]] || { echo "error: $unsigned missing" >&2; exit 1; }

  keystore="${GUISE_KEYSTORE:-build/ci-signing/guise-ci.jks}"
  store_pass="${GUISE_KEYSTORE_PASSWORD:-guise-ci}"
  alias="${GUISE_KEY_ALIAS:-guise}"
  key_pass="${GUISE_KEY_PASSWORD:-$store_pass}"
  suffix=signed

  if [[ ! -f "$keystore" ]]; then
    if [[ -n "${GUISE_KEYSTORE:-}" ]]; then
      echo "error: GUISE_KEYSTORE points to a missing file: $keystore" >&2
      exit 1
    fi
    echo "==> No keystore supplied; generating a throw-away one at $keystore"
    mkdir -p "$(dirname "$keystore")"
    keytool -genkeypair -v -keystore "$keystore" -storetype PKCS12 \
      -alias "$alias" -keyalg RSA -keysize 2048 -validity 10000 \
      -storepass "$store_pass" -keypass "$key_pass" \
      -dname "CN=Guise Reborn Local, OU=Local, O=Guise, C=CN" >/dev/null
    suffix=unsigned-ci
  fi

  out="dist/Guise-${version_name}-release-${suffix}.apk"
  "${build_tools}/zipalign" -p -f 4 "$unsigned" dist/.aligned.apk
  "${build_tools}/apksigner" sign \
    --ks "$keystore" --ks-pass "pass:$store_pass" \
    --ks-key-alias "$alias" --key-pass "pass:$key_pass" \
    --min-sdk-version 29 \
    --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true \
    --out "$out" dist/.aligned.apk
  rm -f dist/.aligned.apk
  "${build_tools}/apksigner" verify --print-certs "$out"
  echo "==> $out"
fi

echo
ls -l dist/*.apk
sha256sum dist/*.apk

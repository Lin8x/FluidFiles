#!/usr/bin/env bash
# One-time setup so the Release workflow signs the Android app.
#
#   bash scripts/android-setup.sh
#
# 1. Makes the FluidTransfer Android signing key if you don't have it yet (a PKCS12
#    keystore, valid for 30 years) in ~/Lin8x-signing-backup/fluidtransfer/android.keystore.
#    Keep that file: every update of the app must be signed with the same key, or phones
#    refuse to install it over the old one.
# 2. Stores the keystore and its password as the repository's ANDROID_KEYSTORE (base64) and
#    ANDROID_KEYSTORE_PASSWORD Actions secrets.
#
# The password is the release signing passphrase, from LIN8X_SIGNING_PASSPHRASE or
# ~/.config/lin8x/signing-passphrase; it only goes to keytool and gh through the environment
# and stdin. Needs keytool (any Java 11 or newer) and gh (signed in). Safe to run again.
set -euo pipefail

repo=${FT_REPO:-Lin8x/FluidTransfer}
pass_file="$HOME/.config/lin8x/signing-passphrase"
backup="$HOME/Lin8x-signing-backup/fluidtransfer"
ks="$backup/android.keystore"

for t in keytool gh base64; do
  command -v "$t" > /dev/null || { echo "Please install $t first." >&2; exit 1; }
done
if [[ -z "${LIN8X_SIGNING_PASSPHRASE:-}" && ! -r "$pass_file" ]]; then
  echo "No signing passphrase found. Put it in $pass_file (chmod 600) or set LIN8X_SIGNING_PASSPHRASE." >&2
  exit 1
fi
FT_KS_PASS=${LIN8X_SIGNING_PASSPHRASE:-$(head -n 1 "$pass_file")}
export FT_KS_PASS

mkdir -p "$backup"
chmod 700 "$backup"
if [[ ! -f "$ks" ]]; then
  echo "Making the FluidTransfer Android signing key…"
  keytool -genkeypair -keystore "$ks" -storetype PKCS12 -alias fluidtransfer \
    -keyalg RSA -keysize 4096 -validity 10950 \
    -dname "CN=FluidTransfer, O=Lin8x" -storepass:env FT_KS_PASS -noprompt
  chmod 600 "$ks"
fi
keytool -list -keystore "$ks" -storepass:env FT_KS_PASS -alias fluidtransfer > /dev/null
echo "Android signing key in $ks"
keytool -list -v -keystore "$ks" -storepass:env FT_KS_PASS -alias fluidtransfer | grep -E 'SHA256:' || true

base64 < "$ks" | tr -d '\n' | gh secret set ANDROID_KEYSTORE -R "$repo"
printf '%s' "$FT_KS_PASS" | gh secret set ANDROID_KEYSTORE_PASSWORD -R "$repo"
echo "Android signing secrets saved. Every v* tag now includes the signed Android app."

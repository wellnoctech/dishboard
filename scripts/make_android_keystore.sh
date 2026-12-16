#!/usr/bin/env bash
# Creates the Android upload keystore for DishBoard Waiter, OUTSIDE the repo.
# You type the password; nothing is printed or committed. Run it yourself:
#   bash scripts/make_android_keystore.sh
set -euo pipefail

dir="$HOME/dishboard-keys"
jks="$dir/upload.jks"
mkdir -p "$dir"
chmod 700 "$dir"

if [ -f "$jks" ]; then
  echo "A keystore already exists at $jks - not overwriting it."; exit 1
fi

read -r -s -p "Choose a keystore password (min 6 chars): " pw; echo
read -r -s -p "Repeat it: " pw2; echo
[ "$pw" = "$pw2" ] || { echo "Passwords differ."; exit 1; }

keytool -genkeypair -v -keystore "$jks" -storetype JKS -storepass "$pw" -keypass "$pw" \
  -alias upload -keyalg RSA -keysize 2048 -validity 10000 \
  -dname "CN=DishBoard, O=DishBoard, C=IN"
chmod 600 "$jks"

cat <<MSG

Keystore created: $jks
BACK THIS FILE AND THE PASSWORD UP (password manager + a USB stick). If it is
lost you cannot update the app on the Play Store under the same key.

Add these 4 secrets at GitHub > dishboard > Settings > Secrets and variables > Actions:
  ANDROID_KEYSTORE_B64       the text copied to your clipboard next
  ANDROID_KEYSTORE_PASSWORD  the password you just typed
  ANDROID_KEY_ALIAS          upload
  ANDROID_KEY_PASSWORD       the same password
MSG

if command -v pbcopy >/dev/null; then
  base64 -i "$jks" | tr -d '\n' | pbcopy
  echo "(The base64 of the keystore is on your clipboard now: paste it as ANDROID_KEYSTORE_B64.)"
else
  echo "Get the value with: base64 -w0 $jks"
fi

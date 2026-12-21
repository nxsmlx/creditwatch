#!/usr/bin/env bash
# Creates the CREDITWATCH release signing key. Run it ONCE, then keep the
# keystore and its password safe forever: every future update must be signed
# with this same key, or Android refuses to install it over the old app.
#
# Needs `keytool` (any JDK 17+: Android Studio, `apt install openjdk-17-jdk`,
# or on a phone with Termux: `pkg install openjdk-17`).
#
# Usage: scripts/create_release_keystore.sh [output-dir]
#   output-dir defaults to ./android when it exists, otherwise the current dir.
#
# Writes:
#   creditwatch-release.jks      the key (gitignored, never commit it)
#   key.properties               passwords for local builds (gitignored)
#   github-secrets.txt           the 4 values to paste into GitHub secrets
# If the GitHub CLI (`gh`) is installed and logged in, it can also set the
# repository secrets for you.
set -euo pipefail
umask 077

out="${1:-}"
if [ -z "$out" ]; then
  if [ -d android ]; then out=android; else out=.; fi
fi
mkdir -p "$out"
jks="$out/creditwatch-release.jks"
props="$out/key.properties"
secrets="$out/github-secrets.txt"
alias="creditwatch"

if ! command -v keytool >/dev/null 2>&1; then
  echo "keytool not found. Install a JDK first (e.g. 'pkg install openjdk-17' in Termux)." >&2
  exit 1
fi
if [ -e "$jks" ]; then
  echo "$jks already exists. Refusing to overwrite an existing release key." >&2
  exit 1
fi

# 32 random alphanumeric characters.
password="$(head -c 512 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9' | cut -c1-32)"
if [ "${#password}" -ne 32 ]; then
  echo "Failed to generate a 32-character password." >&2
  exit 1
fi

keytool -genkeypair \
  -keystore "$jks" -storetype PKCS12 \
  -alias "$alias" -keyalg RSA -keysize 4096 -validity 10000 \
  -storepass "$password" -keypass "$password" \
  -dname "CN=CREDITWATCH" >/dev/null

cat >"$props" <<EOF
storeFile=$(basename "$jks")
storePassword=$password
keyAlias=$alias
keyPassword=$password
EOF

keystore_b64="$(base64 <"$jks" | tr -d '\n')"
cat >"$secrets" <<EOF
GitHub → repository → Settings → Secrets and variables → Actions → New repository secret

CREDITWATCH_KEYSTORE_BASE64
$keystore_b64

CREDITWATCH_KEYSTORE_PASSWORD
$password

CREDITWATCH_KEY_ALIAS
$alias

CREDITWATCH_KEY_PASSWORD
$password
EOF

fingerprint="$(keytool -list -v -keystore "$jks" -storepass "$password" -alias "$alias" |
  awk -F': ' '/SHA256:/ {print $2; exit}')"

echo "Created:"
echo "  $jks"
echo "  $props"
echo "  $secrets"
echo "Certificate SHA-256: $fingerprint"

if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  printf 'Set the 4 secrets on the GitHub repository now with gh? [y/N] '
  read -r answer
  if [ "$answer" = "y" ] || [ "$answer" = "Y" ]; then
    printf '%s' "$keystore_b64" | gh secret set CREDITWATCH_KEYSTORE_BASE64
    printf '%s' "$password" | gh secret set CREDITWATCH_KEYSTORE_PASSWORD
    printf '%s' "$alias" | gh secret set CREDITWATCH_KEY_ALIAS
    printf '%s' "$password" | gh secret set CREDITWATCH_KEY_PASSWORD
    echo "Secrets set."
  fi
fi

cat <<EOF

IMPORTANT
- Back up $jks and $props now (password manager or private cloud
  folder). If they are lost, no future update can install over this app.
- Never commit them or paste them in a chat. Both are gitignored.
- Delete $secrets once the GitHub secrets are saved.
EOF

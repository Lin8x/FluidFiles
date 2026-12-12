#!/usr/bin/env bash
# One-time setup so GitHub signs and publishes releases by itself.
#
#   bash scripts/release-setup.sh            # set up
#   bash scripts/release-setup.sh v0.1.0     # set up, then finish that release
#
# 1. Makes the FluidTransfer release signing key if you don't have it yet (GnuPG, Ed25519)
#    and backs it up to ~/Lin8x-signing-backup/fluidtransfer/.
# 2. Commits and pushes its public half as docs/release-signing-key.asc, which is what
#    downloads are checked against.
# 3. Stores the key (still locked by its passphrase) and the passphrase as the repository's
#    RELEASE_SIGNING_KEY and RELEASE_SIGNING_PASSPHRASE Actions secrets.
# 4. With a tag, runs the Release workflow for it, which signs and publishes it.
#
# The passphrase comes from LIN8X_SIGNING_PASSPHRASE or ~/.config/lin8x/signing-passphrase
# and only ever goes to gpg and gh on stdin or a file descriptor.
# Needs gpg, git and gh (signed in). Safe to run again.
set -euo pipefail

tag=${1:-}
repo=${FT_REPO:-Lin8x/FluidTransfer}
uid="FluidTransfer release signing <lin8x.github@gmail.com>"
pass_file="$HOME/.config/lin8x/signing-passphrase"
backup="$HOME/Lin8x-signing-backup/fluidtransfer"
root=$(cd "$(dirname "$0")/.." && pwd)
pub="$root/docs/release-signing-key.asc"

for t in gpg gh git; do
  command -v "$t" > /dev/null || { echo "Please install $t first." >&2; exit 1; }
done
if [[ -z "${LIN8X_SIGNING_PASSPHRASE:-}" && ! -r "$pass_file" ]]; then
  echo "No signing passphrase found. Put it in $pass_file (chmod 600) or set LIN8X_SIGNING_PASSPHRASE." >&2
  exit 1
fi

# printf is a shell builtin, so the passphrase never shows in a process list.
pass() {
  if [[ -n "${LIN8X_SIGNING_PASSPHRASE:-}" ]]; then printf '%s\n' "$LIN8X_SIGNING_PASSPHRASE"; else cat "$pass_file"; fi
}
gpgp() { gpg --batch --pinentry-mode loopback --passphrase-fd 3 "$@" 3< <(pass); }

# 1. The key.
if ! gpg --list-secret-keys "=$uid" > /dev/null 2>&1; then
  echo "Making the FluidTransfer release signing key…"
  gpgp --quick-gen-key "$uid" ed25519 sign never
fi
fpr=$(gpg --with-colons --list-secret-keys "=$uid" | awk -F: '/^fpr:/{print $10; exit}')
mkdir -p "$backup"
chmod 700 "$backup"
gpgp --armor --export-secret-keys "$fpr" > "$backup/release-signing-secret.asc"
gpg --armor --export "$fpr" > "$backup/release-signing-public.asc"
chmod 600 "$backup"/*.asc
echo "Key $fpr, backed up to $backup"

# 2. The public key in the repository.
cd "$root"
git pull --ff-only -q origin main
if [[ ! -f "$pub" ]] || ! gpg --armor --export "$fpr" | diff -q - "$pub" > /dev/null; then
  gpg --armor --export "$fpr" > "$pub"
  git add docs/release-signing-key.asc
  git commit -m "Add the release signing key" docs/release-signing-key.asc
  git push origin HEAD
fi

# 3. The secrets (read by gh from stdin).
gpgp --armor --export-secret-keys "$fpr" | gh secret set RELEASE_SIGNING_KEY -R "$repo"
pass | head -n 1 | gh secret set RELEASE_SIGNING_PASSPHRASE -R "$repo"
echo "Signing secrets saved. Every v* tag now releases, signs and publishes by itself."

# 4. Finish a release.
if [[ -n "$tag" ]]; then
  gh workflow run release.yml -R "$repo" -f tag="$tag"
  echo "Releasing $tag: https://github.com/$repo/actions/workflows/release.yml"
fi

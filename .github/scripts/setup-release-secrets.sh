#!/usr/bin/env bash
# One-time Maven Central release setup (docs/releasing.md): makes a signing key, publishes its public half,
# and stores the four repository secrets the release workflow needs. Run it yourself in a terminal: it asks for
# the key's password and for the Maven Central user token, and no value is printed or written to disk.
set -euo pipefail
repo="rizwan92/tanstack-query-native"

command -v gh >/dev/null || { echo "Install the GitHub CLI first: brew install gh"; exit 1; }
command -v gpg >/dev/null || { echo "Installing gnupg…"; brew install gnupg; }

if [ "$(gh api "repos/$repo" --jq .permissions.admin 2>/dev/null)" != "true" ]; then
  echo "The GitHub CLI account ($(gh api user --jq .login 2>/dev/null || echo none)) can't set secrets on $repo."
  echo "Sign in as the repo owner, then run this again:  gh auth login   (or: gh auth switch -u rizwan92)"
  exit 1
fi

name="tanstack-query-native release signing"
read -r -p "Email for the signing key (shown on the public key): " email
echo "gpg will now ask for a password for the new key. Keep it in your password manager."
gpg --quick-generate-key "$name <$email>" rsa4096 sign 0
fpr=$(gpg --list-secret-keys --with-colons "$email" | awk -F: '/^fpr/ {print $10; exit}')
[ -n "$fpr" ] || { echo "Could not find the new key."; exit 1; }

echo "Publishing the public key (Maven Central checks signatures against it)…"
gpg --keyserver keyserver.ubuntu.com --send-keys "$fpr"

echo "Storing SIGNING_KEY (gpg asks for the key password again)…"
gpg --export-secret-keys --armor "$fpr" | gh secret set SIGNING_KEY --repo "$repo"
echo "Type the same key password for SIGNING_KEY_PASSWORD:"
gh secret set SIGNING_KEY_PASSWORD --repo "$repo"

echo "From central.sonatype.com → Account → Generate User Token:"
echo "Paste the token USERNAME:"
gh secret set MAVEN_CENTRAL_USERNAME --repo "$repo"
echo "Paste the token PASSWORD:"
gh secret set MAVEN_CENTRAL_PASSWORD --repo "$repo"

gh secret list --repo "$repo"
echo
echo "Done. Back up the key: gpg --export-secret-keys --armor $fpr  (into your password manager)."
echo "Next release: push a new version (docs/releasing.md), or run Actions → Release → Run workflow."

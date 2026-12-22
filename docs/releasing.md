# Releasing (maintainers)

A release is one push to `main` that changes the version. Everything else is automatic.

## Every release

1. Set the new version in `kotlin/gradle.properties` (`version=0.1.0-alpha04`). Use [Semantic Versioning](https://semver.org):
   `0.x` until the API is stable; a `-alphaNN` / `-betaNN` suffix marks a pre-release. The GitHub Release is still a
   normal release marked latest, so the repository page shows it.
2. Add a `## 0.1.0-alpha04` section at the top of `CHANGELOG.md` saying what changed.
3. Push both in the same push to `main`.

The [release workflow](../.github/workflows/release.yml) then:

1. Checks the version is new (no tag `v<version>` yet) and has a CHANGELOG section. Otherwise it stops.
2. Runs the same tests as CI (Kotlin on Linux, Swift on macOS).
3. Publishes `query-core` and `query-compose` to Maven Central, signed, and releases them there.
   They show up for users within about 30 minutes.
4. Tags the commit `v<version>`. Swift Package Manager installs from this tag, so the Swift release is this step.
5. Creates the GitHub Release with the CHANGELOG section and the built files attached.

A push that does not change the version only runs CI. You can also run the release by hand: **Actions → Release →
Run workflow** (useful after adding the secrets below).

## One-time setup

Needed once, before the first release. Takes about 15 minutes.

**Quick way:** after step 1 below, run `.github/scripts/setup-release-secrets.sh` in a terminal. It does steps 2 and 3:
makes the key (asking you for its password), publishes the public key and stores the four secrets (asking you to
paste the token). The GitHub CLI must be signed in as the repo owner.

### 1. Maven Central account

1. Open [central.sonatype.com](https://central.sonatype.com) and **sign in with GitHub** as `rizwan92`.
2. Open **Namespaces**. `io.github.rizwan92` is listed as verified (GitHub sign-in proves it). If it is not,
   follow the page's steps (it asks for a temporary public repo with a given name).
3. Open **Account → Generate User Token**. Keep the token's username and password for step 3.

### 2. Signing key

Maven Central only accepts signed files. On your Mac:

```bash
brew install gnupg
gpg --quick-generate-key "tanstack-query-native <you@example.com>" rsa4096 sign 0
gpg --list-secret-keys --keyid-format short        # note the key id after "rsa4096/"
gpg --keyserver keyserver.ubuntu.com --send-keys KEY_ID   # Central checks the public key here
gpg --export-secret-keys --armor KEY_ID > signing-key.asc
```

`gpg` asks for a password for the key; keep it for step 3. Delete `signing-key.asc` after step 3, and back up
the key (for example `gpg --export-secret-keys --armor KEY_ID` into your password manager). Losing it means
making a new key; users are not affected.

### 3. Repository secrets

GitHub → the repo → **Settings → Secrets and variables → Actions → New repository secret**:

| Secret | Value |
|---|---|
| `MAVEN_CENTRAL_USERNAME` | User token username (step 1) |
| `MAVEN_CENTRAL_PASSWORD` | User token password (step 1) |
| `SIGNING_KEY` | The whole content of `signing-key.asc` |
| `SIGNING_KEY_PASSWORD` | The key's password (step 2). Leave it out if the key has no password. |

Or from the terminal, in the repo folder:

```bash
gh secret set MAVEN_CENTRAL_USERNAME
gh secret set MAVEN_CENTRAL_PASSWORD
gh secret set SIGNING_KEY < signing-key.asc
gh secret set SIGNING_KEY_PASSWORD
```

If a secret is missing, the release stops with "Maven Central secrets are missing" and nothing is published.

## If a release fails

- **Tests failed:** fix on `main` and push again; the version is still unreleased, so the next push retries.
- **Maven Central refused the upload** (the log shows Central's reason, often a missing signature or POM field):
  fix it and push again with the same version. Nothing was released.
- **Published to Maven Central but the GitHub Release step failed:** Central releases can't be replaced, so
  don't reuse the version. Create the tag and release by hand
  (`gh release create v<version> --target <commit> --notes-file …`) or bump to the next version.

## Check a release locally

```bash
cd kotlin && ./gradlew publishToMavenLocal   # no key needed: files go to ~/.m2 unsigned
```

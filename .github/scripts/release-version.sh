#!/usr/bin/env bash
# Reads the version from kotlin/gradle.properties and decides whether release.yml should ship it:
# yes when no tag v<version> exists. Fails when a new version has no CHANGELOG.md section.
set -euo pipefail
version=$(grep -E '^version=' kotlin/gradle.properties | cut -d= -f2 | tr -d '[:space:]')
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]]; then
  echo "::error::version '$version' in kotlin/gradle.properties is not semantic (1.2.3 or 1.2.3-alpha01)"; exit 1
fi
if [[ "$version" == *SNAPSHOT* ]]; then
  echo "SNAPSHOT version: nothing to release"; release=false
elif git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then
  echo "v$version is already released"; release=false
else
  grep -qE "^## $version\$" CHANGELOG.md || { echo "::error::CHANGELOG.md has no '## $version' section"; exit 1; }
  echo "Releasing v$version"; release=true
fi
echo "version=$version" >> "$GITHUB_OUTPUT"
echo "release=$release" >> "$GITHUB_OUTPUT"

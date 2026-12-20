#!/usr/bin/env bash
# Prints the CHANGELOG.md section for one version (without its heading), then the install lines.
set -euo pipefail
version="$1"
awk -v v="## $version" '$0 == v {on=1; next} /^## / {on=0} on' CHANGELOG.md
cat <<NOTES

---
**Android / JVM** (Maven Central; it can take up to 30 minutes to appear after release):
\`implementation("io.github.rizwan92.querynative:query-compose:$version")\`

**iOS / macOS** (Swift Package Manager): \`https://github.com/rizwan92/tanstack-query-native\`, exact version \`$version\`
NOTES

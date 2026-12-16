#!/usr/bin/env bash
# Preferred Node scanner: license-checker-rseidelsohn.
#
# The legacy render test installs license-checker@25.0.1 only. This one
# installs the fork the driver looks for first, then plants a failing
# license-checker beside it. Generation must succeed, and the stub must
# not have been invoked.
#
# Skips cleanly (exit 0 with a stderr note) if npm is missing or the
# install cannot fetch the pinned fork.
#
# Local invocation:
#   tools/starters/acknowledgements/tests/node-driver-fork.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
GENERATOR="$SCRIPT_DIR/../generate-acknowledgements.sh"

if ! command -v npm >/dev/null 2>&1; then
  echo "skip: npm not installed; CI installs Node before running this test" >&2
  exit 0
fi

if [ ! -x "$GENERATOR" ]; then
  echo "error: generator script not found or not executable at $GENERATOR" >&2
  exit 1
fi

fixture_root="$(mktemp -d)"
trap 'rm -rf "$fixture_root"' EXIT

project="$fixture_root/project"
mkdir -p "$project/packages/fake-a" "$project/packages/fake-b"

cat >"$project/packages/fake-a/package.json" <<'EOF'
{
  "name": "fake-a",
  "version": "1.0.0",
  "license": "MIT",
  "main": "index.js"
}
EOF
echo 'module.exports = "fake-a";' >"$project/packages/fake-a/index.js"

cat >"$project/packages/fake-b/package.json" <<'EOF'
{
  "name": "fake-b",
  "version": "2.0.0",
  "license": "Apache-2.0",
  "main": "index.js"
}
EOF
echo 'module.exports = "fake-b";' >"$project/packages/fake-b/index.js"

cat >"$project/package.json" <<'EOF'
{
  "name": "attrib-node-fork-fixture",
  "version": "0.3.0",
  "private": false,
  "license": "MIT",
  "dependencies": {
    "fake-a": "file:./packages/fake-a",
    "fake-b": "file:./packages/fake-b"
  },
  "devDependencies": {
    "license-checker-rseidelsohn": "5.0.1"
  }
}
EOF

cat >"$project/licences.node-allow.txt" <<'EOF'
MIT;Apache-2.0
EOF

cat >"$project/attribution.toml" <<EOF
[project]
target_path   = "ACKNOWLEDGEMENTS.md"
fixit_command = "regenerate via the kit"

[[blocks]]
name             = "node"
ecosystem        = "node"
manifest_path    = "package.json"
node_allow_path  = "licences.node-allow.txt"
prod_only        = true
EOF

cat >"$project/ACKNOWLEDGEMENTS.md" <<'EOF'
# Acknowledgements

<!-- BEGIN AUTO-GENERATED node -->
<!-- END AUTO-GENERATED node -->
EOF

if ! ( cd "$project" && npm install --no-audit --no-fund --prefer-offline >/dev/null 2>&1 ); then
  echo "skip: npm install failed (likely no network for license-checker-rseidelsohn fetch)" >&2
  exit 0
fi

fork_bin="$project/node_modules/.bin/license-checker-rseidelsohn"
if [ ! -x "$fork_bin" ]; then
  echo "fail: license-checker-rseidelsohn was not installed at $fork_bin" >&2
  exit 1
fi

# A failing legacy binary sits where the driver looks second. If preference
# regresses, generation invokes this stub and the sentinel appears.
sentinel="$fixture_root/legacy-invoked"
cat >"$project/node_modules/.bin/license-checker" <<EOF
#!/bin/sh
printf '%s\n' "\$*" > "$sentinel"
exit 1
EOF
chmod +x "$project/node_modules/.bin/license-checker"

if ! ( cd "$project" && "$GENERATOR" --config attribution.toml ); then
  if [ -f "$sentinel" ]; then
    echo "fail: driver invoked license-checker instead of license-checker-rseidelsohn" >&2
    echo "  args: $(cat "$sentinel")" >&2
  else
    echo "fail: generator exited non-zero with the fork installed" >&2
  fi
  exit 1
fi

if [ -f "$sentinel" ]; then
  echo "fail: license-checker ran even though generation succeeded" >&2
  exit 1
fi

block_body="$(awk '/BEGIN AUTO-GENERATED node/,/END AUTO-GENERATED node/' \
              "$project/ACKNOWLEDGEMENTS.md")"
if ! printf '%s' "$block_body" | grep -qE 'fake-a.*1\.0\.0.*MIT'; then
  echo "fail: rendered block missing fake-a/1.0.0/MIT (body: $block_body)" >&2
  exit 1
fi
if ! printf '%s' "$block_body" | grep -qE 'fake-b.*2\.0\.0.*Apache-2\.0'; then
  echo "fail: rendered block missing fake-b/2.0.0/Apache-2.0 (body: $block_body)" >&2
  exit 1
fi
if printf '%s' "$block_body" | grep -q 'attrib-node-fork-fixture'; then
  echo "fail: consumer package was attributed to itself (body: $block_body)" >&2
  exit 1
fi

if ! ( cd "$project" && "$GENERATOR" --check --config attribution.toml ); then
  echo "fail: --check exited non-zero on the fork-generated target" >&2
  exit 1
fi

echo "ok: license-checker-rseidelsohn generated the block and license-checker was not called"

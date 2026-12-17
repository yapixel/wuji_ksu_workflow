#!/usr/bin/env bash
# Fetch Patch 11 + GKI r38 Patch 51 from yapixel/xxksu_susfs_patch at ONE
# pinned commit and verify both against patches/manifest.json at that same
# commit. Fail-closed: any resolution/download/hash problem exits non-zero.
# Manifest entries are located by id (not hardcoded paths), so an upstream
# path rename does not silently break or bypass verification.
#
# Usage: fetch_pinned_upstream_patches.sh <dest_dir> [commit]
#   commit omitted  -> resolve current main HEAD once (the pinning job).
#   commit given    -> fetch exactly that commit (build jobs); never main.
# Optional env: EXPECTED_PATCH11_SHA256 / EXPECTED_PATCH51_SHA256, when set,
# must also match the manifest hashes (build jobs pass the pinning job's
# outputs so every job provably uses the same locked patch set).
#
# Emits upstream_patch_commit / patch11_sha256 / patch51_sha256 /
# patch11_file / patch51_file to stdout and, when present, $GITHUB_OUTPUT;
# appends a record to $GITHUB_STEP_SUMMARY.
set -euo pipefail

DEST_DIR="${1:?usage: fetch_pinned_upstream_patches.sh <dest_dir> [commit]}"
COMMIT="${2:-}"
UPSTREAM_REPO="yapixel/xxksu_susfs_patch"
PATCH11_ID="xxksu-patch11"
PATCH51_ID="gki-android16-6.12-r38-patch51"

if [ -z "$COMMIT" ]; then
  COMMIT=$(git ls-remote "https://github.com/${UPSTREAM_REPO}.git" refs/heads/main | awk '{print $1}')
fi
if ! printf '%s' "$COMMIT" | grep -Eq '^[0-9a-f]{40}$'; then
  echo "::error::Could not resolve a valid ${UPSTREAM_REPO} commit (got: '${COMMIT}')"
  exit 1
fi

mkdir -p "$DEST_DIR"
RAW_BASE="https://raw.githubusercontent.com/${UPSTREAM_REPO}/${COMMIT}"

echo "📌 Pinned ${UPSTREAM_REPO} commit: ${COMMIT}"
curl -fsSL "${RAW_BASE}/patches/manifest.json" -o "${DEST_DIR}/manifest.json"

manifest_field() {
  jq -r --arg id "$1" --arg f "$2" \
    '.patches[] | select(.id == $id) | .[$f] // empty' "${DEST_DIR}/manifest.json"
}
PATCH11_PATH=$(manifest_field "$PATCH11_ID" relative_path)
PATCH11_SHA256=$(manifest_field "$PATCH11_ID" sha256)
PATCH51_PATH=$(manifest_field "$PATCH51_ID" relative_path)
PATCH51_SHA256=$(manifest_field "$PATCH51_ID" sha256)

for pair in "Patch 11:${PATCH11_PATH}:${PATCH11_SHA256}" "Patch 51:${PATCH51_PATH}:${PATCH51_SHA256}"; do
  name="${pair%%:*}"; rest="${pair#*:}"; path="${rest%%:*}"; sha="${rest#*:}"
  if [ -z "$path" ] || ! printf '%s' "$sha" | grep -Eq '^[0-9a-f]{64}$'; then
    echo "::error::manifest.json at ${COMMIT} has no valid entry for ${name}; refusing to use unverified patches"
    exit 1
  fi
done

if [ -n "${EXPECTED_PATCH11_SHA256:-}" ] && [ "$EXPECTED_PATCH11_SHA256" != "$PATCH11_SHA256" ]; then
  echo "::error::Patch 11 sha256 mismatch vs pinned job output (manifest: ${PATCH11_SHA256}, expected: ${EXPECTED_PATCH11_SHA256})"
  exit 1
fi
if [ -n "${EXPECTED_PATCH51_SHA256:-}" ] && [ "$EXPECTED_PATCH51_SHA256" != "$PATCH51_SHA256" ]; then
  echo "::error::Patch 51 sha256 mismatch vs pinned job output (manifest: ${PATCH51_SHA256}, expected: ${EXPECTED_PATCH51_SHA256})"
  exit 1
fi

PATCH11_FILE="${DEST_DIR}/$(basename "$PATCH11_PATH")"
PATCH51_FILE="${DEST_DIR}/$(basename "$PATCH51_PATH")"
curl -fsSL "${RAW_BASE}/${PATCH11_PATH}" -o "$PATCH11_FILE"
curl -fsSL "${RAW_BASE}/${PATCH51_PATH}" -o "$PATCH51_FILE"

echo "${PATCH11_SHA256}  ${PATCH11_FILE}" | sha256sum -c -
echo "${PATCH51_SHA256}  ${PATCH51_FILE}" | sha256sum -c -
echo "✅ Patch 11 + Patch 51 verified against manifest at ${COMMIT}"

{
  echo "upstream_patch_commit=${COMMIT}"
  echo "patch11_sha256=${PATCH11_SHA256}"
  echo "patch51_sha256=${PATCH51_SHA256}"
  echo "patch11_file=${PATCH11_FILE}"
  echo "patch51_file=${PATCH51_FILE}"
} | tee -a "${GITHUB_OUTPUT:-/dev/null}"

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "### 📌 Pinned upstream patches (\`${UPSTREAM_REPO}\`)"
    echo "- **Commit**: \`${COMMIT}\`"
    echo "- **Patch 11 sha256**: \`${PATCH11_SHA256}\`"
    echo "- **Patch 51 (GKI r38) sha256**: \`${PATCH51_SHA256}\`"
  } >> "$GITHUB_STEP_SUMMARY"
fi

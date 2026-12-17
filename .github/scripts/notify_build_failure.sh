#!/usr/bin/env bash
# Open or update a deduplicated GitHub issue for a failed build workflow.
# One open issue per workflow label: if an open issue with the exact title
# already exists, append a comment instead of creating a duplicate.
#
# Usage: notify_build_failure.sh <workflow-label>
# Env: GH_TOKEN (required unless NOTIFY_DRY_RUN=1), GITHUB_REPOSITORY,
#      GITHUB_SERVER_URL, GITHUB_RUN_ID, GITHUB_REF_NAME, GITHUB_SHA,
#      NEEDS_JSON (optional, ${{ toJson(needs) }} from the notify job).
set -euo pipefail

LABEL="${1:?usage: notify_build_failure.sh <workflow-label>}"
TITLE="🚨 CI build failure: ${LABEL}"
REPO="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
RUN_URL="${GITHUB_SERVER_URL:-https://github.com}/${REPO}/actions/runs/${GITHUB_RUN_ID:-unknown}"

BODY_FILE=$(mktemp)
trap 'rm -f "$BODY_FILE"' EXIT
{
  echo "Build workflow \`${LABEL}\` failed."
  echo ""
  echo "- **Run**: ${RUN_URL}"
  echo "- **Ref**: \`${GITHUB_REF_NAME:-unknown}\` @ \`${GITHUB_SHA:-unknown}\`"
  echo "- **Time (UTC)**: $(date -u +'%Y-%m-%d %H:%M:%S')"
  if [ -n "${NEEDS_JSON:-}" ]; then
    echo "- **Job results**:"
    printf '%s' "$NEEDS_JSON" | jq -r 'to_entries[] | "  - `\(.key)`: \(.value.result)"' || true
  fi
  echo ""
  echo "This issue is updated (not duplicated) on repeat failures of the same workflow. Close it once the build is green again."
} > "$BODY_FILE"

if [ "${NOTIFY_DRY_RUN:-}" = "1" ]; then
  echo "[dry-run] Would create or comment on issue titled: ${TITLE} (repo: ${REPO})"
  echo "[dry-run] Body:"
  cat "$BODY_FILE"
  exit 0
fi

: "${GH_TOKEN:?GH_TOKEN is required}"

EXISTING=$(gh issue list --repo "$REPO" --state open --limit 100 \
  --json number,title \
  --jq "[.[] | select(.title == \"${TITLE}\")] | .[0].number // empty")

if [ -n "$EXISTING" ]; then
  echo "Appending failure comment to existing issue #${EXISTING}"
  gh issue comment "$EXISTING" --repo "$REPO" --body-file "$BODY_FILE"
else
  echo "Creating new failure issue: ${TITLE}"
  gh issue create --repo "$REPO" --title "$TITLE" --body-file "$BODY_FILE"
fi

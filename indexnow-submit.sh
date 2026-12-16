#!/usr/bin/env bash
# IndexNow submission for Monoframe Studio (GitHub Pages project site).
#
# Option 2 (keyLocation): the key file lives at
#   https://se5139.github.io/monoframe-studio/<key>.txt
# instead of the host root (se5139.github.io/), because this is a project
# (sub-path) site. The key file's location scopes the key to /monoframe-studio/,
# which covers every URL in sitemap.xml.
#
# Usage:
#   ./indexnow-submit.sh            # POST all sitemap.xml URLs to api.indexnow.org
#   ./indexnow-submit.sh --dry-run  # print the JSON payload only (no request)
#   ./indexnow-submit.sh --bing     # also POST directly to Microsoft Bing
#   ./indexnow-submit.sh --naver    # also POST directly to Naver Search Advisor
#
# Run this only after the updated site (key file + pages) is deployed to GitHub Pages.
# HTTP 200 = received; 202 = received, key validation pending. Indexing itself is not
# guaranteed and is visible only in Bing Webmaster Tools / Naver Search Advisor.
# Reference: https://www.indexnow.org/documentation

set -euo pipefail

KEY="9B0j5PNdmSBAgy7RwyCK4aRpp9NYyRxd"
HOST="se5139.github.io"
SITE_URL="https://se5139.github.io/monoframe-studio"
KEY_LOCATION="${SITE_URL}/${KEY}.txt"
SITEMAP_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/sitemap.xml"
PRIMARY_ENDPOINT="https://api.indexnow.org/indexnow"
BING_ENDPOINT="https://www.bing.com/indexnow"
NAVER_ENDPOINT="https://searchadvisor.naver.com/indexnow"

DRY_RUN=0
SEND_BING=0
SEND_NAVER=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    --bing) SEND_BING=1 ;;
    --naver) SEND_NAVER=1 ;;
    -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

if [ ! -f "$KEY" ] && [ ! -f "$(dirname "$SITEMAP_FILE")/${KEY}.txt" ]; then
  echo "Key file ${KEY}.txt not found next to this script." >&2
  exit 1
fi
if [ "$(tr -d '[:space:]' < "$(dirname "$SITEMAP_FILE")/${KEY}.txt")" != "$KEY" ]; then
  echo "Key file ${KEY}.txt does not contain the configured key." >&2
  exit 1
fi

mapfile -t URLS < <(sed -n 's:.*<loc>\(.*\)</loc>.*:\1:p' "$SITEMAP_FILE" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | grep -v '^$')
if [ "${#URLS[@]}" -eq 0 ]; then
  echo "No <loc> URLs found in $SITEMAP_FILE" >&2
  exit 1
fi
# Option 2 key scope check: every URL must live under the key file's directory.
for u in "${URLS[@]}"; do
  case "$u" in
    "${SITE_URL}/"*) ;;
    *) echo "URL outside key scope: $u" >&2; exit 1 ;;
  esac
done

URLS_JSON=$(printf '%s\n' "${URLS[@]}" | sed 's/\\/\\\\/g; s/"/\\"/g; s/.*/"&"/' | paste -sd, -)
PAYLOAD=$(printf '{"host":"%s","key":"%s","keyLocation":"%s","urlList":[%s]}' "$HOST" "$KEY" "$KEY_LOCATION" "$URLS_JSON")

echo "IndexNow payload (${#URLS[@]} URLs, keyLocation=${KEY_LOCATION}):"
printf '%s\n' "$PAYLOAD" | python3 -m json.tool 2>/dev/null || printf '%s\n' "$PAYLOAD"

if [ "$DRY_RUN" -eq 1 ]; then
  echo "Dry run: no request sent."
  exit 0
fi

post_json() {
  local name="$1" endpoint="$2"
  local code
  code=$(curl -sS -o /tmp/indexnow-response.$$ -w '%{http_code}' -X POST "$endpoint" \
    -H 'Content-Type: application/json; charset=utf-8' --data-binary "$PAYLOAD") || {
      echo "[$name] request failed" >&2; return 1; }
  echo "[$name] HTTP $code $(cat /tmp/indexnow-response.$$)"
  rm -f /tmp/indexnow-response.$$
  case "$code" in
    200|202) return 0 ;;
    400) echo "[$name] 400 Bad request — invalid JSON format" >&2; return 1 ;;
    403) echo "[$name] 403 Forbidden — key file missing or key not in file" >&2; return 1 ;;
    422) echo "[$name] 422 Unprocessable — host/key mismatch or URLs out of key scope" >&2; return 1 ;;
    429) echo "[$name] 429 Too Many Requests — wait and retry later" >&2; return 1 ;;
    *) echo "[$name] unexpected HTTP $code" >&2; return 1 ;;
  esac
}

STATUS=0
post_json "IndexNow" "$PRIMARY_ENDPOINT" || STATUS=1
if [ "$SEND_BING" -eq 1 ]; then post_json "Bing" "$BING_ENDPOINT" || STATUS=1; fi
if [ "$SEND_NAVER" -eq 1 ]; then post_json "Naver" "$NAVER_ENDPOINT" || STATUS=1; fi
exit "$STATUS"

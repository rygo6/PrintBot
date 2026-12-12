#!/bin/bash
# Scan release artifacts for anything that identifies the build machine or its owner.
#
#   tools/release/check_artifact_privacy.sh <file.AppImage|file.zip|dir>...
#
# Every file inside each artifact is scanned (ASCII and UTF-16LE strings, case-insensitive).
# Generic patterns are built in (home/profile paths, private IPv4 ranges, this machine's host
# and user name). Personal patterns (names, machine names, printer serials, access codes...)
# must NOT be committed: put one extended regex per line in
#   tools/release/privacy_patterns.local      (gitignored)
# or pass them in PRIVACY_PATTERNS (newline separated).
# PRIVACY_ALLOW: optional extended regex; matching lines are ignored (e.g. an intentional URL).
# Exit status: 0 = clean, 1 = hits found, 2 = usage error.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,15p' "$0"; exit 2; }

pats=(
  '/home/[^/[:space:]]+'
  '/Users/[^/[:space:]]+'
  '[A-Za-z]:[\\/](Users|Documents and Settings)[\\/]'
  '/root/'
  '(^|[^0-9])192\.168\.[0-9]{1,3}\.[0-9]{1,3}'
  '(^|[^0-9])10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}'
  '(^|[^0-9])172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}'
)
h="$(hostname -s 2>/dev/null || hostname)"; [ ${#h} -ge 4 ] && pats+=("(^|[^[:alnum:]])${h}([^[:alnum:]]|$)")
u="${USER:-$(id -un)}"; [ ${#u} -ge 3 ] && pats+=("(^|[^[:alnum:]])${u}([^[:alnum:]]|$)")
if [ -f "$here/privacy_patterns.local" ]; then
  while IFS= read -r l; do [ -n "$l" ] && [ "${l:0:1}" != "#" ] && pats+=("$l"); done < "$here/privacy_patterns.local"
fi
if [ -n "${PRIVACY_PATTERNS:-}" ]; then
  while IFS= read -r l; do [ -n "$l" ] && pats+=("$l"); done <<< "$PRIVACY_PATTERNS"
fi
re="$(IFS='|'; echo "${pats[*]}")"
allow="${PRIVACY_ALLOW:-}"

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
total=0
for a in "$@"; do
  case "$a" in
    *.AppImage) d="$work/$(basename "$a").d"; mkdir -p "$d"; abs="$(readlink -f "$a")"
                (cd "$d" && "$abs" --appimage-extract >/dev/null) || { echo "cannot extract $a"; exit 2; } ;;
    *.zip)      d="$work/$(basename "$a").d"; mkdir -p "$d"; unzip -q "$a" -d "$d" || { echo "cannot unzip $a"; exit 2; } ;;
    *)          [ -d "$a" ] || { echo "not an artifact or dir: $a"; exit 2; }; d="$a" ;;
  esac
  hits=0
  while IFS= read -r -d '' f; do
    out="$( { strings -a "$f"; strings -a -el "$f"; echo "${f#$d/}"; } 2>/dev/null | grep -Eai -- "$re" )"
    [ -n "$allow" ] && out="$(printf '%s\n' "$out" | grep -Eavi -- "$allow")"
    # macOS code-signature manifests are lists of base64 SHA-1/SHA-256 digests; random digest text
    # can spell a short name by chance, so ignore lines that are exactly one digest there.
    case "$f" in */_CodeSignature/CodeResources)
      out="$(printf '%s\n' "$out" | grep -Eav '^[[:space:]]*([A-Za-z0-9+/]{27}=|[A-Za-z0-9+/]{43}=)[[:space:]]*$')";;
    esac
    [ -z "$out" ] && continue
    n=$(printf '%s\n' "$out" | grep -c .)
    hits=$((hits+n))
    echo "  $n  ${f#$d/}"
    printf '%s\n' "$out" | sort | uniq -c | sort -rn | head -5 | cut -c1-200 | sed 's/^/        /'
  done < <(find "$d" -type f -print0)
  echo "$(basename "$a"): $hits hit(s)"
  total=$((total+hits))
done
[ $total -eq 0 ] && { echo "PRIVACY CHECK: clean"; exit 0; }
echo "PRIVACY CHECK: $total hit(s)"; exit 1

#!/usr/bin/env bash
# build.sh — validate, push and sign Gameplane theme packages, and check that
# changed themes bump their version.
#
# Each theme lives in <name>/{theme.yaml, theme.css, previews/}. This script
# wraps `gp-module theme validate` and `gp-module theme package --push`, so a
# theme reaches a registry only after it passes every package rule.
#
# Usage:
#   ./build.sh validate                      # every theme
#   ./build.sh validate --name nord
#   ./build.sh check-bump --base origin/master
#   ./build.sh push --registry ghcr.io/gameplanepanel/gameplane-themes
#   ./build.sh push --registry localhost:5001/themes --name nord --plain-http
#   ./build.sh push --registry $REG --sign --tlog-upload --skip-existing   # official release
#
# A theme is pushed to <registry>/<name>:<version>, the version read from its
# theme.yaml.
#
# --skip-existing never pushes over a published version. With --sign it still
# signs a published version that has no signature (a push that succeeded and
# whose signing then failed), so a rerun repairs it.
#
# check-bump fails when a theme folder differs from <git ref> and its version
# is still the one at that ref: a published version is never overwritten, so
# such a change would never ship. It needs only git.
#
# Required for validate and push: gp-module in PATH (or
#   GP_MODULE=/path/to/gp-module), built from GameplanePanel/Gameplane
#   (go build ./gp-module/cmd/gp-module).
# For push: oras >= 1.2.0 (https://oras.land/docs/installation)
# For --sign: cosign >= 2.0 (https://docs.sigstore.dev/cosign/installation)
#   Signing stays on cosign's classic signature format
#   (--new-bundle-format=false --use-signing-config=false) because that is the
#   format the panel's keyed verifier reads. It is the same key pair and the
#   same flags as the official modules.

set -euo pipefail

GP_MODULE="${GP_MODULE:-gp-module}"

usage() {
  cat <<USAGE
Usage: $0 <validate|push|check-bump> [flags]

Commands:
  validate           Run every theme package rule; no registry needed
  push               Validate, then push each theme to <registry>/<name>:<version>
  check-bump         Fail when a changed theme keeps its version; needs only git

Flags:
  --name <name>      Only this theme (default: every folder with a theme.yaml)    [validate, push]
  --registry <ref>   Registry prefix, e.g. ghcr.io/gameplanepanel/gameplane-themes   [push, required]
  --plain-http       Use plain HTTP (for local registries)                           [push]
  --skip-existing    Leave a theme alone when <registry>/<name>:<version> is already
                     published, so a release only pushes new versions; with --sign,
                     a published version without a signature is still signed         [push]
  --sign             cosign-sign each pushed theme by its manifest digest            [push]
  --tlog-upload      With --sign, also record the signature in the public Rekor
                     transparency log (for official releases)                        [push]
  --base <git ref>   Compare the working tree with this ref              [check-bump, required]

With --sign, set COSIGN_PRIVATE_KEY to the PEM private key (and COSIGN_PASSWORD
if it is encrypted). Without --tlog-upload the signature is offline, which the
panel verifies with the source's public key.
USAGE
}

cmd="${1:-}"
shift || true
case "$cmd" in
  validate|push|check-bump) ;;
  ""|-h|--help) usage; exit 0 ;;
  *) echo "unknown command: $cmd" >&2; usage; exit 2 ;;
esac

REGISTRY=""
TARGET=""
PLAIN_HTTP=0
SKIP_EXISTING=0
SIGN=0
TLOG_UPLOAD=0
BASE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --registry)
      [[ $# -ge 2 ]] || { echo "--registry needs a value" >&2; exit 2; }
      REGISTRY="${2%/}"; shift 2 ;;
    --name)
      [[ $# -ge 2 ]] || { echo "--name needs a value" >&2; exit 2; }
      TARGET="${2%/}"
      [[ -n "$TARGET" ]] || { echo "--name needs a value" >&2; exit 2; }
      shift 2 ;;
    --base)
      [[ $# -ge 2 && -n "$2" ]] || { echo "--base needs a value" >&2; exit 2; }
      BASE="$2"; shift 2 ;;
    --plain-http)  PLAIN_HTTP=1;  shift ;;
    --skip-existing) SKIP_EXISTING=1; shift ;;
    --sign)        SIGN=1;        shift ;;
    --tlog-upload) TLOG_UPLOAD=1; shift ;;
    -h|--help)     usage; exit 0 ;;
    *) echo "unknown flag: $1" >&2; usage; exit 2 ;;
  esac
done

if [[ "$cmd" == "check-bump" ]]; then
  [[ -n "$BASE" ]] || { echo "--base required" >&2; exit 2; }
  if [[ -n "$TARGET$REGISTRY" ]] || (( PLAIN_HTTP || SKIP_EXISTING || SIGN || TLOG_UPLOAD )); then
    echo "check-bump takes only --base" >&2; exit 2
  fi
else
  [[ -z "$BASE" ]] || { echo "--base is only for check-bump" >&2; exit 2; }
  command -v "$GP_MODULE" >/dev/null || { echo "gp-module not in PATH (set GP_MODULE to its path)" >&2; exit 2; }
fi

if [[ "$cmd" == "push" ]]; then
  [[ -n "$REGISTRY" ]] || { echo "--registry required" >&2; exit 2; }
  command -v oras >/dev/null || { echo "oras not in PATH" >&2; exit 2; }
  if (( SIGN )); then
    command -v cosign >/dev/null || { echo "cosign not in PATH (required for --sign)" >&2; exit 2; }
    [[ -n "${COSIGN_PRIVATE_KEY:-}" ]] || { echo "--sign requires COSIGN_PRIVATE_KEY (PEM private key) in the environment" >&2; exit 2; }
  elif (( TLOG_UPLOAD )); then
    echo "--tlog-upload has no effect without --sign" >&2; exit 2
  fi
elif [[ "$cmd" == "validate" ]]; then
  if [[ -n "$REGISTRY" ]] || (( PLAIN_HTTP || SKIP_EXISTING || SIGN || TLOG_UPLOAD )); then
    echo "validate takes only --name" >&2; exit 2
  fi
fi

# Resolve the themes dir from the script's location, so callers can run this
# from anywhere.
THEMES_DIR="$(cd "$(dirname "$0")" && pwd)"

# ymv: extract a top-level YAML scalar by key. Good enough for the name and
# version of a theme.yaml, which gp-module has already decoded strictly.
ymv() {
  local file="$1" key="$2"
  awk -v k="^$key:" '$0 ~ k {sub(/^[^:]+:[ \t]*/, ""); sub(/[ \t]+#.*$/, ""); gsub(/^["'"'"']|["'"'"']$/, ""); print; exit}' "$file"
}

validate_one() {
  local name="$1"
  local dir="$THEMES_DIR/$name"
  [[ -f "$dir/theme.yaml" ]] || { echo "$name: no theme.yaml" >&2; return 1; }
  local declared
  declared="$(ymv "$dir/theme.yaml" name)"
  [[ "$declared" == "$name" ]] || {
    echo "$name: theme.yaml#name=$declared does not match directory $name" >&2
    return 1
  }
  "$GP_MODULE" theme validate "$dir"
}

# sign_digest: cosign-sign $REGISTRY/<name>@<digest>. Rekor can be briefly
# unavailable, so a failed attempt is retried.
sign_digest() {
  local name="$1" digest="$2"
  local target="$REGISTRY/$name@$digest"
  echo ">> signing $target"
  local sargs=( sign --key env://COSIGN_PRIVATE_KEY --yes
                --new-bundle-format=false --use-signing-config=false )
  if (( TLOG_UPLOAD )); then
    echo ">> (recording signature in the public Rekor transparency log)"
  else
    sargs+=( --tlog-upload=false )
  fi
  (( PLAIN_HTTP )) && sargs+=( --allow-http-registry )
  local attempt
  for attempt in 1 2 3; do
    if cosign "${sargs[@]}" "$target"; then
      return 0
    fi
    if (( attempt < 3 )); then
      echo ">> cosign sign attempt $attempt for $target failed; retrying" >&2
      sleep $((attempt * 10))
    fi
  done
  echo "$name: cosign sign failed 3 times for $target" >&2
  return 1
}

push_one() {
  local name="$1"
  local dir="$THEMES_DIR/$name"
  validate_one "$name"

  local version
  version="$(ymv "$dir/theme.yaml" version)"
  [[ -n "$version" ]] || { echo "$name: theme.yaml is missing version" >&2; return 1; }
  local ref="$REGISTRY/$name:$version"

  if (( SKIP_EXISTING )); then
    # A published version is never overwritten: change the theme, bump its version.
    local eargs=( resolve )
    (( PLAIN_HTTP )) && eargs+=( --plain-http )
    local published
    # A failed lookup is treated as unpublished on purpose: the push then decides.
    if published="$(oras "${eargs[@]}" "$ref" 2>/dev/null)"; then
      if (( SIGN )); then
        [[ "$published" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "$name: could not resolve the published manifest digest of $ref" >&2; return 1; }
        # cosign's classic signature is stored under the tag sha256-<hex>.sig.
        if ! oras "${eargs[@]}" "$REGISTRY/$name:sha256-${published#sha256:}.sig" >/dev/null 2>&1; then
          echo ">> $ref is published but not signed, signing it"
          sign_digest "$name" "$published"
          return
        fi
      fi
      echo ">> $ref is already published, skipping"
      return 0
    fi
  fi

  echo ">> pushing $ref"
  local pargs=( theme package "$dir" --push "$REGISTRY" )
  (( PLAIN_HTTP )) && pargs+=( --plain-http )
  "$GP_MODULE" "${pargs[@]}"

  if (( SIGN )); then
    # Sign the manifest digest, never the tag: a tag can be moved.
    local rargs=( resolve )
    (( PLAIN_HTTP )) && rargs+=( --plain-http )
    local digest
    digest="$(oras "${rargs[@]}" "$ref")"
    [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "$name: could not resolve the pushed manifest digest of $ref" >&2; return 1; }
    sign_digest "$name" "$digest"
  fi
}

check_bump() {
  # An unknown ref must not pass as "every theme is new".
  git -C "$THEMES_DIR" rev-parse --verify --quiet "$BASE^{commit}" >/dev/null || {
    echo "unknown git ref: $BASE" >&2
    return 2
  }
  local d name version base_version
  local changed=0 offenders=0
  for d in "$THEMES_DIR"/*/; do
    name="$(basename "$d")"
    [[ -f "$d/theme.yaml" ]] || continue
    if git -C "$THEMES_DIR" diff --quiet "$BASE" -- "$name/"; then
      continue
    fi
    changed=$((changed + 1))
    # A theme that does not exist at the base is new.
    git -C "$THEMES_DIR" cat-file -e "$BASE:$name/theme.yaml" 2>/dev/null || continue
    version="$(ymv "$d/theme.yaml" version)"
    base_version="$(ymv <(git -C "$THEMES_DIR" show "$BASE:$name/theme.yaml") version)"
    if [[ "$version" == "$base_version" ]]; then
      echo "$name: changed without a version bump (still $version); bump version in theme.yaml and add a changelog line" >&2
      offenders=$((offenders + 1))
    fi
  done
  (( offenders == 0 )) || return 1
  echo "$changed changed themes, all bumped"
}

if [[ "$cmd" == "check-bump" ]]; then
  check_bump
  exit
fi

run_one() {
  if [[ "$cmd" == "push" ]]; then push_one "$1"; else validate_one "$1"; fi
}

if [[ -n "$TARGET" ]]; then
  run_one "$TARGET"
  exit 0
fi

failed=0
count=0
for d in "$THEMES_DIR"/*/; do
  name="$(basename "$d")"
  [[ -f "$d/theme.yaml" ]] || continue
  count=$((count + 1))
  if [[ "$cmd" == "push" ]]; then
    # A failed push stops the release: later themes are not published half-signed.
    push_one "$name"
  else
    validate_one "$name" || failed=$((failed + 1))
  fi
done

(( count > 0 )) || { echo "no theme folders found under $THEMES_DIR" >&2; exit 1; }
if (( failed > 0 )); then
  echo "$failed of $count themes are invalid" >&2
  exit 1
fi
echo "$count themes ok"

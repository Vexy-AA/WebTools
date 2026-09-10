#!/usr/bin/env bash
# Build webtools.tar.gz for the BlueOS bootstrap (core/tools/webtools/bootstrap.sh).
#
#   ./make_release.sh [out.tar.gz]      build the tarball (default ./webtools.tar.gz)
#   ./make_release.sh --check           only print what would be included / what's missing
#   ./make_release.sh --serve [port]    build, extract to a temp dir and serve it on localhost
#
# Edit TOOLS to choose which tools ship. Everything else (Libraries, images, modules)
# is included only if a shipped HTML/JS/CSS file references it, so unused modules
# never get in. The full plotly.js submodule is ~245 MB; only plotly.min.js is taken.

set -euo pipefail
cd "$(dirname "$0")"

# ---- configuration -----------------------------------------------------------
TOOLS=(MAGFit HardwareReport StreamStats Dev)   # Dev = "work in progress" landing page that links to StreamStats
EXTRA=(index.html LICENSE Readme.md)          # always included
SUBMODULES=(modules/JsDataflashParser modules/plotly.js)   # needed by the tools above
# ------------------------------------------------------------------------------

MODE=build; OUT="$PWD/webtools.tar.gz"; PORT=8000
case "${1:-}" in
    --check) MODE=check ;;
    --serve) MODE=serve; PORT="${2:-8000}" ;;
    "") ;;
    *) OUT="$(realpath -m "$1")" ;;
esac

git submodule update --init --depth 1 "${SUBMODULES[@]}" >/dev/null

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

copy() {  # copy path (file or dir) into stage, preserving relative location
    mkdir -p "$STAGE/$(dirname "$1")"
    cp -r "$1" "$STAGE/$1"
}

for t in "${TOOLS[@]}"; do [ -d "$t" ] || { echo "no such tool: $t"; exit 1; }; copy "$t"; done
for f in "${EXTRA[@]}"; do [ -e "$f" ] && copy "$f"; done

# Resolve local references transitively until nothing new appears.
LOG="$STAGE/.log"; : >"$LOG"
resolve_pass() {   # prints "+ path" for each newly staged file, "? path" for unresolvable
    local n=0
    while IFS= read -r src; do
        local dir; dir="$(dirname "$src")"
        for ref in $(grep -hoE "(src|href|import\(|fetch\(|url\()[= ]*['\"(]?[^'\")]+" "$src" 2>/dev/null \
                     | grep -oE "[./A-Za-z0-9_-]+\.(js|mjs|css|png|jpe?g|gif|svg|ico|json|txt|wasm|xml)" | sort -u); do
            local rel; rel="$(realpath -m --relative-to="$PWD" "$dir/$ref")"
            case "$rel" in ../*) continue ;; esac              # outside repo
            [ -e "$STAGE/$rel" ] && continue                   # already staged
            if [ -f "$rel" ]; then copy "$rel"; echo "+ $rel"; n=$((n+1))
            else echo "? $rel (referenced by $src)" >>"$LOG"; fi
        done
    done < <(find "$STAGE" -type f \( -name '*.html' -o -name '*.js' -o -name '*.css' \) | sed "s|^$STAGE/||")
    return $(( n == 0 ))
}
while resolve_pass; do :; done >/dev/null

echo "== Included:"
( cd "$STAGE" && find . -type f ! -name .log | sed 's|^\./||' | sort )
echo
echo "== Size: $(du -sh "$STAGE" | cut -f1), $(find "$STAGE" -type f | wc -l) files"
if [ -s "$LOG" ]; then
    echo
    echo "== Referenced but NOT found in repo (will 404 at runtime):"
    sort -u "$LOG"
fi
rm -f "$LOG"

[ "$MODE" = check ] && exit 0

# Normalise permissions: nginx runs as www-data, and mktemp -d gives 0700.
chmod 755 "$STAGE"
find "$STAGE" -type d -exec chmod 755 {} +
find "$STAGE" -type f -exec chmod 644 {} +
tar -C "$STAGE" --owner=0 --group=0 -czf "$OUT" .
echo
echo "Wrote $OUT ($(du -h "$OUT" | cut -f1))"

if [ "$MODE" = serve ]; then
    SERVE="$(mktemp -d)"
    tar -xzf "$OUT" -C "$SERVE"
    echo "Serving extracted tarball at http://localhost:$PORT/  (Ctrl-C to stop)"
    for t in "${TOOLS[@]}"; do echo "  http://localhost:$PORT/$t/"; done
    python3 -m http.server "$PORT" --directory "$SERVE"
fi
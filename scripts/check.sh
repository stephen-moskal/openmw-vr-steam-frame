#!/bin/bash
# Checks that need no headset session; run before every release, on the headset or any computer.
#   - every script in scripts/ parses (bash -n), and the script tests in tests/ pass
#   - every patch starts with a description and applies, in order, to a clean checkout of the pinned
#     OpenMW-VR tag (the tag build.sh builds)
#   - in the patched tree, the VR Lua scripts and the OpenXR profile database still parse
#   - config/game-settings.cfg, shipped next to the binary as defaults, names only settings the engine has
#
# Usage: check.sh [SRC]
#   SRC is a git checkout that contains the pinned tag. Default: $ROOT/src (~/openmw-vr/src on the
#   headset). It is not modified: the patches are applied in a temporary worktree. On another computer:
#     git clone --depth 1 --branch <tag> https://gitlab.com/madsbuvi/openmw.git /some/dir && check.sh /some/dir
# Environment overrides: ROOT, PATCHES (directory of patches to check; default: this repository's), GAME_SETTINGS
#   (the game-level settings file to check; default: config/game-settings.cfg).
set -uo pipefail

REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
ROOT=${ROOT:-$HOME/openmw-vr}
SRC=${1:-$ROOT/src}
PATCHES=${PATCHES:-$REPO_DIR/patches}
# The tag build.sh builds by default; read from it so the two cannot drift apart.
REF=$(sed -n 's/^REF=\${REF:-\([^}]*\)}.*/\1/p' "$REPO_DIR/scripts/build.sh")

failures=0
ok() { echo "ok    $*"; }
bad() { echo "FAIL  $*"; failures=$((failures + 1)); }
skip() { echo "skip  $*"; }

for s in "$REPO_DIR"/scripts/*.sh; do
    if bash -n "$s" 2>/dev/null; then ok "syntax $(basename "$s")"; else bad "syntax $(basename "$s")"; fi
done

for s in "$REPO_DIR"/scripts/*.py; do
    [ -e "$s" ] || continue
    if python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' "$s" 2>/dev/null; then ok "syntax $(basename "$s")"; else bad "syntax $(basename "$s")"; fi
done

for t in "$REPO_DIR"/tests/*.test.sh; do
    [ -e "$t" ] || continue
    if bash "$t" >"${TMPDIR:-/tmp}/check-test.$$" 2>&1; then
        if grep -q '^ok' "${TMPDIR:-/tmp}/check-test.$$"; then ok "$(basename "$t") ($(grep -c '^ok' "${TMPDIR:-/tmp}/check-test.$$") tests)"
        else skip "$(basename "$t"): $(sed -n 's/^skip *//p' "${TMPDIR:-/tmp}/check-test.$$" | head -n 1)"; fi
    else
        bad "$(basename "$t"): $(grep '^FAIL' "${TMPDIR:-/tmp}/check-test.$$" | head -n 3 | tr '\n' ';')"
    fi
    rm -f "${TMPDIR:-/tmp}/check-test.$$"
done

[ -n "$REF" ] || { bad "could not read the pinned tag from scripts/build.sh"; exit 1; }
if ! git -C "$SRC" rev-parse --verify --quiet "$REF^{commit}" >/dev/null 2>&1; then
    bad "no checkout of $REF at $SRC (see the usage note at the top of this script)"
    echo "$failures check(s) failed"
    exit 1
fi

tmp=$(mktemp -d)
tree=$tmp/src
cleanup() {
    git -C "$SRC" worktree remove --force "$tree" >/dev/null 2>&1
    git -C "$SRC" worktree prune >/dev/null 2>&1
    rm -rf "$tmp"
}
trap cleanup EXIT
git -C "$SRC" worktree add --quiet --detach "$tree" "$REF" || { bad "could not create a worktree of $REF"; exit 1; }

applied=1
for p in "$PATCHES"/*.patch; do
    name=$(basename "$p")
    case $(head -n 1 "$p") in
        ''|diff\ *|---\ *|Index:*) bad "$name has no description before the diff" ;;
    esac
    if git -C "$tree" apply --check "$p" 2>"$tmp/err"; then
        git -C "$tree" apply "$p"
        ok "applies $name"
    else
        bad "applies $name: $(head -n 2 "$tmp/err" | tr '\n' ' ')"
        applied=0
        break   # later patches build on this one
    fi
done

if [ "$applied" = 1 ]; then
    # A Lua or XML syntax error would otherwise first show up in the headset.
    if command -v luajit >/dev/null 2>&1; then lua_check=(luajit -bl)
    elif command -v luac >/dev/null 2>&1; then lua_check=(luac -p)
    else lua_check=(); fi
    if [ ${#lua_check[@]} -gt 0 ]; then
        lua_bad=0
        while IFS= read -r -d '' f; do
            "${lua_check[@]}" "$f" >/dev/null 2>"$tmp/err" || { bad "lua ${f#"$tree"/}: $(head -n 1 "$tmp/err")"; lua_bad=1; }
        done < <(find "$tree/files/data/scripts/omw/vr" "$tree/files/data/scripts/omw/input" -name '*.lua' -print0)
        [ "$lua_bad" = 0 ] && ok "VR and input Lua scripts parse (${lua_check[0]})"
    else
        skip "Lua syntax (no luajit or luac here)"
    fi
    if command -v python3 >/dev/null 2>&1; then
        if python3 -c 'import sys, xml.dom.minidom; xml.dom.minidom.parse(sys.argv[1])' \
            "$tree/files/openxrinteractionprofiles.xml" 2>"$tmp/err"; then
            ok "openxrinteractionprofiles.xml is well-formed"
        else
            bad "openxrinteractionprofiles.xml: $(tail -n 1 "$tmp/err")"
        fi
    else
        skip "XML well-formedness (no python3 here)"
    fi
    # The settings.cfg shipped next to the binary is read as defaults for every player. A line the engine
    # cannot parse stops the game, and a key it does not have does nothing: every line of
    # config/game-settings.cfg must be well-formed and every key in the patched settings-default.cfg.
    # (Values are not checked: a word where the engine wants a number still stops the game.)
    if command -v python3 >/dev/null 2>&1; then
        if unknown=$(python3 -c "
import re, sys
def keys(path, strict):
    found, section, bad = set(), None, []
    for number, line in enumerate(open(path, encoding=\"utf-8\"), 1):
        line = line.strip()
        if line.startswith(\"[\") and line.endswith(\"]\"):
            section = line[1:-1]
        elif line and not line.startswith(\"#\") and \"=\" in line and section:
            found.add((section, line.split(\"=\", 1)[0].strip()))
        elif line and not line.startswith(\"#\") and strict:
            bad.append(\"line %d is neither a section, a comment nor key = value under a section\" % number)
    return found, bad
(ours, bad), (theirs, _) = keys(sys.argv[1], True), keys(sys.argv[2], False)
bad += sorted(\"[%s] %s is not a setting of the engine\" % k for k in ours - theirs)
print(\"; \".join(bad) if bad else \"%d settings\" % len(ours))
sys.exit(1 if bad or not ours else 0)
" "${GAME_SETTINGS:-$REPO_DIR/config/game-settings.cfg}" "$tree/files/settings-default.cfg"); then
            ok "config/game-settings.cfg names only settings the engine knows ($unknown)"
        else
            bad "config/game-settings.cfg: $unknown"
        fi
    fi
fi

if [ "$failures" = 0 ]; then echo "all checks passed"; else echo "$failures check(s) failed"; exit 1; fi

#!/bin/sh
# Check vaio-p-patches.diff before committing it: it must apply to a clean
# checkout of the base revision on its own, and the patched tree must give jam
# a complete image target. Catches a file the patch needs but does not carry,
# such as a binary dropped by a "git diff" run without --binary.
#
# Runs on Linux where the image is built (inside the vaio-p-builder container
# on macOS), against a configured build:
#
#   ./check-vaio-p-patches.sh <renku-source-repo> <generated-dir> [base-ref]
#
#   renku-source-repo  RenkuOS/Source git repository the patch is made from.
#   generated-dir      Output directory configured for x86_gcc2h (holds the
#                      generated Jamfile and build/BuildConfig).
#   base-ref           Revision the patch applies to. Default: that
#                      repository's HEAD.
#
# Environment:
#   PATCH_FILE   Patch to check. Default: vaio-p-patches.diff next to this file.
#   JAM          jam binary. Default: jam from PATH.
#   JAM_TARGET   Image target for the dry run. Default: @nightly-anyboot.
#
# Nothing is built and the source repository's own checkout is not touched:
# the patch goes into a temporary detached worktree, and "jam -n" runs in a
# temporary output directory that links to the existing build's objects.

set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PATCH_FILE="${PATCH_FILE:-$SCRIPT_DIR/vaio-p-patches.diff}"
JAM="${JAM:-jam}"
JAM_TARGET="${JAM_TARGET:-@nightly-anyboot}"

die() { echo "check-vaio-p-patches: $*" >&2; exit 1; }

[ $# -ge 2 ] || die "usage: $0 <renku-source-repo> <generated-dir> [base-ref]"
SRC_REPO="$(cd "$1" && pwd)"
GEN_DIR="$(cd "$2" && pwd)"
BASE_REF="${3:-HEAD}"

[ -f "$PATCH_FILE" ] || die "patch not found: $PATCH_FILE"
[ -f "$GEN_DIR/build/BuildConfig" ] || die "$GEN_DIR is not a configured build"
command -v "$JAM" >/dev/null 2>&1 || die "jam not found (set JAM=)"
BASE="$(git -C "$SRC_REPO" rev-parse --verify "$BASE_REF^{commit}")" \
	|| die "unknown base revision: $BASE_REF"

# A plain "git diff" writes "Binary files a/x and b/x differ" in place of the
# file. git apply skips such a stanza without complaint.
if grep -q '^Binary files .* differ$' "$PATCH_FILE"; then
	grep '^Binary files .* differ$' "$PATCH_FILE" >&2
	die "the patch has binary files without their contents;" \
		"regenerate it with git diff --binary"
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/vaio-p-check.XXXXXX")"
cleanup() {
	git -C "$SRC_REPO" worktree remove --force "$WORK/src" >/dev/null 2>&1 || true
	rm -rf "$WORK"
}
trap cleanup EXIT INT TERM

echo "== git apply --check on a clean worktree of $BASE"
git -C "$SRC_REPO" worktree add --quiet --detach "$WORK/src" "$BASE"
git -C "$WORK/src" apply --check "$PATCH_FILE" || die "the patch does not apply to $BASE"
git -C "$WORK/src" apply "$PATCH_FILE"

echo "== jam -n $JAM_TARGET against the patched worktree"
# The patched DefaultBuildProfiles takes the packages build-vaio-p-iso.sh
# downloads from vaio-p-packages beside the source tree.
if [ -d "$SRC_REPO/../vaio-p-packages" ]; then
	ln -s "$(cd "$SRC_REPO/../vaio-p-packages" && pwd)" "$WORK/vaio-p-packages"
fi
# Jamrules wants HAIKU_TOP relative, so the output directory sits beside it.
mkdir -p "$WORK/gen/build"
cat > "$WORK/gen/Jamfile" <<EOF
HAIKU_TOP			= ../src ;
HAIKU_OUTPUT_DIR	= . ;

include [ FDirName \$(HAIKU_TOP) Jamfile ] ;
EOF
for f in "$GEN_DIR"/build/*; do
	case "${f##*/}" in
	header_cache|jamfile_cache) ;;
	*) cp -R "$f" "$WORK/gen/build/" ;;
	esac
done
for f in "$GEN_DIR"/*; do
	case "${f##*/}" in
	Jamfile|build|core|*.iso|*.image|tmp) ;;
	*) ln -s "$f" "$WORK/gen/${f##*/}" ;;
	esac
done

status=0
# A worktree has a .git file, not a directory, where jam looks for the index
# to derive the revision from, so hand it one.
(cd "$WORK/gen" && "$JAM" -n -q -sHAIKU_REVISION=vaio-p-check "$JAM_TARGET") > "$WORK/jam.log" 2>&1 || status=$?
if grep -E "don't know how to make|can't find|skipped .* for lack of" \
		"$WORK/jam.log" >&2; then
	die "jam cannot make $JAM_TARGET from the patched tree (see above)"
fi
if [ "$status" -ne 0 ]; then
	tail -40 "$WORK/jam.log" >&2
	die "jam -n $JAM_TARGET failed with status $status"
fi

echo "OK: the patch applies to $BASE and jam can make $JAM_TARGET from it"

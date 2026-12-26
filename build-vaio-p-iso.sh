#!/bin/bash
#
# Build a 32-bit (x86_gcc2h) RenkuOS anyboot ISO patched for the Sony VAIO P
# (VGN-P70H_G) -- see AGENTS.md next to this script for what these patches are
# and why they exist.
#
# Source: the latest RenkuOS/Source `main` commit at build time, unless
# RENKU_REF selects a pinned revision.
#
# Why this builds 32-bit when the RenkuOS nightly is x86_64 only: the VAIO P's
# Atom Z520 has no long mode. CPUID 0x80000001 EDX reads 0x00100000 on this
# machine -- NX and nothing else, bit 29 (LM) clear -- so an x86_64 image cannot
# run on it at all. RenkuOS dropped x86 from its nightly matrix only because the
# pure-x86 build-packages snapshot 404s; its own workflow notes that the
# x86_gcc2h hybrid snapshot upstream publishes is the way back, and that is the
# target built here.
#
# This script is meant to run INSIDE a Linux (Ubuntu/Debian, amd64)
# environment -- building the legacy x86_gcc2 cross-compiler requires -m32 host
# support, which neither macOS nor arm64 Linux provide. On macOS, use
# docker-build-vaio-p-iso.sh instead, which sets up an amd64 Linux container and
# runs this script inside it.
#
# Usage:
#   ./build-vaio-p-iso.sh [work-dir] [output-iso-path]
#
#   work-dir          Directory to clone/build in. Reused across runs if it
#                      already has renku/buildtools checked out (default:
#                      ./vaio-p-work next to this script).
#   output-iso-path    Where to copy the finished ISO (default:
#                      ./renku-vaio-p.iso in the current directory).
#
# Environment variables:
#   SKIP_CROSS_TOOLS=1   Skip (re)building the cross-compiler if
#                        work-dir/generated.x86_gcc2h/cross-tools-x86_gcc2
#                        and .../cross-tools-x86 already exist. Useful for
#                        quick rebuilds after only touching a patch, since
#                        the cross-tools build alone takes ~1-1.5 hours.
#                        Off by default: always rebuilt, since it's the
#                        step most likely to silently go stale/wrong if
#                        skipped by mistake.
#   RENKU_REF            Branch/tag/commit of RenkuOS/Source to build.
#                        Default: current upstream main. Pin a commit to
#                        reproduce a particular build.
#   DISTRO_COMPATIBILITY configure --distro-compatibility. Default: "default",
#                        as the RenkuOS nightly uses. "default" ships no
#                        trademarked artwork; restore-haiku-logo.sh puts the
#                        desktop logo back on an installed system.
#   IMAGE_LABEL          HAIKU_IMAGE_LABEL. Default: "RenkuOS", as the nightly.
#   JOBS                 Parallelism for configure/jam. Default: nproc.
#   JAM_TARGET           What to hand jam. Default: "@nightly-anyboot", the
#                        whole image. Set it to a single target, such as
#                        "app_server", to build just that -- useful for
#                        trying a patch that only touches one binary without
#                        building and installing a new image. Nothing is
#                        copied out then; the build directory is printed
#                        instead. It is built as "@nightly-anyboot build
#                        <target>", under the image's profile: without it
#                        the openssl build feature is off and libbnetapi
#                        (and haiku.hpkg) come out without HTTPS.
#   SPACE_WARN_GB        Warn when the work directory's filesystem has less
#                        free than this. Default: 10.
#   SPACE_MIN_GB         Stop when it has less free than this (a full build
#                        needs several GB more, and a full disk fails it
#                        midway). Default: 3. SKIP_SPACE_CHECK=1 skips both.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${1:-$SCRIPT_DIR/vaio-p-work}"
OUTPUT_ISO="${2:-$PWD/renku-vaio-p.iso}"
JOBS="${JOBS:-$(nproc)}"
DISTRO_COMPATIBILITY="${DISTRO_COMPATIBILITY:-default}"
IMAGE_LABEL="${IMAGE_LABEL:-RenkuOS}"
JAM_TARGET="${JAM_TARGET:-@nightly-anyboot}"

RENKU_REPO="https://github.com/RenkuOS/Source.git"
log() { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\n\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# Free space on the filesystem holding $1: warn under SPACE_WARN_GB, stop under
# SPACE_MIN_GB. In the Docker setup every container shares one VM disk, so
# space taken anywhere (another container, /tmp leftovers) counts here.
check_free_space() {
	[ "${SKIP_SPACE_CHECK:-0}" = "1" ] && return 0
	local kb mb
	kb="$(df -Pk "$1" 2>/dev/null | awk 'NR==2 {print $4}')"
	[ -n "$kb" ] || return 0
	mb=$((kb / 1024))
	if [ "$mb" -lt $((${SPACE_MIN_GB:-3} * 1024)) ]; then
		die "only $((mb / 1024)) GB free under $1 (minimum ${SPACE_MIN_GB:-3} GB)." \
			"Find what to free with: du -xh --max-depth=3 $1 | sort -h | tail -30" \
			"(and, with Docker: docker system df). SKIP_SPACE_CHECK=1 overrides."
	fi
	if [ "$mb" -lt $((${SPACE_WARN_GB:-10} * 1024)) ]; then
		printf '\n\033[1;33mWARNING:\033[0m only %s GB free under %s (under %s GB);' \
			"$((mb / 1024))" "$1" "${SPACE_WARN_GB:-10}" >&2
		printf ' see du -xh --max-depth=3 %s | sort -h | tail -30\n' "$1" >&2
	fi
}

if [ "$(uname -s)" != "Linux" ]; then
	die "this script must run on Linux (the legacy x86_gcc2 cross-compiler" \
		"cannot be built on macOS — use docker-build-vaio-p-iso.sh instead)"
fi

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"
check_free_space "$WORK_DIR"

# ---------------------------------------------------------------------------
log "Checking build dependencies"
# ---------------------------------------------------------------------------
REQUIRED_CMDS=(setfattr getfattr git wget gcc g++ make bison flex gawk nasm autoconf automake
	libtool xorriso zip unzip)
MISSING=()
for cmd in "${REQUIRED_CMDS[@]}"; do
	command -v "$cmd" >/dev/null 2>&1 || MISSING+=("$cmd")
done
if [ "${#MISSING[@]}" -gt 0 ] || ! dpkg -l gcc-multilib >/dev/null 2>&1; then
	log "Installing missing packages via apt"
	# A stock container runs as root and has no sudo at all.
	SUDO=""
	[ "$(id -u)" -eq 0 ] || SUDO="sudo"
	export DEBIAN_FRONTEND=noninteractive
	$SUDO dpkg --add-architecture i386
	$SUDO apt-get update -qq
	$SUDO apt-get install -y -qq \
		build-essential gcc-multilib g++-multilib \
		bison flex gawk texinfo nasm git wget \
		autoconf automake libtool python3 zip unzip xorriso \
		zlib1g-dev zlib1g-dev:i386 libzstd-dev liblzma-dev libncurses-dev \
		attr
		# attr, for setfattr/getfattr: REQUIRED_CMDS asks for them, but the
		# package providing them was missing from this list, so a stock
		# container never got them. The extended-attribute probe below then
		# failed for want of the tool rather than for want of the feature,
		# and the build died claiming a named Docker volume -- which does
		# hold xattrs -- could not.
fi

# ---------------------------------------------------------------------------
# Retry wrapper around the host compiler, for emulated hosts.
#
# Rosetta (amd64 emulation on Apple silicon, which is how the Docker wrapper
# runs this) intermittently drops cc1 with a SIGSEGV under parallel load. Two
# cross-tools builds died in binutils/libiberty this way -- lbasename.c at
# -j4, safe-ctype.c at -j3 -- on files that then compiled five times out of
# five by hand, and a third run logged 19 such deaths in its first hour. The
# fault is transient and the cost of hitting it is a whole cross-tools build,
# so retry it.
#
# Only signal deaths and gcc ICEs are retried; a real compile error (exit 1)
# is passed straight through, since retrying that would only hide it. Off
# unless CC_RETRY=1, which the macOS wrapper sets -- a native Linux host has
# no emulator to work around, and there a repeated segfault is a real fault
# worth seeing.
if [ "${CC_RETRY:-0}" = "1" ]; then
	log "Installing compiler retry wrappers (emulated host)"
	cat > /usr/local/bin/.cc-retry <<'RETRY_EOF'
#!/bin/sh
real="$1"; shift
attempt=0
while :; do
	err="$(mktemp)"
	"$real" "$@" 2>"$err"
	rc=$?
	cat "$err" >&2
	if [ $rc -eq 0 ]; then rm -f "$err"; exit 0; fi
	if [ $attempt -lt 3 ] && { [ $rc -ge 128 ] || [ $rc -eq 4 ] \
			|| grep -q "internal compiler error" "$err"; }; then
		attempt=$((attempt + 1))
		echo "cc-retry: $real died (rc=$rc), attempt $attempt" >&2
		rm -f "$err"
		continue
	fi
	rm -f "$err"
	exit $rc
done
RETRY_EOF
	chmod +x /usr/local/bin/.cc-retry
	for tool in gcc cc gcc-11; do
		printf '#!/bin/sh\nexec /usr/local/bin/.cc-retry /usr/bin/gcc-11 "$@"\n' \
			> "/usr/local/bin/$tool"
		chmod +x "/usr/local/bin/$tool"
	done
	for tool in g++ c++ g++-11; do
		printf '#!/bin/sh\nexec /usr/local/bin/.cc-retry /usr/bin/g++-11 "$@"\n' \
			> "/usr/local/bin/$tool"
		chmod +x "/usr/local/bin/$tool"
	done
fi

# ---------------------------------------------------------------------------
log "Fetching RenkuOS source"
# ---------------------------------------------------------------------------
SRC_DIR="$WORK_DIR/renku"
if [ ! -d "$SRC_DIR/.git" ]; then
	# A full clone, tags included: the build derives its revision from
	# `git describe` against the hrev* tags, and a shallow clone has none.
	git clone "$RENKU_REPO" "$SRC_DIR"
fi
if [ ! -d buildtools/.git ]; then
	# RenkuOS has no buildtools fork; .github/toolchain.pin in its tree
	# points at upstream master, and so does this.
	git clone https://github.com/haiku/buildtools.git
fi

# Build the latest upstream source by default. Use RENKU_REF to reproduce a
# particular source revision.
if [ -z "${RENKU_REF:-}" ]; then
	RENKU_REF=main
	log "Following RenkuOS/Source main (latest upstream commit)"
fi

log "Checking out RenkuOS/Source ref: $RENKU_REF"
git -C "$SRC_DIR" fetch --tags origin
# A full clone already has the whole history, but GitHub refuses to serve an
# arbitrary commit SHA (as opposed to a branch/tag name) over the smart HTTP
# protocol even when asked for one it already holds. If the ref already
# resolves locally (true for any SHA reachable from history already fetched,
# e.g. by an earlier "main" fetch), skip the network fetch entirely; only
# fall back to it for a ref that is genuinely not local yet.
if git -C "$SRC_DIR" rev-parse --verify --quiet "$RENKU_REF^{commit}" >/dev/null; then
	TARGET_COMMIT="$(git -C "$SRC_DIR" rev-parse --verify "$RENKU_REF^{commit}")"
else
	git -C "$SRC_DIR" fetch origin "$RENKU_REF"
	TARGET_COMMIT="$(git -C "$SRC_DIR" rev-parse --verify FETCH_HEAD^{commit})"
fi
if [ "$(git -C "$SRC_DIR" rev-parse HEAD)" != "$TARGET_COMMIT" ]; then
	# Upstream master moves, and this tree carries the previous run's patches.
	# It is a work tree this script owns, so discard them before switching.
	git -C "$SRC_DIR" reset --hard --quiet
	git -C "$SRC_DIR" clean -fdq
	git -C "$SRC_DIR" checkout --quiet --detach "$TARGET_COMMIT"
fi

# determine_haiku_revision requires at least one reachable hrev* tag. A full
# RenkuOS clone has them (the nightly describes as hrev60072+N); this only
# guards against a clone made without tags.
if ! git -C "$SRC_DIR" describe --tags --match='hrev*' >/dev/null 2>&1; then
	log "No hrev* tag reachable from HEAD, adding a placeholder"
	git -C "$SRC_DIR" tag hrev99000 HEAD
fi

# ---------------------------------------------------------------------------
log "Applying VAIO P patches"
# ---------------------------------------------------------------------------
PATCH_FILE="$SCRIPT_DIR/vaio-p-patches.diff"
[ -f "$PATCH_FILE" ] || die "patch file not found: $PATCH_FILE"

if git -C "$SRC_DIR" apply --check --reverse "$PATCH_FILE" >/dev/null 2>&1; then
	log "Patches already applied, skipping"
else
	# -3 (three-way) rather than a plain apply: upstream main moves, so
	# hunks whose surrounding code merely shifted should merge on their own
	# instead of failing the whole build. It only leaves conflict markers when
	# a hunk genuinely disagrees with the tree -- usually because RenkuOS (or
	# the upstream it imports) fixed the same bug, in which case the RenkuOS
	# version wins and the hunk should be dropped, not re-derived. See
	# "Patch baseline" in AGENTS.md.
	if ! git -C "$SRC_DIR" apply -3 "$PATCH_FILE" 2>/tmp/vaio-p-apply.log; then
		cat /tmp/vaio-p-apply.log >&2
		git -C "$SRC_DIR" diff --name-only --diff-filter=U >&2 || true
		die "patch does not apply against this RenkuOS revision, even with a" \
			"three-way merge. The conflicting files are listed above (also" \
			"left in the working tree with conflict markers). See \"Patch" \
			"baseline\" in AGENTS.md next to this script: if RenkuOS already" \
			"carries the same fix, keep its version and drop the hunk;" \
			"otherwise re-derive it -- then regenerate the diff."
	fi
fi

# ---------------------------------------------------------------------------
log "Fetching packages the image injects as plain files"
# ---------------------------------------------------------------------------
# The patched build/jam/DefaultBuildProfiles drops these into /system/packages
# directly, looking for them in vaio-p-packages beside the source tree. They are
# not in the x86_gcc2 repository definition, so the build cannot fetch them
# itself and fails with "don't know how to make <file>" without them. Keep this
# list in step with vaioPExtraPackages, vaioPVideoPackages and
# vaioPCaRootPackages there.
#
# Each entry is "<base URL> <file> [<sha256>]". vim_x86 comes from HaikuPorts.
# So does ca_root_certificates: the x86_gcc2 build-packages snapshot still
# lists 2026_07_16, and that snapshot is keyed by the repository definition's
# checksum, so the image takes the current HaikuPorts bundle instead. It is the
# system's TLS trust store, so it is pinned by hash; when HaikuPorts replaces
# it, take the new file's SHA-256 from the repository's package checksum
# (package_repo list -v on its repo file) and update both lists.
# The rest are WebPositive's HTML5 video with H.264 on the GMA500
# (github.com/rainygirl/renkuos-webpositive-msvdx), from pkgman.rainygirl.com's
# x86_gcc2-webpositive repository; those are ours (vendor RENKU), so they are
# pinned by hash.
EXTRA_PACKAGES_DIR="$WORK_DIR/vaio-p-packages"
HAIKUPORTS_URL="https://eu.hpkg.haiku-os.org/haikuports/master/x86_gcc2/current/packages"
VIDEO_URL="https://pkgman.rainygirl.com/x86_gcc2-webpositive/packages"
EXTRA_PACKAGES=(
	"$HAIKUPORTS_URL vim_x86-9.1.1618-1-x86_gcc2.hpkg"
	"$HAIKUPORTS_URL ca_root_certificates-2026_10_20-1-any.hpkg cc29990aa003be971eefbc44a3c64096d4edad71ae6928a85c6876265ba3061c"
	"$VIDEO_URL haikuwebkit_x86-1.9.19-30-x86_gcc2.hpkg 4def17a893ef671669392913e61d7ca7c9b7385232f7965adbb04b7055ab05bc"
	"$VIDEO_URL msvdx_media_x86-1.0.0-4-x86_gcc2.hpkg 58fea6080d85113fdc280d9300fcbaa1d5b40dbbf1364c92580d30529f8b564b"
	"$VIDEO_URL msvdx_firmware-0.30-2-any.hpkg 9f710fd54eacd4aff55fed74788f44f93d125cba980d41ccab9872e942c80a23"
	"$VIDEO_URL webpositive_hwvideo-1.0.0-2-x86_gcc2.hpkg 74a6221ae1f3b1ce3b9b3dbc5be2cb8472e80bb5636f2be19626404a8100fcd4"
)
mkdir -p "$EXTRA_PACKAGES_DIR"
for entry in "${EXTRA_PACKAGES[@]}"; do
	read -r url package sha256 <<<"$entry"
	target="$EXTRA_PACKAGES_DIR/$package"
	# A package file starts with the "hpkg" magic; anything else is an error
	# page saved under the package's name.
	if [ -f "$target" ] && [ "$(head -c 4 "$target")" = "hpkg" ] \
		&& { [ -z "$sha256" ] \
			|| [ "$(sha256sum "$target" | cut -d' ' -f1)" = "$sha256" ]; }; then
		continue
	fi
	log "Downloading $package"
	wget -q -O "$target.part" "$url/$package" \
		|| die "could not download $package from $url" \
			"-- the repository may have replaced that version. Update the" \
			"filename here and in DefaultBuildProfiles."
	[ "$(head -c 4 "$target.part")" = "hpkg" ] \
		|| die "$package downloaded, but is not a package file"
	if [ -n "$sha256" ] \
		&& [ "$(sha256sum "$target.part" | cut -d' ' -f1)" != "$sha256" ]; then
		die "$package downloaded, but its SHA-256 is not the pinned one"
	fi
	mv "$target.part" "$target"
done

# The CA bundle's version is its Mozilla snapshot date. A pinned one quietly
# ages: warn once it is more than about six months old, so it gets bumped.
for entry in "${EXTRA_PACKAGES[@]}"; do
	read -r _ package _ <<<"$entry"
	case "$package" in
		ca_root_certificates-*)
			bundle_date="$(sed -E 's/^ca_root_certificates-([0-9]{4})_([0-9]{2})_([0-9]{2})-.*/\1-\2-\3/' <<<"$package")"
			bundle_epoch="$(date -u -d "$bundle_date" +%s 2>/dev/null)" || continue
			bundle_age_days=$(( ($(date -u +%s) - bundle_epoch) / 86400 ))
			if [ "$bundle_age_days" -gt 183 ]; then
				printf '\n\033[1;33mWARNING:\033[0m %s is %s days old; check HaikuPorts for a newer ca_root_certificates\n' \
					"$package" "$bundle_age_days" >&2
			fi
			;;
	esac
done

# Packages built here and kept in this repository, next to their patches:
# "<directory beside this script> <file> <sha256>". The image carries them in
# place of the HaikuPorts package of the same name (see vaioPWpaSupplicantPackages
# in DefaultBuildProfiles, which drops wpa_supplicant from the repository list
# for gcc2). Keep this list in step with it.
LOCAL_PACKAGES=(
	"wpa_supplicant wpa_supplicant-2.11.haiku.1.renku1-1-x86_gcc2.hpkg 92fd0a0aebc9f880e49036b9bce0cc98947a6d8a8350577cd275009588617bac"
)
for entry in "${LOCAL_PACKAGES[@]}"; do
	read -r dir package sha256 <<<"$entry"
	source_file="$SCRIPT_DIR/$dir/$package"
	[ -f "$source_file" ] || die "$source_file is missing (the Docker wrapper" \
		"copies it in beside this script)"
	[ "$(sha256sum "$source_file" | cut -d' ' -f1)" = "$sha256" ] \
		|| die "$source_file is not the pinned build (SHA-256 differs)"
	cmp -s "$source_file" "$EXTRA_PACKAGES_DIR/$package" \
		|| cp "$source_file" "$EXTRA_PACKAGES_DIR/$package"
done

# ---------------------------------------------------------------------------
log "Choosing an output directory that can hold extended attributes"
# ---------------------------------------------------------------------------
# Haiku's build stores BeOS file attributes -- what SetType, mimeset and
# friends write -- as Linux extended attributes on the built files. If the
# output tree sits on a filesystem that cannot hold them, every setxattr
# fails, and it fails *silently*: the build succeeds and produces an image
# whose files have lost their types.
#
# That is not hypothetical. Built on a macOS sparsebundle shared into Docker
# over virtiofs (which returns ENOTSUP for setxattr), the image shipped
# data/deskbar/menu_entries as text/plain instead of
# application/x-vnd.haiku-virtual-directory. Tracker then does not recognise
# it as a virtual directory, and the whole Deskbar leaf menu comes up reading
# "<Deskbar folder is empty>" on the booted system.
#
# So probe first, and refuse to build rather than ship a broken image.
xattr_works() {
	local dir="$1" probe rc
	mkdir -p "$dir" 2>/dev/null || return 1
	probe="$dir/.xattr-probe.$$"
	: > "$probe" 2>/dev/null || return 1
	setfattr -n user.haiku.probe -v ok "$probe" >/dev/null 2>&1
	rc=$?
	if [ $rc -eq 0 ]; then
		getfattr --only-values -n user.haiku.probe "$probe" >/dev/null 2>&1 || rc=1
	fi
	rm -f "$probe"
	return $rc
}

GENDIR="$WORK_DIR/generated.x86_gcc2h"

if xattr_works "$WORK_DIR"; then
	log "Output directory $GENDIR holds extended attributes"
else
	# XATTR_OUTPUT_DIR is where the Docker wrapper mounts a real Linux volume.
	XATTR_OUTPUT_DIR="${XATTR_OUTPUT_DIR:-/haiku-gen}"
	if xattr_works "$XATTR_OUTPUT_DIR"; then
		GENDIR="$XATTR_OUTPUT_DIR/generated.x86_gcc2h"
		log "$WORK_DIR cannot hold extended attributes; building in $GENDIR instead"
		check_free_space "$XATTR_OUTPUT_DIR"
	else
		die "neither $WORK_DIR nor $XATTR_OUTPUT_DIR supports extended" \
			"attributes." \
			"Haiku stores file types as xattrs, so building here would" \
			"silently produce an image with the wrong types (a Deskbar" \
			"menu reading \"<Deskbar folder is empty>\" is the usual" \
			"symptom)." \
			"Point XATTR_OUTPUT_DIR at a directory on a filesystem that" \
			"supports them -- with the Docker wrapper that is a named" \
			"volume, not the shared build volume."
	fi
fi

# ---------------------------------------------------------------------------
log "Building cross-tools (x86_gcc2 + x86)"
# ---------------------------------------------------------------------------
CROSS_TOOLS_READY=0
if [ -d "$GENDIR/cross-tools-x86_gcc2/bin" ] && [ -d "$GENDIR/cross-tools-x86/bin" ]; then
	CROSS_TOOLS_READY=1
fi

if [ "${SKIP_CROSS_TOOLS:-0}" = "1" ] && [ "$CROSS_TOOLS_READY" = "1" ]; then
	log "Cross-tools already present, skipping (SKIP_CROSS_TOOLS=1)"
else
	rm -rf "$GENDIR"
	mkdir -p "$GENDIR"
	(
		cd "$GENDIR"
		HOST_AWK="$(command -v gawk || command -v awk)" \
			"$SRC_DIR/configure" \
			--build-cross-tools x86_gcc2 \
			--build-cross-tools x86 \
			--cross-tools-source "$WORK_DIR/buildtools" \
			--distro-compatibility "$DISTRO_COMPATIBILITY" \
			--use-gcc-pipe -j"$JOBS"
	)
fi

# ---------------------------------------------------------------------------
# The cross-compilers run under the same emulation as the host ones, and they
# die the same way: `i586-pc-haiku-gcc: internal compiler error: Segmentation
# fault signal terminated program cc1plus`, on a different file every run. Jam
# re-runs only what failed, so a build does converge by being restarted over
# and over -- fifteen restarts of one image build, each losing a single
# object, is what prompted this. The wrappers from above are reused: the tool
# is moved aside once and replaced by a script that calls it through
# .cc-retry, so a signal death or an ICE is retried instead of failing the
# build. Driver-level wrapping covers cc1plus, as and collect2 alike, since
# each is a child of the driver.
# ---------------------------------------------------------------------------
if [ "${CC_RETRY:-0}" = "1" ] && [ -x /usr/local/bin/.cc-retry ]; then
	wrapped=0
	for tool in "$GENDIR"/cross-tools-*/bin/*-gcc "$GENDIR"/cross-tools-*/bin/*-g++ \
			"$GENDIR"/cross-tools-*/bin/*-c++; do
		[ -f "$tool" ] || continue
		[ -f "$tool.real" ] && continue
		mv "$tool" "$tool.real"
		printf '#!/bin/sh\nexec /usr/local/bin/.cc-retry "%s" "$@"\n' \
			"$tool.real" > "$tool"
		chmod +x "$tool"
		wrapped=$((wrapped + 1))
	done
	[ "$wrapped" -gt 0 ] && log "Wrapped $wrapped cross-compiler driver(s) for retry"
fi

# ---------------------------------------------------------------------------
log "Building jam"
# ---------------------------------------------------------------------------
JAM_BIN="$WORK_DIR/buildtools/jam/bin.linux$(uname -m | sed 's/x86_64/x86/;s/aarch64/arm/')/jam"
if [ ! -x "$JAM_BIN" ]; then
	(cd "$WORK_DIR/buildtools/jam" && make)
	JAM_BIN="$(find "$WORK_DIR/buildtools/jam" -maxdepth 1 -type d -name 'bin.*' \
		-exec test -x '{}/jam' ';' -print -quit)/jam"
fi
[ -x "$JAM_BIN" ] || die "jam build did not produce an executable, check the output above"

# ---------------------------------------------------------------------------
log "Building RenkuOS (jam -q $JAM_TARGET) -- this is the slow part"
# ---------------------------------------------------------------------------
export PATH="$(dirname "$JAM_BIN"):$PATH"
# Same label the RenkuOS nightly brands its images with. Exported rather than
# written to UserBuildConfig: the nightly workflow found that only the export
# reliably reaches jam.
export HAIKU_IMAGE_LABEL="$IMAGE_LABEL"

# OpenSSL in libbnetapi (HTTPS for pkgman, WebPositive, HaikuDepot) depends on
# the build profile. BuildFeatures turns the openssl feature on only when the
# profile has added the openssl3 package to the image, and only the nightly,
# release and minimum profiles do. A plain `jam haiku.hpkg` or `jam
# libbnetapi.so` therefore builds the no-ssl variant of libbnetapi and puts it
# into haiku.hpkg, which then no longer requires lib:libssl/lib:libcrypto. The
# objects of both variants live side by side (libnetapi/ssl, libnetapi/no-ssl),
# so a later image build does not rebuild anything on its own account -- and
# if haiku.hpkg is newer than everything it is made of, it ships as it is,
# without SSL. That happened in this tree on 2026-12-16. So: single targets
# are built under the profile ("@nightly-anyboot build <target>"), a haiku.hpkg
# without the OpenSSL requirements is removed before the image build, and the
# result is checked afterwards.
PACKAGE_TOOL="$GENDIR/objects/linux/$(uname -m)/release/tools/package/package"
HAIKU_HPKG="$GENDIR/objects/haiku/x86_gcc2/packaging/packages/haiku.hpkg"
haiku_hpkg_has_ssl() {
	LD_LIBRARY_PATH="$GENDIR/objects/linux/lib" "$PACKAGE_TOOL" list -i "$HAIKU_HPKG" \
		| grep -q 'requires: lib:libssl' \
	&& LD_LIBRARY_PATH="$GENDIR/objects/linux/lib" "$PACKAGE_TOOL" list -i "$HAIKU_HPKG" \
		| grep -q 'requires: lib:libcrypto'
}
if [ "$JAM_TARGET" = "@nightly-anyboot" ] && [ -f "$HAIKU_HPKG" ] && [ -x "$PACKAGE_TOOL" ] \
		&& ! haiku_hpkg_has_ssl; then
	log "haiku.hpkg was built without OpenSSL (outside the profile); removing it"
	rm -f "$HAIKU_HPKG"
fi

if [ "$JAM_TARGET" = "@nightly-anyboot" ]; then
	(cd "$GENDIR" && jam -q -j"$JOBS" @nightly-anyboot)
else
	(cd "$GENDIR" && jam -q -j"$JOBS" @nightly-anyboot build $JAM_TARGET)
fi

if [ "$JAM_TARGET" = "@nightly-anyboot" ]; then
	log "Checking that libbnetapi was built with OpenSSL"
	haiku_hpkg_has_ssl \
		|| die "haiku.hpkg does not require lib:libssl and lib:libcrypto:" \
			"libbnetapi was built without OpenSSL, and HTTPS would not work."
	SSL_CHECK_DIR="$(mktemp -d)"
	LD_LIBRARY_PATH="$GENDIR/objects/linux/lib" "$PACKAGE_TOOL" extract \
		-C "$SSL_CHECK_DIR" "$HAIKU_HPKG" lib/libbnetapi.so
	if ! readelf -d "$SSL_CHECK_DIR/lib/libbnetapi.so" | grep -q 'NEEDED.*libssl'; then
		rm -rf "$SSL_CHECK_DIR"
		die "libbnetapi.so in haiku.hpkg is not linked against libssl"
	fi
	rm -rf "$SSL_CHECK_DIR"
fi

if [ "$JAM_TARGET" != "@nightly-anyboot" ]; then
	log "Built target $JAM_TARGET -- no image was assembled"
	echo "Look for it under $GENDIR/objects"
	exit 0
fi

# ---------------------------------------------------------------------------
log "Done -- copying ISO to $OUTPUT_ISO"
# ---------------------------------------------------------------------------
ISO_SRC="$(find "$GENDIR" -maxdepth 1 -name '*anyboot*.iso' | head -1)"
[ -n "$ISO_SRC" ] && [ -f "$ISO_SRC" ] || die "expected an anyboot ISO in $GENDIR"
mkdir -p "$(dirname "$OUTPUT_ISO")"
cp "$ISO_SRC" "$OUTPUT_ISO"

log "Built: $OUTPUT_ISO ($(du -h "$OUTPUT_ISO" | cut -f1))"
echo "Write it to a USB stick with: sudo dd if=$OUTPUT_ISO of=/dev/rXXX bs=4m"

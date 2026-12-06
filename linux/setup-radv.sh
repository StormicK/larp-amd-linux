#!/usr/bin/env bash
# Makes a copy of Mesa's AMD Vulkan driver (RADV) with the L2 writeback deferred.
#
#   ./setup-radv.sh             build it (~1.5 GB, 5 to 15 minutes)
#   ./setup-radv.sh --check     say what there is, change nothing
#   ./setup-radv.sh --stock-default
#                 build the same, but off unless RADV_LAZY_L2_WRITEBACK=1
#
# Nothing system-wide is installed, replaced or changed: the driver lives in a
# folder of the user's data and reaches a game only through VK_DRIVER_FILES.
# Delete it to undo everything.
#
# The change (linux/patches/radv-lazy-l2-writeback.patch, eight hunks in two
# files, extracted from VIctory-xmem's patches/mesa.patch, GPL-3.0-or-later,
# with its unified-memory, aliasing, winsys and shader-compiler parts left
# out; provenance: linux/patches/README.md):
# a barrier whose source access is buffers may drop AC_BARRIER_INV_L2 where the
# card can keep the write in L2, and pays AC_BARRIER_WB_L2 once at the point
# where something really has to reach memory. It costs a coherence packet per
# flush before it; on a PCIe card, where the layer pushes thousands of small
# uploads a frame, it may pay for itself.
#
# The fork found it did more good than harm on Navi 3x and Navi 4x, with
# artefacts reported by one tester and none by another: so it is off by default
# upstream and this builds it ON. `--stock-default` builds it OFF, and
# RADV_LAZY_L2_WRITEBACK=0 turns it off without a rebuild either way.
#
# Needs an AMD Radeon with resizable BAR, and git, ninja, glslangValidator,
# flex, bison, pkg-config, python3 with meson (its own is fetched where the
# system has none), a C/C++ compiler, and the development files it names.
# MESA_SOURCE=<a clone or URL> takes the source from there.
set -euo pipefail

TAG=mesa-26.3.1
COMMIT=fec8830e9c94b1d67f3d8469467d5529fb2978cd # the one the hunks were checked against
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/common.sh"

REPO_ROOT="$(larp_repo_root)"
larp_load_config "$REPO_ROOT"

PATCH="$SCRIPT_DIR/patches/radv-lazy-l2-writeback.patch"
SOURCE="${MESA_SOURCE:-https://gitlab.freedesktop.org/mesa/mesa.git}"
WORK="${SETUP_WORK:-$LARP_LINUX_CACHE/radv-build}"
TARGET="${RADV_DIR:-$LARP_LINUX_DATA/radv-patched}"
larp_require_outside_repo SETUP_WORK "$WORK" "$REPO_ROOT" || exit 1
larp_require_outside_repo RADV_DIR "$TARGET" "$REPO_ROOT" || exit 1

CHECK=0 REVERSE_DEFAULT=0
for a in "$@"; do
  case "$a" in
    --check) CHECK=1 ;;
    --stock-default) REVERSE_DEFAULT=1 ;;
    -h | --help) sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//; /^$/d'; exit 0 ;;
    *) printf 'larp: unknown option: %s (--check, --stock-default)\n' "$a" >&2; exit 2 ;;
  esac
done

say()  { printf '%s\n' "== $*"; }
fail() { printf 'larp: %s\n' "$*" >&2; exit 1; }
[[ "$(uname -sm)" == "Linux x86_64" ]] || fail "this is for Linux on a 64-bit PC"
(( EUID != 0 )) || fail "start this as yourself: nothing here needs root"
[[ -f "$PATCH" ]] || fail "missing: linux/patches/radv-lazy-l2-writeback.patch"

# The expected default of the switch, as built: on unless RADV_LAZY_L2_WRITEBACK
# says otherwise, or the other way round with --stock-default.
want="$(grep -c 'on = !e || atoi(e)' "$PATCH" || true)"
(( want == 1 )) || fail "the patch is not the one this script knows: $PATCH"

# Biggest AMD card, and whether all of its memory is within the processor's reach.
card="" most=0 seen=0
for dev in "${SYS_DRM:-/sys/class/drm}"/card*/device; do
  [[ "$(cat "$dev/vendor" 2>/dev/null || true)" == 0x1002 ]] || continue
  total="$(cat "$dev/mem_info_vram_total" 2>/dev/null || echo 0)"
  (( total > most )) && { card="$dev"; most=$total; seen="$(cat "$dev/mem_info_vis_vram_total" 2>/dev/null || echo 0)"; }
done
bar=ok
if [[ -z "$card" ]]; then bar="no AMD Radeon was found: this driver is for AMD cards only"
elif (( seen < most )); then bar="resizable BAR is off (the processor reaches $((seen >> 20)) of $((most >> 20)) MB): turn on 'Above 4G Decoding' and 'Re-Size BAR Support' in the BIOS"
fi
[[ "$bar" == ok ]] && say "the card: $((most >> 20)) MB, all of it within reach"
[[ "$bar" == ok ]] || say "note: $bar"

STAMP="$COMMIT $(sha256sum < "$PATCH" | cut -c1-16) $( [[ $REVERSE_DEFAULT == 1 ]] && echo off || echo on )"
if [[ -f "$TARGET/larp-radv" ]] && [[ "$(cat "$TARGET/larp-radv")" == "$STAMP" ]] &&
   [[ -f "$TARGET/lib/libvulkan_radeon.so" && -f "$TARGET/share/vulkan/icd.d/radeon_icd.x86_64.json" ]]; then
  say "the patched driver is here already: $TARGET"; exit 0
fi
[[ -d "$TARGET" ]] && say "what is here is of another patch or Mesa" || say "no patched driver yet"
if [[ $CHECK == 1 ]]; then
  [[ $REVERSE_DEFAULT == 0 ]] || say "--stock-default: it would be built off unless RADV_LAZY_L2_WRITEBACK=1"
  say "to do: build $TAG with the L2 patch (about 1.5 GB, 5 to 15 minutes)"; exit 0
fi
[[ "$bar" == ok || "${ANY_CARD:-0}" == 1 ]] || fail "$bar (ANY_CARD=1 builds it anyway)"

missing=()
for t in git ninja glslangValidator flex bison pkg-config python3; do command -v "$t" >/dev/null || missing+=("$t"); done
command -v gcc >/dev/null || command -v clang >/dev/null || missing+=(gcc)
command -v g++ >/dev/null || command -v clang++ >/dev/null || missing+=(g++)
if command -v pkg-config >/dev/null; then
  for l in libdrm_amdgpu zlib libzstd libelf expat libudev wayland-client wayland-scanner x11 xcb xcb-randr \
           xcb-keysyms x11-xcb xcb-dri3 xcb-present xcb-shm xcb-sync xcb-xfixes xshmfence xrandr SPIRV-Tools; do
    pkg-config --exists "$l" || missing+=("$l")
  done
fi
(( ${#missing[@]} )) && fail "missing: ${missing[*]}
  Arch/CachyOS: sudo pacman -S --needed base-devel git ninja glslang python libdrm zlib zstd libelf expat \
                wayland libx11 libxcb xcb-util-keysyms libxshmfence libxrandr spirv-tools
  Fedora:       sudo dnf install git gcc gcc-c++ ninja-build glslang flex bison python3 libdrm-devel \
                zlib-devel libzstd-devel elfutils-libelf-devel expat-devel systemd-devel wayland-devel \
                libX11-devel libxcb-devel xcb-util-keysyms-devel libxshmfence-devel libXrandr-devel spirv-tools-devel
  Debian/Ubuntu: sudo apt install git build-essential ninja-build glslang-tools flex bison pkg-config \
                python3-venv libdrm-dev zlib1g-dev libzstd-dev libelf-dev libexpat1-dev libudev-dev \
                libwayland-dev libx11-dev libx11-xcb-dev libxcb1-dev libxcb-randr0-dev libxcb-keysyms1-dev \
                libxcb-dri3-dev libxcb-present-dev libxcb-shm0-dev libxcb-sync-dev libxcb-xfixes0-dev \
                libxshmfence-dev libxrandr-dev spirv-tools-dev"
mkdir -p "$WORK"
# The folder exists by now: `df` of a path that is not there says nothing, and
# the empty answer made this call the first run out of disk.
(( $(df -Pk "$WORK" | awk 'NR==2{print $4}') > 2000000 )) || fail "about 2 GB of disk are needed in $WORK"

# meson 1.5+ with mako and yaml: the system's, else fetched into the cache.
PY=python3
if ! python3 -c 'import mako, yaml, packaging' 2>/dev/null || ! command -v meson >/dev/null ||
   [[ "$(printf '%s\n' 1.5.0 "$(meson --version 2>/dev/null || echo 0)" | sort -V | head -1)" != 1.5.0 ]]; then
  PY="$WORK/venv/bin/python3"
  if ! "$PY" -c 'import mesonbuild, mako, yaml, packaging' 2>/dev/null; then
    say "meson, mako and pyyaml, into $WORK/venv"
    python3 -m venv "$WORK/venv" >"$WORK/venv.log" 2>&1 || fail "no venv (Debian: python3-venv): $WORK/venv.log"
    "$WORK/venv/bin/pip" install -q --disable-pip-version-check --only-binary=:all: \
      meson==1.12.1 mako==1.4.3 pyyaml==6.0.4 packaging==26.4 >>"$WORK/venv.log" 2>&1 || fail "pypi.org: $WORK/venv.log"
  fi
  export PATH="$WORK/venv/bin:$PATH"
fi

# The source: Mesa's own tag, into the cache. $TAG is the commit the hunks were
# checked against; if it is not that commit, nothing is built.
SRC="$WORK/$TAG"
if [[ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null || true)" != "$COMMIT" ]]; then
  say "Mesa's source, $TAG (about 60 MB)"
  rm -rf -- "${SRC:?}"; git init -q "$SRC"
  git -C "$SRC" fetch -q --depth 1 "$SOURCE" "refs/tags/$TAG" 2>"$WORK/fetch.log" ||
    fail "Mesa's source could not be had: $WORK/fetch.log"
  [[ "$(git -C "$SRC" rev-parse 'FETCH_HEAD^{commit}')" == "$COMMIT" ]] || fail "$TAG is not the commit expected: nothing was built"
  git -C "$SRC" checkout -q --detach "$COMMIT"
fi
git -C "$SRC" checkout -q -f "$COMMIT"
git -C "$SRC" clean -qfdx -e subprojects/packagecache

# The patch, in the tree: it is reset above first, so a patch that half-applied
# last time cannot add to itself. With --stock-default, the switch is written the
# other way round in the patch (same number of lines, so the offsets hold).
patch_file="$PATCH"
if [[ $REVERSE_DEFAULT == 1 ]]; then
  patch_file="$WORK/l2-off-by-default.patch"
  sed 's/^+      on = !e || atoi(e);$/+      on = e \&\& atoi(e);/' "$PATCH" >"$patch_file"
  grep -c '^+      on = e && atoi(e);$' "$patch_file" >/dev/null ||
    fail "the patch is not the shape this script expects: the default could not be turned the other way"
fi
git -C "$SRC" apply "$patch_file" 2>"$WORK/apply.log" || fail "the L2 patch does not fit $TAG: $WORK/apply.log"

say "building (5 to 15 minutes; the log: $WORK/build.log)"
BUILD="$WORK/build" STAGE="$WORK/stage"
rm -rf -- "${BUILD:?}" "${STAGE:?}"
{
  "$PY" -m mesonbuild.mesonmain setup "$BUILD" "$SRC" --prefix "$TARGET" --libdir lib --buildtype release -Db_ndebug=true \
      -Dvulkan-drivers=amd -Dgallium-drivers= -Dplatforms=x11,wayland -Dllvm=disabled \
      -Dgles1=disabled -Dgles2=disabled -Dopengl=false -Dgbm=disabled -Dglx=disabled -Degl=disabled \
      -Dvideo-codecs= -Dvulkan-layers= -Dtools= &&
  nice -n 10 ninja -C "$BUILD" -j "${JOBS:-$(nproc)}" &&
  DESTDIR="$STAGE" "$PY" -m mesonbuild.mesonmain install -C "$BUILD" --no-rebuild
} >"$WORK/build.log" 2>&1 </dev/null || fail "the build stopped: $(grep -iE 'error|not found' "$WORK/build.log" | tail -3 | tr '\n' ' ') (all of it: $WORK/build.log)"

NEW="$TARGET.new"
rm -rf -- "${NEW:?}"; mkdir -p "$NEW/lib" "$NEW/share/vulkan/icd.d"
cp -- "$STAGE$TARGET/lib/libvulkan_radeon.so" "$NEW/lib/"
[[ ! -d "$STAGE$TARGET/share/drirc.d" ]] || cp -r -- "$STAGE$TARGET/share/drirc.d" "$NEW/share/"
cp -- "$SRC/docs/license.rst" "$NEW/LICENSE-mesa.rst"
api="$(sed -nE 's/.*"api_version": *"([0-9.]+)".*/\1/p' "$STAGE$TARGET"/share/vulkan/icd.d/radeon_icd*.json | head -1 || true)"
printf '{\n  "ICD": { "api_version": "%s", "library_arch": "64", "library_path": "../../../lib/libvulkan_radeon.so" },\n  "file_format_version": "1.0.1"\n}\n' \
  "${api:-1.4.0}" > "$NEW/share/vulkan/icd.d/radeon_icd.x86_64.json"

say "a try: does it load, and is it the patched one?"
grep -qa RADV_LAZY_L2_WRITEBACK "$NEW/lib/libvulkan_radeon.so" || { rm -rf -- "${NEW:?}"; fail "the driver has no such switch: build went wrong"; }
python3 -I -c 'import ctypes,sys; ctypes.CDLL(sys.argv[1]).vk_icdGetInstanceProcAddr' "$NEW/lib/libvulkan_radeon.so" 2>"$WORK/try.log" ||
  { rm -rf -- "${NEW:?}"; fail "the built driver does not load; the one before is kept: $WORK/try.log"; }
if command -v vulkaninfo >/dev/null; then
  VK_DRIVER_FILES="$NEW/share/vulkan/icd.d/radeon_icd.x86_64.json" timeout 60 vulkaninfo --summary >"$WORK/try.log" 2>&1 || true
  grep -q 'deviceName.*RADV' "$WORK/try.log" || { rm -rf -- "${NEW:?}"; fail "the built driver finds no card: $WORK/try.log"; }
  grep -m1 'deviceName' "$WORK/try.log" | sed 's/^/   /'
fi
printf '%s\n' "$STAMP" > "$NEW/larp-radv"
[[ -d "$TARGET" ]] && {
  # One generation back is enough: each older copy is another 1.5 GB.
  find "$(dirname "$TARGET")" -mindepth 1 -maxdepth 1 -type d -name "$(basename "$TARGET").before-*" \
    -exec rm -rf -- {} + 2>/dev/null || true
  OLD="$TARGET.before-$(date +%Y%m%d-%H%M%S)"; mv -- "$TARGET" "$OLD"; say "the one before is kept: $OLD"
}
mv -- "$NEW" "$TARGET"
rm -rf -- "${BUILD:?}" "${STAGE:?}"

say "done: $TARGET"
printf '\nTo give it to the game, put this in %s:\n' "${LARP_LINUX_CONFIG:-$HOME/.config/larp/linux.env}"
printf '  VK_DRIVER_FILES="%s/share/vulkan/icd.d/radeon_icd.x86_64.json"\n' "$TARGET"
printf 'and run %s/run.sh as usual. Undo it: %s\n' "$SCRIPT_DIR" "rm -rf $TARGET"
[[ $REVERSE_DEFAULT == 1 ]] && printf 'Built OFF: RADV_LAZY_L2_WRITEBACK=1 turns it on.\n' || printf 'Built ON: RADV_LAZY_L2_WRITEBACK=0 is the stock driver behaviour.\n'

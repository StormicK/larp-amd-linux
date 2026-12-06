#!/usr/bin/env bash
# Makes a Proton whose wineserver finds memory views by address.
#
#   proton-patched = a COPY of Steam's Proton Experimental with two of its files
#   built again from Valve's own source:
#
#     files/bin/wineserver              patches/wineserver-view-tree.patch
#       A process's memory views are looked up in a red-black tree instead of
#       by walking a list. What a map or unmap of a section costs in the
#       wineserver goes down with it; the layer asks for thousands of them a
#       frame while the world streams (`crates/larp-gpu/src/vmcalls.rs`, which
#       counts 2,400 changes of mapping a frame and 1.5 s of processor time
#       inside a 3.6 s frame). The speed one.
#
#     files/lib/wine/x86_64-unix/ntdll.so
#                           patches/wine-placeholder-map-and-view-write-watch.patch
#       Two things. (a) A placeholder's blank memory is no longer made readable
#       and writable while a section is mapped over it, so a thread cannot read
#       zeros from memory that is there (`crates/larp-hle/src/modules/xmem.rs`
#       maps sections into placeholders: `MEM_RESERVE_PLACEHOLDER`,
#       `MapViewOfFile3`). (b) A write watch for mapped views, which Windows
#       does not have; the layer never asks for it (it deliberately leaves
#       `MEM_WRITE_WATCH` off placeholders), so (b) changes nothing here.
#
# Steam's own Proton is never touched. Delete the copy to undo it all.
#
#   ./setup-proton.sh            make it, or bring it up to Proton's version
#   ./setup-proton.sh --check    say what there is, change nothing
#   ./setup-proton.sh --no-ntdll wineserver only, if the ntdll patch will not fit
#
# Needs git, a C compiler, make, autoconf, flex, bison, about 4 GB of disk and
# 5 to 20 minutes. Takes the source from github.com/ValveSoftware/wine at the
# tag of the installed Proton; WINE_SOURCE=<a clone or URL> takes it from there.
#
# The patches are Valhalla/SlaktarnVI's (GPL-3.0-or-later,
# https://github.com/Slaktarn700/SlaktarnVI), kept here verbatim; they were made
# for Proton Experimental 11.0-20261112 and were checked against 11.0-20261203b
# too. Provenance and licenses: linux/patches/README.md.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/common.sh"

REPO_ROOT="$(larp_repo_root)"
larp_load_config "$REPO_ROOT"

PATCH_TREE="$SCRIPT_DIR/patches"
SOURCE="${WINE_SOURCE:-https://github.com/ValveSoftware/wine.git}"
WORK="${SETUP_WORK:-$LARP_LINUX_CACHE/proton-build}"
TARGET="${PROTON_PATCHED:-$LARP_LINUX_DATA/proton-patched}"
larp_require_outside_repo SETUP_WORK "$WORK" "$REPO_ROOT" || exit 1
larp_require_outside_repo PROTON_PATCHED "$TARGET" "$REPO_ROOT" || exit 1

CHECK=0 NO_NTDLL=0
for a in "$@"; do
  case "$a" in
    --check) CHECK=1 ;;
    --no-ntdll) NO_NTDLL=1 ;;
    -h | --help) sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//; /^$/d' ; exit 0 ;;
    *) printf 'larp: unknown option: %s (--check, --no-ntdll)\n' "$a" >&2; exit 2 ;;
  esac
done

say()  { printf '%s\n' "== $*"; }
fail() { printf 'larp: %s\n' "$*" >&2; exit 1; }

# Wine's view tree, in a built wineserver: a static function, so in its symbol
# table while the binary is not stripped; failing that, "not Steam's binary".
# (grep -c rather than grep -q: the whole stream is read, so the producer is not
# killed off by SIGPIPE, which `set -o pipefail` would count as a failure.)
patched_wineserver() {
  local bin="$1" stock="${2:-}"
  [[ -f "$bin" ]] || return 1
  if command -v nm >/dev/null && nm --defined-only "$bin" 2>/dev/null | grep -c init_view_tree >/dev/null; then return 0; fi
  [[ -n "$stock" && -f "$stock" ]] || return 0
  ! cmp -s "$bin" "$stock"
}
patched_ntdll() {
  local bin="$1"
  [[ -f "$bin" ]] || return 1
  # Not "Using kernel write watches": stock Wine's ntdll has that string too
  # (its own userfaultfd write watch). These two names are added by the patch.
  [[ -z "$(command -v strings)" ]] || strings -a "$bin" | grep -c kernel_writewatch_register_view >/dev/null
}

# Steam's Proton Experimental: the one whose tags these patches are for.
find_experimental() {
  local steam lib
  for steam in "$HOME/.local/share/Steam" "$HOME/.steam/root" "$HOME/.steam/steam" \
               "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam" \
               "$HOME/.var/app/com.valvesoftware.Steam/data/Steam" "$HOME/snap/steam/common/.local/share/Steam"; do
    [[ -d "$steam/steamapps" ]] || continue
    while IFS= read -r lib; do
      if [[ -x "$lib/steamapps/common/Proton - Experimental/files/bin/wineserver" ]]; then
        printf '%s\n' "$lib/steamapps/common/Proton - Experimental"; return 0
      fi
    done < <(printf '%s\n' "$steam"
             sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"$/\1/p' "$steam/steamapps/libraryfolders.vdf" 2>/dev/null)
  done
  return 1
}

FROM="${PROTON:-$(find_experimental || true)}"
[[ -n "$FROM" ]] || fail "Proton Experimental was not found: install it in Steam (Library, Tools, Proton Experimental) and start this again"
VERSION="$(cat "$FROM/version" 2>/dev/null || true)"
[[ "$VERSION" =~ experimental-([0-9.]+)-([0-9]{8}[a-z]?) ]] ||
  fail "not a Proton Experimental this can take (version: ${VERSION:-none}): $FROM"
TAG="experimental-wine-${BASH_REMATCH[1]}-${BASH_REMATCH[2]}"
patches=("$PATCH_TREE/wineserver-view-tree.patch")
[[ $NO_NTDLL == 1 ]] || patches+=("$PATCH_TREE/wine-placeholder-map-and-view-write-watch.patch")
for p in "${patches[@]}"; do [[ -f "$p" ]] || fail "missing: linux/patches/$(basename "$p")"; done
STAMP="$VERSION $(cat "${patches[@]}" | sha256sum | cut -c1-16)"

say "Steam's Proton: $FROM ($VERSION)"

# This version and these patches, already built here (or at the PROTONPATH the
# config already points at)? Then use it: a second copy is 2 GB for nothing.
# The stamp is the Proton version and the patches that went in, so a copy of
# another Proton or of other patches is built again (PROTON_PATCHED names the
# folder, if it should live somewhere else).
candidates=("$TARGET")
[[ -z "${PROTONPATH:-}" || "$PROTONPATH" == "$TARGET" ]] || candidates+=("$PROTONPATH")
for cand in "${candidates[@]}"; do
  [[ -f "$cand/proton" && "$(cat "$cand/larp-proton" 2>/dev/null)" == "$STAMP" ]] || continue
  patched_wineserver "$cand/files/bin/wineserver" "$FROM/files/bin/wineserver" || continue
  { [[ $NO_NTDLL == 1 ]] || patched_ntdll "$cand/files/lib/wine/x86_64-unix/ntdll.so"; } || continue
  say "the patched Proton is here already: $cand"
  say "wineserver: view tree; ntdll: $( [[ $NO_NTDLL == 1 ]] && echo 'asked for none' || echo 'placeholder fix' )"
  printf '\nTo use it, put this in %s:\n' "${LARP_LINUX_CONFIG:-$HOME/.config/larp/linux.env}"
  printf '  PROTONPATH="%s"\n' "$cand"
  printf 'and run %s/run.sh as usual. A value set in the shell wins over the file.\n' "$SCRIPT_DIR"
  exit 0
done
[[ -d "$TARGET" ]] && say "what is here is of another Proton or patch: building again" || say "no patched Proton yet"
if [[ $CHECK == 1 ]]; then say "to do: build Wine's $TAG with the patches"; exit 0; fi

missing=()
for tool in git make flex bison autoconf; do command -v "$tool" >/dev/null || missing+=("$tool"); done
command -v gcc >/dev/null || command -v clang >/dev/null || missing+=(gcc)
if (( ${#missing[@]} )); then
  fail "missing: ${missing[*]}
  Arch/CachyOS: sudo pacman -S --needed base-devel git flex bison autoconf
  Fedora:       sudo dnf install git gcc make flex bison autoconf
  Debian/Ubuntu: sudo apt install git build-essential flex bison autoconf"
fi
mkdir -p "$WORK"
(( $(df -Pk "$WORK" | awk 'NR==2{print $4}') > 5000000 )) ||
  fail "about 5 GB of disk are needed for the build: $WORK"

SRC="$WORK/$TAG"
if [[ ! -f "$SRC/.larp-whole" ]]; then
  say "Wine's source, $TAG (about 400 MB)"
  rm -rf -- "${SRC:?}"
  git clone --quiet --depth 1 -b "$TAG" "$SOURCE" "$SRC" 2>"$WORK/clone.log" ||
    fail "Wine's source for this Proton ($TAG) could not be had (network, or Valve has no such tag): $WORK/clone.log"
  touch "$SRC/.larp-whole"
fi
git -C "$SRC" checkout --quiet -f . && git -C "$SRC" clean -qfdx -e .larp-whole
git -C "$SRC" apply --check "${patches[0]}" 2>"$WORK/apply.log" ||
  fail "the wineserver patch does not fit this Proton ($TAG): it is newer than the patch. Please report it with this line."
git -C "$SRC" apply "${patches[0]}"
ntdll=1
if [[ $NO_NTDLL == 1 ]]; then
  ntdll=0
elif git -C "$SRC" apply --check "${patches[1]}" 2>>"$WORK/apply.log"; then
  git -C "$SRC" apply "${patches[1]}"
else
  ntdll=0; say "the ntdll patch does not fit this Proton: left out (--no-ntdll, or report it)"
fi

say "building (5 to 20 minutes; the log: $WORK/build.log)"
BUILD="$WORK/build-$TAG"
rm -rf -- "${BUILD:?}"; mkdir -p "$BUILD"
(
  cd "$SRC" && { [[ -x ./autogen.sh ]] && ./autogen.sh || autoreconf -f; }
  cd "$BUILD" && "$SRC/configure" --enable-win64 --without-mingw --without-x --without-freetype --without-gstreamer \
    --without-wayland --without-vulkan --without-opengl --without-alsa --without-pulse --without-cups --without-sane \
    --without-gphoto --without-v4l2 --without-pcap --without-usb --without-unwind --without-krb5 --without-gssapi \
    --without-netapi --without-sdl --without-capi --without-dbus --without-ffmpeg
  nice -n 10 make -j"$(nproc)" server/wineserver
  [[ $ntdll == 0 ]] || nice -n 10 make -j"$(nproc)" dlls/ntdll/ntdll.so
) >"$WORK/build.log" 2>&1 || fail "the build stopped: $(tail -3 "$WORK/build.log" | tr '\n' ' ') (all of it: $WORK/build.log)"

NEW="$TARGET.new"
say "the copy of Proton (about 2 GB)"
rm -rf -- "${NEW:?}"; mkdir -p "$(dirname "$TARGET")"
cp -a --reflink=auto "$FROM" "$NEW"
put() { # <built> <in the copy>
  [[ -f "$2" ]] || fail "not where it was in this Proton: $2"
  # The copy is fresh, so `.orig` is always Steam's file: kept beside the
  # patched one, so what Steam had stays visible.
  cp --reflink=auto "$2" "$2.orig"
  cp -- "$1" "$2"; chmod 755 "$2"
}
put "$BUILD/server/wineserver" "$NEW/files/bin/wineserver"
[[ $ntdll == 0 ]] || put "$BUILD/dlls/ntdll/ntdll.so" "$NEW/files/lib/wine/x86_64-unix/ntdll.so"
patched_wineserver "$NEW/files/bin/wineserver" || fail "the built wineserver has no view tree: build went wrong"

say "a try: does it start?"
TRY="$(mktemp -d "$WORK/try.XXXX")"
if ! STEAM_COMPAT_DATA_PATH="$TRY" STEAM_COMPAT_CLIENT_INSTALL_PATH="${STEAM_COMPAT_CLIENT_INSTALL_PATH:-$HOME/.local/share/Steam}" \
     SteamAppId=0 SteamGameId=0 timeout 300 python3 "$NEW/proton" run cmd /c "echo larp-ok" >"$WORK/try.log" 2>&1 ||
   ! WINEPREFIX="$TRY/pfx" WINEDEBUG=-all timeout 120 "$NEW/files/bin/wine" cmd /c "echo larp-ok" 2>>"$WORK/try.log" | grep -c larp-ok >/dev/null; then
  rm -rf -- "${NEW:?}" "${TRY:?}"
  fail "the built Proton does not start; Steam's is used as before: $WORK/try.log"
fi
WINEPREFIX="$TRY/pfx" timeout 30 "$NEW/files/bin/wineserver" -k >/dev/null 2>&1 || true
rm -rf -- "${TRY:?}"
printf '%s\n' "$STAMP" > "$NEW/larp-proton"
if [[ -d "$TARGET" ]]; then
  # One generation back is enough: each older copy is another 2 GB.
  find "$(dirname "$TARGET")" -mindepth 1 -maxdepth 1 -type d -name "$(basename "$TARGET").before-*" \
    -exec rm -rf -- {} + 2>/dev/null || true
  OLD="$TARGET.before-$(date +%Y%m%d-%H%M%S)"; mv -- "$TARGET" "$OLD"; say "the one before is kept: $OLD"
fi
mv -- "$NEW" "$TARGET"
rm -rf -- "${BUILD:?}"
say "done: $TARGET"
printf '\nPut this in %s (or comment the line there out and set it):\n' "${LARP_LINUX_CONFIG:-$HOME/.config/larp/linux.env}"
printf '  PROTONPATH="%s"\n' "$TARGET"
printf 'Undo it: %s (Steam update its own copy; this one stays until you run this again).\n' "rm -rf $TARGET"

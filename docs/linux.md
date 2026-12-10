# Running larp on Linux (Proton / Wine)

`larp.exe` compiles on Linux as a Windows `x86_64-pc-windows-msvc` binary via `cargo-xwin`, then runs through `umu-launcher` and Steam Proton (`vkd3d-proton`).

## Proprietary and Copyrighted Files

This repository contains **zero** game files, Windows system DLLs, MSVC/Windows SDK redistributables, or GPU vendor binaries. You must supply your own:

- **Game files**: your own Xbox Series title directory (for example, `game_scarlett_master.exe` and its archives).
- **Proton**: installed locally through Steam (`Proton - Experimental` recommended).
- **Windows cross-compilation SDK**: downloaded locally at build time by `cargo-xwin` into your user cache (never committed to the repo).
- **Native `d3dcompiler_47.dll`**: fetched locally into your Proton prefix at setup time via `winetricks` (`linux/setup.sh`). If winetricks installs the known 2013 version, setup upgrades its 64-bit DLL from Microsoft's Windows SDK because it cannot compile shader model 5.1.
- **Optional NVIDIA DLSS / AMD FSR DLLs**: `nvngx_dlssg.dll` / `nvngx_dlssd.dll` come from your installed NVIDIA driver's Wine directory, while `nvngx_dlss.dll` (or AMD FidelityFX DLLs) must be supplied from your own game or SDK copy.

Runtime caches, saves, logs, and the Proton prefix are always kept outside the repository because of `.larp-root` (`~/.local/share/larp` and `~/.cache/larp` by default, or `LARP_HOME` if configured).

---

## Requirements

### Nix / NixOS (`devenv`, `direnv`, or `nix develop`)

The included [devenv.nix](../devenv.nix), [devenv.yaml](../devenv.yaml), [.envrc](../.envrc), and [flake.nix](../flake.nix) provide every non-Rust build and runtime dependency (`cargo-xwin`, unwrapped `clang-cl`, `lld-link`, `dxc`, `umu-run`, `winetricks`, `cabextract`, `shellcheck`). `devenv` additionally defines the `larp-build`, `larp-setup`, `larp-run`, and `larp-check` commands; the flake provides the same packages only. Neither provides `rustup` itself, so you need `rustup` on `PATH` with the toolchain from [rust-toolchain.toml](../rust-toolchain.toml) and `x86_64-pc-windows-msvc`:

```bash
rustup toolchain install 1.98.1 --profile minimal --target x86_64-pc-windows-msvc
```

Choose whichever workflow you prefer:

- **`devenv`**: run `devenv shell` in the repository root, or invoke the bundled commands (`larp-build`, `larp-setup`, `larp-run`, `larp-check`).
- **`direnv`**: run `direnv allow` once so entering the repository directory loads `devenv` automatically (falling back to `use flake` when `devenv` is not installed).
- **`nix develop` / scripts directly**: `build.sh`, `setup.sh`, and `run.sh` automatically enter `nix develop` when `nix` is installed and one of their tools is missing (set `LARP_NO_NIX_AUTO=1` to disable). `setup-radv.sh` and `setup-proton.sh` need packages the shells do not carry (Mesa's build dependencies, `autoconf`, `flex`, `bison`); they print the distro line for whatever is missing instead.

### Arch / Fedora / Debian & Ubuntu

Install the cross-compile and Proton runtime dependencies with your package manager:

- **Arch Linux**: `pacman -S clang lld llvm cargo-xwin directx-shader-compiler umu-launcher winetricks cabextract wine`
- **Fedora**: `dnf install clang lld llvm cargo-xwin directx-shader-compiler umu-launcher winetricks cabextract wine`
- **Debian / Ubuntu**: install `clang`, `lld`, `llvm`, `winetricks`, `cabextract`, `wine`, `umu-launcher` (or Steam runtime), `cargo install cargo-xwin`, and `dxc` from the DirectXShaderCompiler releases.
- **All distros**: install the pinned Rust target via `rustup toolchain install 1.98.1 --profile minimal --target x86_64-pc-windows-msvc`.

`wine` is only needed by `linux/setup.sh`, which runs `winetricks -q d3dcompiler_47` against the Proton prefix to install Microsoft's native shader compiler; it is never used to run the title.

Install **Proton - Experimental** through Steam (or set `PROTONPATH=/path/to/proton`). On X11/Wayland multi-GPU systems (e.g., Intel/AMD iGPU + discrete NVIDIA), ensure Vulkan ICDs are installed for your discrete GPU.

### What the first run needs

- **Steam with Proton - Experimental**, started once, so its `version` file exists. `linux/setup.sh` and `linux/run.sh` find it through Steam's `libraryfolders.vdf`; a different Proton is selected with `PROTONPATH`.
- **Network on the first launch**: `umu-run` fetches the Steam Linux Runtime container the first time it runs.
- **Disk**: about 1.5–2 GB for a `radv-build`, 5 GB plus a 2 GB Proton copy for `proton-build`, and the shader/pipeline caches under `$LARP_LINUX_CACHE` after the first launch.
- **For the RADV build only**: an AMD Radeon with resizable BAR (`Above 4G Decoding` and `Re-Size BAR Support` in the BIOS); `--check` says whether the card qualifies.

---

## Quickstart

1. **Cross-compile `larp.exe` and replacement DXIL shaders:**

   ```bash
   ./linux/build.sh --install-toolchain
   ```

   Pass `--diag` for diagnostics builds or `--tracy` for Tracy builds.

2. **Prepare runtime directories, Proton prefix, native `d3dcompiler_47.dll`, and NVIDIA DLSS links:**

   ```bash
   ./linux/setup.sh
   ```

   If using NVIDIA DLSS upscaling, pass `--dlss-dir /path/to/folder/with/nvngx_dlss.dll` (or copy `nvngx_dlss.dll` into `~/.local/share/larp/dlss/`). Run `./linux/setup.sh --check` at any time for a read-only status summary.

3. **Launch the title:**

   ```bash
   ./linux/run.sh /path/to/game/game_scarlett_master.exe
   ```

   Full output is written to `play.log` inside your data directory and streamed to the terminal (`--no-tail` disables streaming; `--dry-run` skips `--execute`).

   On a card below ~12 GB, do what `series-s.cmd` does on Windows by passing the
   console profile and budget to `larp.exe` after `--` (without `--`, `run.sh`
   reads a bare `--stream-budget` as its own option):

   ```bash
   ./linux/run.sh /path/to/game/game_scarlett_master.exe -- --console series-s --stream-budget 2500
   ```

---

## Persistent Configuration (`~/.config/larp/linux.env`)

Copy [linux/config.example.env](../linux/config.example.env) to `~/.config/larp/linux.env` to store your local game path, custom data directory (`LARP_HOME`), Proton path, or preferred `LARP_*` defaults without modifying tracked files:

```bash
mkdir -p ~/.config/larp
cp linux/config.example.env ~/.config/larp/linux.env
```

Once configured, you can start the game simply with:

```bash
./linux/run.sh
```

`linux/run.sh` automatically exposes non-standard directories (and any resolved symlink targets, such as external DLSS DLLs) to Proton's `steamrt4` container via `PRESSURE_VESSEL_FILESYSTEMS_RW`; paths under `/usr`, `/home`, `/tmp`, and `/nix` are already visible there, and a `VK_DRIVER_FILES` directory outside the data directory is added as well.

`linux/run.sh` also sets these unless you set them yourself (put yours in `linux.env`): `LARP_FRAME_RATE=60` (the title's frame-rate cap), `LARP_PRELOAD_THREADS` (¾ of your cores, clamped 4–18), `LARP_DSTORAGE_WORKERS` (⅔ of your cores, clamped 4–16), `LARP_DSTORAGE_STAGING_MB=128`, `LARP_DSTORAGE_CACHE_GB=64`, `LARP_CACHE_DIR`, `LARP_DATA_DIR`, `VKD3D_CONFIG=pipeline_library_app_cache`, `GAMEID=umu-default`, and on NVIDIA with `nvngx_dlss.dll` present `LARP_DLSS_PATH`, `LARP_UPSCALER=dlss`, `LARP_UPSCALER_SCALE=balanced`, and `LARP_REFLEX=boost` (plus frame generation when `nvngx_dlssg.dll` is linked).

### Script options

All five scripts take `--help`. `setup.sh`, `setup-radv.sh`, and `setup-proton.sh` also take `--check`, which prints a read-only status summary (it changes nothing, and exits 0 even when something is missing); `build.sh --check-deps` only reports whether the build tools are there, and exits non-zero when one is missing.

| Script | Options |
|---|---|
| `build.sh` | `--diag`, `--tracy` (one of them), `--install-toolchain`, `--check-deps`, `-- <cargo args>` |
| `setup.sh` | `--check`, `--dlss-dir <dir>`, `--skip-d3dcompiler`, `--force-d3dcompiler` |
| `run.sh` | `--dry-run`, `--setup`, `--profile release\|diag\|tracy`, `--gpu auto\|nvidia\|amd`, `--no-tail`, `--print-env`, `-- <larp.exe args>` |
| `setup-radv.sh` | `--check`, `--stock-default` |
| `setup-proton.sh` | `--check`, `--no-ntdll` |

---

## Optional: the patched RADV driver and patched Proton

Two opt-in stacks, both for AMD. Each builds from upstream source into **your**
data directory, changes nothing system-wide, and is removed by deleting one
folder. Neither is needed to play; both are performance work measured on AMD
cards. The patches themselves, with their provenance and licenses, are in
[`linux/patches/README.md`](../linux/patches/README.md).

| Script | What it builds | Where it lands | Cost | Switch it on with |
|---|---|---|---|---|
| `./linux/setup-radv.sh` | Mesa 26.3.1's RADV plus `linux/patches/radv-lazy-l2-writeback.patch`: a buffer barrier may keep its write in L2 and pay the writeback once, at the next flush | `~/.local/share/larp/radv-patched` (`RADV_DIR`) | 5–15 min, ~2 GB | `VK_DRIVER_FILES="$HOME/.local/share/larp/radv-patched/share/vulkan/icd.d/radeon_icd.x86_64.json"` in `linux.env` |
| `./linux/setup-proton.sh` | a **copy** of Steam's Proton Experimental with `files/bin/wineserver` rebuilt from `linux/patches/wineserver-view-tree.patch` (memory views in a red-black tree) and, when it applies, `ntdll.so` from `linux/patches/wine-placeholder-map-and-view-write-watch.patch` | `~/.local/share/larp/proton-patched` (`PROTON_PATCHED`) | 5–20 min, ~5 GB build + 2 GB copy | `PROTONPATH="$HOME/.local/share/larp/proton-patched"` in `linux.env` |

Run `setup-proton.sh` first (it needs Steam's Proton Experimental installed and
started once, for its `version` file), then `setup-radv.sh`; paste the line each
script prints into `~/.config/larp/linux.env`, and launch with `./linux/run.sh`
as usual. Steam's own Proton is never modified: the copy is rebuilt whenever the
installed Proton's version or the patch files change, and the copy it replaces
is kept once as `<folder>.before-<timestamp>`.

- `--check` — say what is there, change nothing (both scripts).
- `--stock-default` — RADV: build the change **off**, on only with
  `RADV_LAZY_L2_WRITEBACK=1`. Without it the build is on, and
  `RADV_LAZY_L2_WRITEBACK=0` restores stock behaviour without a rebuild.
- `--no-ntdll` — Proton: `wineserver` only, if the ntdll patch does not fit.
- `MESA_SOURCE` / `WINE_SOURCE` — take the source from another clone or URL;
  `SETUP_WORK` — where the build tree goes (`$LARP_LINUX_CACHE/proton-build` or
  `$LARP_LINUX_CACHE/radv-build` by default); `PROTON_PATCHED` / `RADV_DIR` —
  where the built copy lands; `JOBS` — `ninja -j`; `ANY_CARD=1` — build the RADV
  driver without an AMD card, to check that it compiles.

The RADV build wants an AMD Radeon with resizable BAR ("Above 4G Decoding" and
"Re-Size BAR Support" in the BIOS) plus `git ninja glslangValidator flex bison
pkg-config python3` and the Mesa development libraries — the script prints the
exact `pacman`/`dnf`/`apt` line for whatever is missing. The Nix shells do not
carry those. Reports on the L2 patch differ (one tester saw artefacts, another
none): if the picture regresses, set `RADV_LAZY_L2_WRITEBACK=0` first, and
remove the `VK_DRIVER_FILES` line second.

---

## GPU & Driver Notes

### NVIDIA

- Enables `PROTON_FORCE_NVAPI=1`, `VKD3D_FILTER_DEVICE_NAME=NVIDIA`, `DXVK_FILTER_DEVICE_NAME=NVIDIA`, and a persistent NVIDIA GL shader cache (`__GL_SHADER_DISK_CACHE_PATH`) outside the repo.
- Enables `LARP_UPSCALER=dlss`, `LARP_UPSCALER_SCALE=balanced`, and `LARP_REFLEX=boost` when `nvngx_dlss.dll` is present, plus `LARP_FRAME_GENERATION=2x` (`LARP_FRAME_GENERATOR=dlss`) when `nvngx_dlssg.dll` is linked.
- `VKD3D_CONFIG=pipeline_library_app_cache` keeps compiled pipelines in `larp`'s own disk cache instead of duplicating them in `vkd3d-proton.cache`.

### AMD

- Defaults `AMD_VULKAN_ICD=RADV`.
- `linux/setup.sh` fetches AMD's signed FidelityFX DLLs (SDK v2.4.0: loader, FSR 4 upscaler, frame generation; SHA-256 checked) into `~/.local/share/larp/fsr/` (`--skip-fsr` to skip). `linux/run.sh` then sets `LARP_FSR_PATH` to that folder and enables FSR upscaling (`balanced`). A `LARP_FSR_PATH` of your own (a `Z:\...` Windows path) takes precedence.
- FSR 4 itself (not 3.1) and its ML frame generation need a Proton that reads `PROTON_FSR4_UPGRADE` and ships an `amdxc64.dll` exporting `UpdateFfxApiProviderEx` (GE-Proton 11, proton-cachyos). On AMD, when `PROTONPATH` is unset, the scripts pick the newest such Proton before Proton Experimental (which runs FSR 3.1 only) and `linux/run.sh` sets `PROTON_FSR4_UPGRADE=1`. The log's `runs=` on the `FSR: the title's upscaler context made` line says which version runs. Keep that Proton recent: GE-Proton 11-3 (July 2026) crashed RADV 26.2 in `vkCreateComputePipelines` right after host ray tracing started; GE-Proton 11-16 runs. `linux/tests/proton-selection.sh` tests this choice on fake Proton trees (no Steam or GPU needed); `larp-check` runs it. Frame generation: `LARP_FRAME_GENERATION=2x` with `LARP_FRAME_GENERATOR=fsr`.
- `LARP_AMD_GLASS_PREPASS=1` by default: the breakable-glass prepass is left out only for AMD's Windows compiler (`amdxc64`), which RADV is not.


### Known-good AMD setup (RX 9000, RADV, GE-Proton 11-15)

This is the configuration this fork was tested on (RX 9070 XT, RDNA 4, Mesa
26.3.1 RADV, GE-Proton 11-15). `linux.env`:

```bash
LARP_LINUX_GPU="amd"
PROTONPATH="$HOME/.local/share/Steam/compatibilitytools.d/GE-Proton11-15-x86_64"
VK_DRIVER_FILES="$HOME/.local/share/larp/radv-patched/share/vulkan/icd.d/radeon_icd.x86_64.json"
LARP_UPSCALER="fsr"
LARP_UPSCALER_SCALE="quality"
# FSR 4.1.2 flickers on camera movement here; 3.1.6 is clean. Unset to try FSR 4.
LARP_FSR_VERSION="3"
```

In the title's `settings.ini` (or the `F10` menu): `frame_generation = 2x`
and `frame_generator = fsr`. The signed FidelityFX SDK 2.4.0 frame
generation provider registers as 4.0.1; the layer falls back to its older
description form, so FSR frame generation runs without a Frame Generation
error.

Notes for this setup:

- **Do not set `LARP_NO_LIVE_QUADS`**: by default it now applies only to AMD
  under **Windows**. Under Proton/RADV the old form is used, so glass, lamps
  and reflections keep their colours. `LARP_NO_LIVE_QUADS=0` remains an
  equivalent explicit override; setting `all` under Wine gives rainbow
  colours on dithered/alpha-tested surfaces.
- `LARP_FSR_PATH` is set by `run.sh` when the FidelityFX loader is in
  `~/.local/share/larp/fsr`; it does not need to be in `linux.env`.
- `LARP_WINE_NO_SPARSE=0` is the default on AMD Wine/RADV; it does not need
  to be in `linux.env`.
- `LARP_STALL_S` is a debugging switch only (dumps every thread's stack on a
  stall); leave it out unless diagnosing a freeze.
- Switching back to the patched Proton (wineserver view tree + ntdll) means
  commenting the GE `PROTONPATH` line; FSR 4 then falls back to 3.1 (the
  patched Experimental does not carry FSR 4).
- **Anti-Lag 2 is available and off by default**: `F10 -> Frames -> Latency`
  or `LARP_ANTILAG2=1` (Windows AMD driver extension; it turns itself off
  while frame generation runs). On this GE-Proton setup it initializes via
  `amdxc64.dll` and logs `Anti-Lag 2 active`; no effect is measured.

---

## Screen Blanking

Gamepad input is not X or Wayland input, so the screensaver, DPMS or the desktop's idle timer can blank the screen in the middle of a game. While the game runs, `linux/run.sh` keeps it awake and leaves your settings as they were afterwards:

- **GNOME and KDE (Wayland or X11)**: holds a session inhibitor with `gnome-session-inhibit` or `kde-inhibit` (from `gnome-session` / `kde-cli-tools`) when it is installed; without it, or if it exits at once, the launcher says so. On KDE the launcher runs `kde-inhibit --power --screenSaver`, which asks Plasma to inhibit power management and the screensaver; whether this holds off the screensaver and suspend on Plasma 5.27 and 6 is not yet verified. To check, set short screen-lock and suspend timeouts, start the game, play with only a gamepad past both, and see whether the screen stays on and the machine stays awake.
- **X11 without a session inhibitor**: switches off the X server's screensaver and DPMS with `xset`, then restores the timeout and cycle that `xset q` reported (and re-enables DPMS only if it was enabled). This covers window managers without a desktop environment, but not idle daemons such as `xscreensaver`, `xautolock` or `xidlehook`, which keep their own timers. If the launcher is killed with `SIGKILL`, the next launch on that display restores the old settings (saved in `$XDG_RUNTIME_DIR`), also with `LARP_LINUX_INHIBIT_IDLE=0`; to restore the defaults by hand, run `xset s default +dpms`.
- gamescope (Steam Deck Game Mode) is left alone. Other Wayland compositors are not handled yet.

Set `LARP_LINUX_INHIBIT_IDLE=0` (environment or `linux.env`) to turn this off.

---

## First-Run Shader Pre-Warming & Controls

- **Two-stage pipeline pre-warming**: on a cold first launch, `larp` pre-warms roughly `~60,000` startup pipelines while holding title input on the landing screen (`Compiling pipelines` bar at the top). Press **Cross (`X`) / `A` / `Enter`** after input unlocks to start loading, which triggers a second render-phase batch (`~23,500` pipelines). Both batches cache to disk for fast subsequent launches.
- **Overlays & windowing**:
  - `F9`: Toggle performance overlay.
  - `F10`: Toggle live `larp` settings menu (writes to `settings.ini`).
  - `Alt+Enter`: Toggle borderless fullscreen (`LARP_DISPLAY_MODE=borderless` can also be used safely at startup).
- **Controllers & KB+M**: DualSense/DualShock 4 controllers work natively over Bluetooth/USB HID; once a controller button is pressed, keyboard-to-pad fallback steps aside automatically.

---

## Undoing a Setup (Uninstall)

Nothing is installed system-wide; every artefact is a folder you can delete.

| Remove | Deletes |
|---|---|
| `rm -rf ~/.local/share/larp` (`$LARP_LINUX_DATA`) | Proton prefix `pfx/`, `dlss/`, `play.log`, `data/`, and — if built — `radv-patched/` and `proton-patched/` |
| `rm -rf ~/.cache/larp` (`$LARP_LINUX_CACHE`) | pipeline and shader caches, `dstorage`, `images`, and the `radv-build`/`proton-build` trees (~7 GB after a build) |
| `rm -f ~/.config/larp/linux.env` | your saved paths and `LARP_*` defaults |
| `rm -rf target/` | build output (`target/x86_64-pc-windows-msvc/*/larp.exe`, `target/shader-replace`) |

Steam's own Proton is never modified. If you built the patched driver, the
`VK_DRIVER_FILES` line in `linux.env` is the only thing that points at it, so
delete that line too (or point it at the system ICD).

---

## Troubleshooting

- **NVIDIA clothing stretches into flickering spikes.** Try prefixing your usual `./linux/run.sh` command with `VKD3D_DISABLE_EXTENSIONS=VK_NV_raw_access_chains` for one run. If you already disable other extensions, keep those entries and add `VK_NV_raw_access_chains` to the list. On an RTX 5090 with `v1.3.1-linux-rc.3`, the spikes returned when the extension was re-enabled and disappeared again when disabled. [Same-scene comparisons in #4615](https://github.com/larpcity/larp/issues/4615#issuecomment-7580666968)
- **NVIDIA hang when changing graphics settings with MVFG 2x**. If the game hangs when you change global illumination in the world, start a fresh run with `LARP_FRAME_GENERATION=off` before your usual `./linux/run.sh` command. On v1.3.0-linux, an RTX 3060 12 GB using GE-Proton 11-16 kept rendering after lowering global illumination, both on its own and after lowering sun shadows. [Reporter’s two retests](https://github.com/larpcity/larp/issues/4761#issuecomment-7562090225)
- **Host ray tracing disabled / shader compile errors**: run `./linux/setup.sh` to install the native Microsoft `d3dcompiler_47.dll`. Wine's builtin may fail on `RWByteAddressBuffer::Load4`; the old 2013 Microsoft DLL can instead fail with `X3506: unrecognized compiler target 'cs_5_1'` or `vs_5_1`. Setup recognizes that exact old version and upgrades it to Windows SDK 10.0.28000.2705, saving the original as `d3dcompiler_47.dll.old-2013`. Other native DLL versions are left untouched. Check `play.log` for `host ray tracing: on` after starting the game; DLL presence alone does not confirm shader compilation.
- **`int3` / `0x80000003` crash at startup with custom resolution**: leave `LARP_RESOLUTION` unset on Series X builds. The title allocates a fixed 64 MiB 4K backbuffer arena and asserts if lower resolutions leave too much of that arena unused; `larp` scales the window automatically.
- **Blank/frozen window under X11 compositors (`picom`, etc.) or tiling WMs**: toggle fullscreen with your window manager or `Alt+Enter` so the compositor unredirects the swap chain window.
- **Debugging stalls or black frames**: launch with `LARP_STALL_S=5` (dumps all thread stacks on stalls) or `LARP_CAPTURE=/tmp/larp-capture` (saves presented PNGs), e.g. `LARP_STALL_S=5 ./linux/run.sh`.
- **Audio-related freezes / bisecting the CPU reverb**: the console DSP's convolution (reverb) runs on the calling title thread. `LARP_DSP=0` makes convolution streams write silence instead (the status block is still completed), which rules the reverb in or out without a rebuild. At start the log names each stream (`dsp: convolution stream … partitions=N`); a block over half its 21 ms budget logs `dsp: convolution block over half its 21 ms budget`, at most once a second.
- **Range-allocator hook (PR #709 trial, open upstream)**: the binary carries deebsy's #395 fix. On the known build it logs `hook: range allocator's slot ensure runs under the allocator's lock` and `hook: range allocator's free-node check rejects the -1 link`; on an unknown game build it logs `hook: none for this build (range allocator)` and runs unpatched. There is no environment switch; revert the commit to remove it.
- **Freezes that start after a while (the 30 s watchdog kill, `+0x2215c35`)**: run with `LARP_MEM_STATS=1` and compare the once-a-minute `memstats` line as the session ages: `shapes` (the placed views' shape table, cap 4,194,304), `view_entries`, `private_mb`, `free_mb`, and `card_used_mb`. A release build is enough; no diagnostics build is needed.
- **The patched driver is not used**: `./linux/setup-radv.sh --check` and `./linux/run.sh --print-env | grep VK_DRIVER_FILES` should name the same JSON. If `VK_DRIVER_FILES` points at a folder under your data directory, `run.sh` exposes that folder to the Steam runtime container; if it points somewhere else, add that directory to `PRESSURE_VESSEL_FILESYSTEMS_RW` yourself. Without a `RADV` line in `vulkaninfo --summary`, the system driver is still in use.
- **Black lighting, black RT shadows, or the picture the L2 patch made worse**: see `LARP_VIEW_HEAP` in [environment-variables.md](environment-variables.md) — the replacement shaders are compiled per descriptor-heap size, and forcing the wrong one renders black. For the RADV patch, set `RADV_LAZY_L2_WRITEBACK=0` first (no rebuild), then remove `VK_DRIVER_FILES`.
- **`setup-proton.sh` reports that the ntdll patch does not fit**: run it with `--no-ntdll`; the `wineserver` patch is the one that matters. A rebuilt copy replaces the previous one, keeping only one `<folder>.before-*` folder.

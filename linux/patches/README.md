# `linux/patches` — vendored third-party patches

Three patches, kept here verbatim except where noted. None of them is needed to
build or run `larp`; they patch the two parts of the Linux stack around it
(Mesa's RADV driver and Wine's `wineserver`/`ntdll`) and are applied by
`linux/setup-radv.sh` and `linux/setup-proton.sh` into a copy under your own data
directory. Nothing system-wide is changed.

Upstream projects and their licenses:

| File | Origin | Upstream license | Base it was checked against |
|---|---|---|---|
| `radv-lazy-l2-writeback.patch` | [VIctory-xmem](https://github.com/lobomfz/VIctory-xmem) `patches/mesa.patch`, its eight `l2_wb_pending` hunks | GPL-3.0-or-later (patch); Mesa files themselves MIT | Mesa `mesa-26.3.1`, commit `fec8830e9c94b1d67f3d8469467d5529fb2978cd` |
| `wineserver-view-tree.patch` | [Valhalla / SlaktarnVI](https://github.com/Slaktarn700/SlaktarnVI) `linux/wineserver-view-tree.patch` | GPL-3.0-or-later (patch); Wine files themselves LGPL-2.1-or-later | Proton Experimental `experimental-11.0-20261112`, checked on `11.0-20261203b` |
| `wine-placeholder-map-and-view-write-watch.patch` | same Valhalla / SlaktarnVI repository, same `linux/` directory | same | same |

**Modifications by this project:** only `radv-lazy-l2-writeback.patch` is a
subset — the unified-memory, aliasing, winsys and shader-compiler hunks of the
upstream Mesa patch were left out; the hunks kept are unmodified. The two Wine
patches are unmodified. `linux/setup-radv.sh --stock-default` rewrites one line
of the RADV patch *inside the build tree* (the switch's default) and never the
file in this repository.

What each one does, and why it is opt-in:

- **`radv-lazy-l2-writeback.patch`** — a barrier whose source access is buffers
  only may keep the write in L2 and pay `AC_BARRIER_WB_L2` once, at the point
  where something really has to reach memory. Built **on** by this project;
  `RADV_LAZY_L2_WRITEBACK=0` restores stock behaviour at run time, and
  `--stock-default` builds it off. Reports differ (one tester saw artefacts,
  another none), so it stays a switch.
- **`wineserver-view-tree.patch`** — memory views are looked up in a red-black
  tree instead of by walking a list, which is what a map or unmap of a section
  costs while the world streams (`crates/larp-gpu/src/vmcalls.rs`). The speed one.
- **`wine-placeholder-map-and-view-write-watch.patch`** — a placeholder's blank
  memory is no longer made readable and writable while a section is mapped over
  it, and a write watch for mapped views is added. The first is what
  `crates/larp-hle/src/modules/xmem.rs` relies on; the second is not used by
  `larp`. `--no-ntdll` builds the `wineserver` patch only.

Full license text of this repository (GPL-3.0): [`../../LICENSE`](../../LICENSE).
The scripts ship Mesa's own license next to the built driver
(`radv-patched/LICENSE-mesa.rst`).
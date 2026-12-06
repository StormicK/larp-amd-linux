//! `LARP_MEM_STATS=1`: one line a minute with the counters that grow over a
//! session, for a release run that is long enough to freeze:
//!
//! - `shapes`: the placed views' shape table (its cap is `SHAPES` in
//!   `descriptor.rs`; once full, new placed views fall back to the table
//!   under its lock);
//! - `view_entries`: the view table's entries;
//! - the process's private and working memory, the PC's free and committable
//!   memory;
//! - the card's use and the budget the layer goes by.
//!
//! Off unless asked for; one `K32GetProcessMemoryInfo`, one
//! `GlobalMemoryStatusEx` and one lock of the view table a minute.
use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

/// The process's working set and private (committed) bytes.
fn process_memory() -> (u64, u64) {
    use windows_sys::Win32::System::ProcessStatus::{
        K32GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS,
    };
    use windows_sys::Win32::System::Threading::GetCurrentProcess;
    let mut c = PROCESS_MEMORY_COUNTERS {
        cb: size_of::<PROCESS_MEMORY_COUNTERS>() as u32,
        ..Default::default()
    };
    // SAFETY: our own process and a sized structure.
    unsafe { K32GetProcessMemoryInfo(GetCurrentProcess(), &mut c, c.cb) };
    (c.WorkingSetSize as u64, c.PagefileUsage as u64)
}

/// The PC's physical memory free, and what is left to commit.
fn system_memory() -> (u64, u64) {
    use windows_sys::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};
    // SAFETY: plain data the call fills in.
    let mut m: MEMORYSTATUSEX = unsafe { std::mem::zeroed() };
    m.dwLength = size_of::<MEMORYSTATUSEX>() as u32;
    // SAFETY: a sized structure.
    unsafe { GlobalMemoryStatusEx(&mut m) };
    (m.ullAvailPhys, m.ullAvailPageFile)
}

pub(crate) fn maybe_log() {
    static ON: OnceLock<bool> = OnceLock::new();
    if !*ON.get_or_init(|| std::env::var_os("LARP_MEM_STATS").is_some_and(|v| v == "1")) {
        return;
    }
    static LAST: AtomicU64 = AtomicU64::new(0);
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let last = LAST.load(Ordering::Relaxed);
    if now.saturating_sub(last) < 60
        || LAST
            .compare_exchange(last, now, Ordering::Relaxed, Ordering::Relaxed)
            .is_err()
    {
        return;
    }
    let (shapes, view_entries) = crate::descriptor::shape_table();
    let (working, private) = process_memory();
    let (free, commit_left) = system_memory();
    let card = crate::cardmem::figures();
    let (card_used, card_budget) = card.map_or((0, 0), |f| (f.used, f.budget));
    tracing::info!(
        shapes,
        view_entries,
        private_mb = private >> 20,
        working_mb = working >> 20,
        free_mb = free >> 20,
        commit_left_mb = commit_left >> 20,
        card_used_mb = card_used >> 20,
        card_budget_mb = card_budget >> 20,
        "memstats"
    );
}

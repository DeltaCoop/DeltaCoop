//! Process helpers (Windows): list processes with their image path, terminate by pid, free disk space.
use std::path::{Path, PathBuf};
use windows_sys::Win32::Foundation::{CloseHandle, INVALID_HANDLE_VALUE};
use windows_sys::Win32::System::Diagnostics::ToolHelp::{CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W, TH32CS_SNAPPROCESS};
use windows_sys::Win32::System::Threading::{GetExitCodeProcess, OpenProcess, QueryFullProcessImageNameW, TerminateProcess, PROCESS_QUERY_LIMITED_INFORMATION, PROCESS_TERMINATE};

#[derive(Debug, Clone)]
pub struct Proc { pub pid: u32, pub name: String, pub image: Option<PathBuf> }

fn image_of(pid: u32) -> Option<PathBuf> {
    unsafe {
        let h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if h.is_null() { return None; }
        let mut buf = vec![0u16; 1024];
        let mut n = buf.len() as u32;
        let ok = QueryFullProcessImageNameW(h, 0, buf.as_mut_ptr(), &mut n);
        CloseHandle(h);
        if ok == 0 { return None; }
        Some(PathBuf::from(String::from_utf16_lossy(&buf[..n as usize])))
    }
}

/// Processes whose executable name matches one of `names` (case-insensitive, e.g. "DELTARUNE.exe").
pub fn find(names: &[&str]) -> Vec<Proc> {
    let mut out = Vec::new();
    unsafe {
        let snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if snap == INVALID_HANDLE_VALUE { return out; }
        let mut e: PROCESSENTRY32W = std::mem::zeroed();
        e.dwSize = std::mem::size_of::<PROCESSENTRY32W>() as u32;
        let mut ok = Process32FirstW(snap, &mut e);
        while ok != 0 {
            let len = e.szExeFile.iter().position(|&c| c == 0).unwrap_or(e.szExeFile.len());
            let name = String::from_utf16_lossy(&e.szExeFile[..len]);
            if names.iter().any(|n| n.eq_ignore_ascii_case(&name)) {
                out.push(Proc { pid: e.th32ProcessID, image: image_of(e.th32ProcessID), name });
            }
            ok = Process32NextW(snap, &mut e);
        }
        CloseHandle(snap);
    }
    out
}

pub fn is_under(p: &Path, root: &Path) -> bool {
    let a = p.to_string_lossy().to_lowercase().replace('/', "\\");
    let mut b = root.to_string_lossy().to_lowercase().replace('/', "\\");
    if !b.ends_with('\\') { b.push('\\'); }
    a.starts_with(&b)
}

/// DeltaCoop processes running from the launcher's own folders (managed game copy or packages).
/// The player's own DELTARUNE (Steam folder) is never included.
pub fn managed_running() -> Vec<Proc> {
    let roots = [crate::paths::deltacoop_root().join("Game"), crate::paths::launcher_dir().join("packages")];
    find(&["DELTARUNE.exe", "DeltaCoopSidecar.exe"])
        .into_iter()
        .filter(|p| p.image.as_ref().map(|i| roots.iter().any(|r| is_under(i, r))).unwrap_or(false))
        .collect()
}

pub fn terminate(pid: u32) -> bool {
    unsafe {
        let h = OpenProcess(PROCESS_TERMINATE, 0, pid);
        if h.is_null() { return false; }
        let ok = TerminateProcess(h, 1);
        CloseHandle(h);
        ok != 0
    }
}

pub fn free_bytes(dir: &Path) -> Option<u64> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Storage::FileSystem::GetDiskFreeSpaceExW;
    let mut d = dir.to_path_buf();
    while !d.exists() { if !d.pop() { return None; } }
    let w: Vec<u16> = d.as_os_str().encode_wide().chain(std::iter::once(0)).collect();
    let mut free = 0u64;
    let ok = unsafe { GetDiskFreeSpaceExW(w.as_ptr(), &mut free, std::ptr::null_mut(), std::ptr::null_mut()) };
    if ok != 0 { Some(free) } else { None }
}

/// True while the process exists and has not exited.
pub fn pid_alive(pid: u32) -> bool {
    unsafe {
        let h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if h.is_null() { return false; }
        let mut code = 0u32;
        let ok = GetExitCodeProcess(h, &mut code);
        CloseHandle(h);
        ok != 0 && code == 259 // STILL_ACTIVE
    }
}

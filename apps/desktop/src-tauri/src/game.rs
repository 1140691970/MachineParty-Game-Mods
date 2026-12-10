use std::{
    collections::BTreeSet,
    fs::{self, File},
    io::Read,
    path::{Path, PathBuf},
};

pub const STEAM_APP_ID: u32 = 4108000;
const PCK_MAGIC: &[u8; 4] = b"GDPC";

pub fn steam_validate_uri() -> String {
    format!("steam://validate/{STEAM_APP_ID}")
}

/// Launches Steam's integrity verification (`steam://validate/4108000`) for Machine Party.
pub fn open_steam_validate() -> Result<(), String> {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        use std::process::Command;
        const CREATE_NO_WINDOW: u32 = 0x08000000;
        let uri = steam_validate_uri();
        Command::new("cmd")
            .args(["/C", "start", "", &uri])
            .creation_flags(CREATE_NO_WINDOW)
            .spawn()
            .map_err(|_| "steamRepairFailed".to_string())?;
        Ok(())
    }
    #[cfg(not(windows))]
    {
        Err("steamRepairFailed".into())
    }
}

fn has_valid_pck_header(path: &Path) -> bool {
    let Ok(mut file) = File::open(path) else {
        return false;
    };
    let mut magic = [0u8; 4];
    file.read_exact(&mut magic).is_ok() && &magic == PCK_MAGIC
}

pub fn has_game_files(dir: &Path) -> bool {
    let exe = dir.join("Machine Party.exe");
    let pck = dir.join("Machine Party.pck");
    let exe_ok = fs::metadata(&exe).is_ok_and(|m| m.is_file() && m.len() > 0);
    exe_ok && pck.is_file() && has_valid_pck_header(&pck)
}

/// Returns the directory directly containing valid `Machine Party.exe` and `Machine Party.pck` (`GDPC`).
pub fn resolve_pck_dir(dir: &Path) -> Option<PathBuf> {
    if !dir.is_dir() {
        return None;
    }
    if has_game_files(dir) {
        return Some(dir.to_owned());
    }
    if dir
        .file_name()
        .is_some_and(|name| name.to_string_lossy().eq_ignore_ascii_case("mods"))
        && let Some(parent) = dir.parent()
        && has_game_files(parent)
    {
        return Some(parent.to_owned());
    }
    let copies = copy_directories(dir);
    if copies.len() == 1 {
        return Some(copies[0].clone());
    }
    // Support selecting steamapps/common directly by checking standard install folder names.
    let mut nested = Vec::new();
    for folder in ["party project", "Machine Party"] {
        let sub = dir.join(folder);
        if sub.is_dir() {
            nested.extend(copy_directories(&sub));
        }
    }
    (nested.len() == 1).then(|| nested[0].clone())
}

pub fn copy_directories(dir: &Path) -> Vec<PathBuf> {
    if has_game_files(dir) {
        return vec![dir.to_owned()];
    }
    let mut copies: Vec<_> = fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter(|entry| entry.file_type().is_ok_and(|kind| kind.is_dir()))
        .map(|entry| entry.path())
        .filter(|path| has_game_files(path))
        .collect();
    copies.sort();
    copies
}

/// Extracts quoted values for a VDF/ACF key (case-insensitive), handling escaped backslashes.
pub fn extract_vdf_values(content: &str, target_key: &str) -> Vec<String> {
    let mut values = Vec::new();
    for line in content.lines() {
        let mut tokens = Vec::new();
        let mut chars = line.chars().peekable();
        while let Some(ch) = chars.next() {
            if ch == '"' {
                let mut tok = String::new();
                while let Some(c) = chars.next() {
                    if c == '\\'
                        && let Some(&next) = chars.peek()
                        && (next == '\\' || next == '"')
                    {
                        tok.push(next);
                        chars.next();
                        continue;
                    }
                    if c == '"' {
                        break;
                    }
                    tok.push(c);
                }
                tokens.push(tok);
            }
        }
        if tokens.len() >= 2 && tokens[0].eq_ignore_ascii_case(target_key) {
            values.push(tokens[1].clone());
        }
    }
    values
}

#[cfg(windows)]
fn read_steam_registry_roots() -> Vec<PathBuf> {
    use std::os::windows::process::CommandExt;
    use std::process::Command;
    const CREATE_NO_WINDOW: u32 = 0x08000000;

    let queries = [
        (r"HKCU\Software\Valve\Steam", "SteamPath"),
        (r"HKLM\SOFTWARE\WOW6432Node\Valve\Steam", "InstallPath"),
        (r"HKLM\SOFTWARE\Valve\Steam", "InstallPath"),
    ];
    let mut roots = Vec::new();
    for (key, value) in queries {
        let Ok(out) = Command::new("reg")
            .args(["query", key, "/v", value])
            .creation_flags(CREATE_NO_WINDOW)
            .output()
        else {
            continue;
        };
        if !out.status.success() {
            continue;
        }
        let stdout = String::from_utf8_lossy(&out.stdout);
        for line in stdout.lines() {
            if let Some(pos) = line.find("REG_SZ") {
                let raw = line[pos + "REG_SZ".len()..].trim();
                if !raw.is_empty() {
                    let normalized = raw.replace('/', "\\");
                    let p = PathBuf::from(normalized);
                    if p.is_dir() {
                        roots.push(p);
                    }
                }
            }
        }
    }
    roots
}

#[cfg(not(windows))]
fn read_steam_registry_roots() -> Vec<PathBuf> {
    Vec::new()
}

fn push_unique_dir(
    found: &mut Vec<PathBuf>,
    seen_paths: &mut BTreeSet<String>,
    seen_ids: &mut Vec<file_id::FileId>,
    dir: PathBuf,
) {
    let canonical = fs::canonicalize(&dir).unwrap_or_else(|_| dir.clone());
    let key = canonical.to_string_lossy().to_ascii_lowercase();
    if !seen_paths.insert(key) {
        return;
    }
    #[cfg(windows)]
    {
        if let Ok(fid) = file_id::get_file_id(canonical.join("Machine Party.pck")) {
            if seen_ids.contains(&fid) {
                return;
            }
            seen_ids.push(fid);
        }
    }
    let _ = seen_ids;
    // Strip Windows verbatim prefix `\\?\` if canonicalize added one, for cleaner UI display.
    let display_path = {
        let s = canonical.to_string_lossy();
        if let Some(stripped) = s.strip_prefix(r"\\?\") {
            PathBuf::from(stripped)
        } else {
            canonical
        }
    };
    found.push(display_path);
}

fn collect_steam_library_roots(seen_libs: &mut Vec<PathBuf>) {
    let mut lib_keys = BTreeSet::new();
    let mut add_lib = |p: PathBuf| {
        if p.is_dir() {
            let norm = p.to_string_lossy().to_ascii_lowercase();
            if lib_keys.insert(norm) {
                seen_libs.push(p);
            }
        }
    };

    for steam in steamlocate::locate_all().unwrap_or_default() {
        add_lib(steam.path().to_path_buf());
        for library in steam.libraries().into_iter().flatten().flatten() {
            add_lib(library.path().to_path_buf());
        }
    }

    let reg_roots = read_steam_registry_roots();
    for reg_root in &reg_roots {
        add_lib(reg_root.clone());
        let vdf_path = reg_root.join("steamapps").join("libraryfolders.vdf");
        if let Ok(vdf) = fs::read_to_string(&vdf_path) {
            for lib_str in extract_vdf_values(&vdf, "path") {
                add_lib(PathBuf::from(lib_str));
            }
        }
    }
}

pub fn steam_installations() -> Vec<PathBuf> {
    let mut tier1 = Vec::new();
    let mut seen_paths = BTreeSet::new();
    let mut seen_ids = Vec::new();

    // Tier 1: Authoritative Steam appmanifest_4108000.acf via steamlocate and libraryfolders.vdf.
    for steam in steamlocate::locate_all().unwrap_or_default() {
        for library in steam.libraries().into_iter().flatten().flatten() {
            if let Some(Ok(info)) = library.app(STEAM_APP_ID) {
                let app_dir = library.resolve_app_dir(&info);
                for copy in copy_directories(&app_dir) {
                    push_unique_dir(&mut tier1, &mut seen_paths, &mut seen_ids, copy);
                }
            }
        }
    }

    let mut libraries = Vec::new();
    collect_steam_library_roots(&mut libraries);

    let manifest_name = format!("appmanifest_{STEAM_APP_ID}.acf");
    for lib in &libraries {
        let steamapps = lib.join("steamapps");
        if let Ok(acf) = fs::read_to_string(steamapps.join(&manifest_name)) {
            for installdir in extract_vdf_values(&acf, "installdir") {
                let app_dir = steamapps.join("common").join(installdir);
                for copy in copy_directories(&app_dir) {
                    push_unique_dir(&mut tier1, &mut seen_paths, &mut seen_ids, copy);
                }
            }
        }
    }

    // Never guess unrelated folders if Steam's authoritative manifest already located the game.
    if !tier1.is_empty() {
        return tier1;
    }

    // Tier 2: Check standard game folders inside discovered Steam libraries only.
    let mut tier2 = Vec::new();
    for lib in &libraries {
        let common = lib.join("steamapps").join("common");
        for folder in ["party project", "Machine Party"] {
            for copy in copy_directories(&common.join(folder)) {
                push_unique_dir(&mut tier2, &mut seen_paths, &mut seen_ids, copy);
            }
        }
    }
    if !tier2.is_empty() {
        return tier2;
    }

    // Tier 3: Last-resort drive scan ONLY if no Steam libraries could be located at all.
    #[cfg(windows)]
    if libraries.is_empty() {
        for drive in ['C', 'D', 'E', 'F', 'G', 'H'] {
            let roots = [
                format!("{drive}:\\Program Files (x86)\\Steam\\steamapps\\common"),
                format!("{drive}:\\Program Files\\Steam\\steamapps\\common"),
                format!("{drive}:\\Steam\\steamapps\\common"),
                format!("{drive}:\\SteamLibrary\\steamapps\\common"),
            ];
            for common in roots {
                let common_path = Path::new(&common);
                if !common_path.is_dir() {
                    continue;
                }
                for folder in ["party project", "Machine Party"] {
                    for copy in copy_directories(&common_path.join(folder)) {
                        push_unique_dir(&mut tier2, &mut seen_paths, &mut seen_ids, copy);
                    }
                }
            }
        }
    }

    tier2
}

#[cfg(windows)]
fn is_pid_still_active(pid: u32) -> bool {
    use windows_sys::Win32::Foundation::CloseHandle;
    use windows_sys::Win32::System::Threading::{
        GetExitCodeProcess, OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION,
    };

    // Windows STILL_ACTIVE constant (259).
    const STILL_ACTIVE: u32 = 259;

    unsafe {
        let handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if handle.is_null() {
            // If access is denied, fall back to executable file-lock verification.
            return true;
        }
        let mut exit_code: u32 = 0;
        let ok = GetExitCodeProcess(handle, &mut exit_code);
        CloseHandle(handle);
        ok != 0 && exit_code == STILL_ACTIVE
    }
}

#[cfg(windows)]
fn is_executable_locked(exe_path: &Path) -> bool {
    use std::fs::OpenOptions;
    use std::os::windows::fs::OpenOptionsExt;

    const ERROR_SHARING_VIOLATION: i32 = 32;
    match OpenOptions::new()
        .read(true)
        .write(true)
        .share_mode(0)
        .open(exe_path)
    {
        Ok(_) => false,
        Err(err) => err.raw_os_error() == Some(ERROR_SHARING_VIOLATION),
    }
}

#[cfg(windows)]
fn find_running_game_pids(pck_dir: &Path) -> Result<Vec<u32>, String> {
    use std::ffi::OsStr;
    use sysinfo::{ProcessRefreshKind, RefreshKind, System, UpdateKind};

    let target_exe = pck_dir.join("Machine Party.exe");
    let target_id = file_id::get_file_id(&target_exe).map_err(|_| "invalidGame".to_string())?;
    let target_canon = fs::canonicalize(&target_exe).ok();
    let self_pid = std::process::id();
    let mut exe_lock_checked: Option<bool> = None;

    let system = System::new_with_specifics(
        RefreshKind::nothing()
            .with_processes(ProcessRefreshKind::nothing().with_exe(UpdateKind::OnlyIfNotSet)),
    );

    let mut pids = Vec::new();
    for (&sys_pid, process) in system.processes() {
        let pid = sys_pid.as_u32();
        if pid == self_pid {
            continue;
        }
        if !process
            .name()
            .eq_ignore_ascii_case(OsStr::new("Machine Party.exe"))
        {
            continue;
        }
        if !is_pid_still_active(pid) {
            continue;
        }

        let matched = if let Some(exe) = process.exe() {
            file_id::get_file_id(exe).ok() == Some(target_id)
                || target_canon.as_ref().is_some_and(|t| {
                    fs::canonicalize(exe).ok().is_some_and(|p| {
                        p.to_string_lossy()
                            .eq_ignore_ascii_case(&t.to_string_lossy())
                    })
                })
        } else {
            // Without an accessible image path, only treat it as live when the target executable itself is share-locked.
            *exe_lock_checked.get_or_insert_with(|| is_executable_locked(&target_exe))
        };

        if matched {
            pids.push(pid);
        }
    }
    Ok(pids)
}

#[cfg(windows)]
pub fn is_game_running(pck_dir: &Path) -> Result<bool, String> {
    Ok(!find_running_game_pids(pck_dir)?.is_empty())
}

#[cfg(windows)]
pub fn close_running_game(pck_dir: &Path) -> Result<usize, String> {
    use std::os::windows::process::CommandExt;
    use std::process::Command;
    use std::thread;
    use std::time::Duration;
    use windows_sys::Win32::Foundation::CloseHandle;
    use windows_sys::Win32::System::Threading::{OpenProcess, PROCESS_TERMINATE, TerminateProcess};

    const CREATE_NO_WINDOW: u32 = 0x08000000;
    let pids = find_running_game_pids(pck_dir)?;
    if pids.is_empty() {
        return Ok(0);
    }

    for &pid in &pids {
        let mut terminated = unsafe {
            let handle = OpenProcess(PROCESS_TERMINATE, 0, pid);
            if handle.is_null() {
                false
            } else {
                let ok = TerminateProcess(handle, 1) != 0;
                CloseHandle(handle);
                ok
            }
        };
        if !terminated {
            terminated = Command::new("taskkill")
                .args(["/PID", &pid.to_string(), "/T", "/F"])
                .creation_flags(CREATE_NO_WINDOW)
                .status()
                .is_ok_and(|s| s.success());
        }
        let _ = terminated;
    }

    for _ in 0..15 {
        if find_running_game_pids(pck_dir)?.is_empty() {
            return Ok(pids.len());
        }
        thread::sleep(Duration::from_millis(100));
    }

    Err("closeGameFailed".to_string())
}

#[cfg(not(windows))]
pub fn is_game_running(_pck_dir: &Path) -> Result<bool, String> {
    Ok(false)
}

#[cfg(not(windows))]
pub fn close_running_game(_pck_dir: &Path) -> Result<usize, String> {
    Ok(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn write_fake_valid_game(dir: &Path) {
        fs::create_dir_all(dir).unwrap();
        fs::write(dir.join("Machine Party.exe"), b"MZexe").unwrap();
        fs::write(dir.join("Machine Party.pck"), b"GDPC\x03\x00\x00\x00").unwrap();
    }

    #[test]
    fn resolves_nested_party_project_windows_and_mods_parent() {
        let root = tempfile::tempdir().unwrap();
        let nested = root
            .path()
            .join("party project")
            .join("Machine Party_Windows");
        write_fake_valid_game(&nested);
        let mods_sub = nested.join("mods");
        fs::create_dir_all(&mods_sub).unwrap();

        assert_eq!(
            resolve_pck_dir(&root.path().join("party project")),
            Some(nested.clone())
        );
        assert_eq!(resolve_pck_dir(&nested), Some(nested.clone()));
        assert_eq!(resolve_pck_dir(&mods_sub), Some(nested));
    }

    #[test]
    fn rejects_non_gdpc_or_empty_files() {
        let root = tempfile::tempdir().unwrap();
        let bad = root.path().join("FakeGame");
        fs::create_dir_all(&bad).unwrap();
        fs::write(bad.join("Machine Party.exe"), b"MZexe").unwrap();
        fs::write(bad.join("Machine Party.pck"), b"NOT_A_PCK").unwrap();
        assert_eq!(resolve_pck_dir(&bad), None);

        let empty_exe = root.path().join("EmptyExe");
        fs::create_dir_all(&empty_exe).unwrap();
        fs::write(empty_exe.join("Machine Party.exe"), b"").unwrap();
        fs::write(empty_exe.join("Machine Party.pck"), b"GDPC\x03\x00\x00\x00").unwrap();
        assert_eq!(resolve_pck_dir(&empty_exe), None);
    }

    #[test]
    fn extracts_vdf_and_acf_values_accurately() {
        let vdf = r#"
        "libraryfolders"
        {
            "0"
            {
                "path"      "C:\\Program Files (x86)\\Steam"
            }
            "1"
            {
                "path"      "E:\\SteamLibrary"
            }
        }
        "#;
        assert_eq!(
            extract_vdf_values(vdf, "path"),
            vec![
                r"C:\Program Files (x86)\Steam".to_string(),
                r"E:\SteamLibrary".to_string()
            ]
        );

        let acf = r#"
        "AppState"
        {
            "appid"     "4108000"
            "installdir"    "party project"
        }
        "#;
        assert_eq!(
            extract_vdf_values(acf, "installdir"),
            vec!["party project".to_string()]
        );
    }

    #[test]
    fn steam_validate_uri_matches_app_id() {
        assert_eq!(steam_validate_uri(), "steam://validate/4108000");
    }

    #[test]
    fn is_game_running_returns_false_for_idle_valid_copy() {
        let root = tempfile::tempdir().unwrap();
        let game_dir = root.path().join("Machine Party_Windows");
        write_fake_valid_game(&game_dir);
        assert!(!is_game_running(&game_dir).unwrap());
        assert_eq!(close_running_game(&game_dir).unwrap(), 0);
    }
}

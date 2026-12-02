use std::{
    collections::BTreeSet,
    fs,
    path::{Path, PathBuf},
};

pub const STEAM_APP_ID: u32 = 4108000;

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

fn has_game_files(dir: &Path) -> bool {
    ["Machine Party.exe", "Machine Party.pck"]
        .iter()
        .all(|name| dir.join(name).is_file())
}

/// Returns the directory directly containing `Machine Party.exe` and `Machine Party.pck`.
pub fn resolve_pck_dir(dir: &Path) -> Option<PathBuf> {
    let copies = copy_directories(dir);
    (copies.len() == 1).then(|| copies[0].clone())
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

fn push_unique(found: &mut Vec<PathBuf>, seen: &mut BTreeSet<String>, dir: PathBuf) {
    let key = dir.to_string_lossy().to_ascii_lowercase();
    if seen.insert(key) {
        found.push(dir);
    }
}

pub fn steam_installations() -> Vec<PathBuf> {
    let mut games = Vec::new();
    let mut seen = BTreeSet::new();

    // 1. Primary: Steam libraries discovered via steamlocate (App ID 4108000 + common folders).
    for steam in steamlocate::locate_all().unwrap_or_default() {
        for library in steam.libraries().into_iter().flatten().flatten() {
            if let Some(Ok(info)) = library.app(STEAM_APP_ID) {
                let app_dir = library.resolve_app_dir(&info);
                for copy in copy_directories(&app_dir) {
                    push_unique(&mut games, &mut seen, copy);
                }
            }
            let common = library.path().join("steamapps").join("common");
            for folder in ["party project", "Machine Party"] {
                for copy in copy_directories(&common.join(folder)) {
                    push_unique(&mut games, &mut seen, copy);
                }
            }
        }
    }

    // 2. Fallback: scan standard Windows Steam library locations across drives C..H.
    #[cfg(windows)]
    {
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
                        push_unique(&mut games, &mut seen, copy);
                    }
                }
            }
        }
    }

    games
}

#[cfg(windows)]
pub fn is_game_running(pck_dir: &Path) -> Result<bool, String> {
    use std::ffi::OsStr;
    use sysinfo::{ProcessRefreshKind, RefreshKind, System, UpdateKind};

    let target_exe = pck_dir.join("Machine Party.exe");
    let target_id = file_id::get_file_id(&target_exe).map_err(|_| "invalidGame".to_string())?;
    let system = System::new_with_specifics(
        RefreshKind::nothing()
            .with_processes(ProcessRefreshKind::nothing().with_exe(UpdateKind::OnlyIfNotSet)),
    );
    for process in system.processes().values() {
        if process
            .name()
            .eq_ignore_ascii_case(OsStr::new("Machine Party.exe"))
        {
            if let Some(exe) = process.exe() {
                if file_id::get_file_id(exe).ok() == Some(target_id) {
                    return Ok(true);
                }
            } else {
                return Ok(true);
            }
        }
    }
    Ok(false)
}

#[cfg(not(windows))]
pub fn is_game_running(_pck_dir: &Path) -> Result<bool, String> {
    Ok(false)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resolves_nested_party_project_windows_folder() {
        let root = tempfile::tempdir().unwrap();
        let nested = root
            .path()
            .join("party project")
            .join("Machine Party_Windows");
        fs::create_dir_all(&nested).unwrap();
        fs::write(nested.join("Machine Party.exe"), b"exe").unwrap();
        fs::write(nested.join("Machine Party.pck"), b"pck").unwrap();

        assert_eq!(
            resolve_pck_dir(&root.path().join("party project")),
            Some(nested.clone())
        );
        assert_eq!(resolve_pck_dir(&nested), Some(nested));
    }

    #[test]
    fn steam_validate_uri_matches_app_id() {
        assert_eq!(steam_validate_uri(), "steam://validate/4108000");
    }
}

use crate::{game, suite};
use serde::Serialize;
use std::{fs, path::PathBuf};
use tauri::{AppHandle, Emitter, Manager};

#[derive(Serialize, Clone)]
struct InstallProgressPayload {
    stage: String,
    percent: u8,
}

fn config_dir(app: &AppHandle) -> Result<PathBuf, String> {
    let dir = app
        .path()
        .app_config_dir()
        .map_err(|_| "configDirError".to_string())?;
    fs::create_dir_all(&dir).map_err(|_| "fileWriteError".to_string())?;
    Ok(dir)
}

fn backup_dir(app: &AppHandle) -> Result<PathBuf, String> {
    let dir = config_dir(app)?.join("backups");
    fs::create_dir_all(&dir).map_err(|_| "fileWriteError".to_string())?;
    Ok(dir)
}

#[tauri::command]
pub fn get_catalog() -> Result<suite::GameCatalog, String> {
    suite::load_catalog()
}

#[tauri::command]
pub async fn detect_games() -> Vec<String> {
    tauri::async_runtime::spawn_blocking(|| {
        game::steam_installations()
            .into_iter()
            .map(|p| p.display().to_string())
            .collect()
    })
    .await
    .unwrap_or_default()
}

#[tauri::command]
pub async fn pick_game_folder() -> Option<String> {
    tauri::async_runtime::spawn_blocking(|| {
        rfd::FileDialog::new()
            .pick_folder()
            .map(|p| p.display().to_string())
    })
    .await
    .ok()
    .flatten()
}

#[tauri::command]
pub async fn inspect_game(game_root: String) -> Result<suite::SuiteStatus, String> {
    tauri::async_runtime::spawn_blocking(move || suite::inspect_status(&PathBuf::from(game_root)))
        .await
        .map_err(|_| "fileReadError".to_string())?
}

#[tauri::command]
pub async fn install_game_suite(
    app: AppHandle,
    game_root: String,
    max_players: u32,
    disabled_ids: Vec<String>,
) -> Result<suite::SuiteStatus, String> {
    let payload_root = suite::resolve_payload_root().ok_or_else(|| "payloadMissing".to_string())?;
    let backups = backup_dir(&app)?;
    let app_for_emit = app.clone();
    tauri::async_runtime::spawn_blocking(move || {
        suite::install_suite_with_progress(
            &PathBuf::from(game_root),
            &payload_root,
            &backups,
            max_players,
            &disabled_ids,
            &|stage, percent| {
                let _ = app_for_emit.emit(
                    "install-progress",
                    InstallProgressPayload {
                        stage: stage.to_string(),
                        percent,
                    },
                );
            },
        )
    })
    .await
    .map_err(|_| "fileWriteError".to_string())?
}

#[tauri::command]
pub async fn restore_game_vanilla(
    app: AppHandle,
    game_root: String,
) -> Result<suite::SuiteStatus, String> {
    let backups = backup_dir(&app)?;
    tauri::async_runtime::spawn_blocking(move || {
        suite::restore_vanilla(&PathBuf::from(game_root), &backups)
    })
    .await
    .map_err(|_| "fileWriteError".to_string())?
}

#[tauri::command]
pub async fn set_room_capacity(
    game_root: String,
    max_players: u32,
) -> Result<suite::SuiteStatus, String> {
    tauri::async_runtime::spawn_blocking(move || {
        suite::set_max_players(&PathBuf::from(game_root), max_players)
    })
    .await
    .map_err(|_| "fileWriteError".to_string())?
}

#[tauri::command]
pub async fn toggle_mod_enabled(
    game_root: String,
    mod_id: String,
    enabled: bool,
) -> Result<suite::SuiteStatus, String> {
    tauri::async_runtime::spawn_blocking(move || {
        suite::toggle_mod(&PathBuf::from(game_root), &mod_id, enabled)
    })
    .await
    .map_err(|_| "fileWriteError".to_string())?
}

#[tauri::command]
pub async fn pick_mod_zip() -> Option<String> {
    tauri::async_runtime::spawn_blocking(|| {
        rfd::FileDialog::new()
            .add_filter("Mod Package (.zip)", &["zip"])
            .pick_file()
            .map(|p| p.display().to_string())
    })
    .await
    .ok()
    .flatten()
}

#[tauri::command]
pub async fn import_external_mod(
    game_root: String,
    source_path: String,
) -> Result<suite::SuiteStatus, String> {
    tauri::async_runtime::spawn_blocking(move || {
        suite::import_external_mod(&PathBuf::from(game_root), &PathBuf::from(source_path))
    })
    .await
    .map_err(|_| "fileWriteError".to_string())?
}

#[tauri::command]
pub async fn remove_external_mod(
    game_root: String,
    mod_id: String,
) -> Result<suite::SuiteStatus, String> {
    tauri::async_runtime::spawn_blocking(move || {
        suite::remove_external_mod(&PathBuf::from(game_root), &mod_id)
    })
    .await
    .map_err(|_| "fileWriteError".to_string())?
}

#[tauri::command]
pub async fn launch_game(game_root: String) -> Result<(), String> {
    tauri::async_runtime::spawn_blocking(move || {
        let pck_dir = game::resolve_pck_dir(&PathBuf::from(&game_root))
            .ok_or_else(|| "invalidGame".to_string())?;
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            use std::process::Command;
            const CREATE_NO_WINDOW: u32 = 0x08000000;
            let steam_uri = format!("steam://rungameid/{}", game::STEAM_APP_ID);
            let launched = Command::new("cmd")
                .args(["/C", "start", "", &steam_uri])
                .creation_flags(CREATE_NO_WINDOW)
                .spawn()
                .is_ok();
            if !launched {
                Command::new(pck_dir.join("Machine Party.exe"))
                    .current_dir(&pck_dir)
                    .spawn()
                    .map_err(|_| "launchFailed".to_string())?;
            }
            Ok(())
        }
        #[cfg(not(windows))]
        {
            let _ = pck_dir;
            Err("launchFailed".into())
        }
    })
    .await
    .map_err(|_| "launchFailed".to_string())?
}

#[tauri::command]
pub async fn close_game(game_root: String) -> Result<suite::SuiteStatus, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let root_path = PathBuf::from(&game_root);
        let pck_dir = game::resolve_pck_dir(&root_path).ok_or_else(|| "invalidGame".to_string())?;
        game::close_running_game(&pck_dir)?;
        suite::inspect_status(&root_path)
    })
    .await
    .map_err(|_| "closeGameFailed".to_string())?
}

#[tauri::command]
pub async fn repair_game_via_steam(
    app: AppHandle,
    game_root: String,
) -> Result<suite::RepairResult, String> {
    let backups = backup_dir(&app)?;
    tauri::async_runtime::spawn_blocking(move || {
        if game_root.trim().is_empty() {
            game::open_steam_validate()?;
            return Ok(suite::RepairResult {
                status: suite::inspect_status(&PathBuf::from(&game_root))?,
                removed_items: Vec::new(),
                restored_from_backup: false,
                steam_launched: true,
            });
        }
        suite::repair_conflicts(&PathBuf::from(game_root), &backups, true)
    })
    .await
    .map_err(|_| "steamRepairFailed".to_string())?
}

#[tauri::command]
pub fn open_author_url() -> Result<(), String> {
    open_external_url("https://github.com/1140691970/MachineParty-Game-Mods".to_string())
}

#[tauri::command]
pub fn open_external_url(url: String) -> Result<(), String> {
    let trimmed = url.trim();
    let catalog = suite::load_catalog().map_err(|_| "catalogInvalid".to_string())?;
    let is_allowed = trimmed == "https://github.com/1140691970/MachineParty-Game-Mods"
        || catalog
            .core_modules
            .iter()
            .filter_map(|m| m.author_url.as_deref())
            .any(|allowed| allowed == trimmed)
        || catalog
            .games
            .iter()
            .filter_map(|g| g.author_url.as_deref())
            .any(|allowed| allowed == trimmed);
    if !is_allowed {
        return Err("invalidUrl".into());
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        use std::process::Command;
        const CREATE_NO_WINDOW: u32 = 0x08000000;
        Command::new("cmd")
            .args(["/C", "start", "", trimmed])
            .creation_flags(CREATE_NO_WINDOW)
            .spawn()
            .map_err(|_| "launchFailed".to_string())?;
        Ok(())
    }
    #[cfg(not(windows))]
    {
        Err("launchFailed".into())
    }
}

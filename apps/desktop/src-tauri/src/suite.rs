use std::{
    collections::BTreeSet,
    fs::{self, File},
    io,
    path::{Component, Path, PathBuf},
};

use serde::{Deserialize, Serialize};
use zip::ZipArchive;

use crate::{game, pck_loader};

pub const EMBEDDED_CATALOG: &str = include_str!("../../../../catalog/games.json");
const STATE_FILE: &str = ".mpgm-state.json";
const MANIFEST_FILE: &str = ".mpgm-manifest.json";

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct LocalizedText {
    #[serde(rename = "zh-CN")]
    pub zh_cn: String,
    #[serde(rename = "zh-TW")]
    pub zh_tw: String,
    pub en: String,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct CoreModuleEntry {
    pub id: String,
    pub version: String,
    pub required: bool,
    pub source_dir: String,
    #[serde(default)]
    pub author: Option<String>,
    #[serde(default)]
    pub author_url: Option<String>,
    pub name: LocalizedText,
    pub summary: LocalizedText,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct GameEntry {
    pub id: String,
    pub version: String,
    pub category: String,
    pub source_dir: String,
    #[serde(default)]
    pub cover: Option<String>,
    #[serde(default)]
    pub author: Option<String>,
    #[serde(default)]
    pub author_url: Option<String>,
    pub min_players: u32,
    pub max_players: u32,
    pub tags: Vec<String>,
    pub name: LocalizedText,
    pub summary: LocalizedText,
    pub controls: LocalizedText,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct GameCatalog {
    pub schema: u32,
    pub suite_version: String,
    pub brand: LocalizedText,
    pub supported_game_versions: Vec<String>,
    pub default_max_players: u32,
    pub max_players_presets: Vec<u32>,
    pub core_modules: Vec<CoreModuleEntry>,
    pub games: Vec<GameEntry>,
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
pub struct ModStateFile {
    pub disabled: Vec<String>,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct InstalledManifest {
    pub suite_version: String,
    pub managed_mods: Vec<String>,
    pub max_players: u32,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct ExternalModInfo {
    pub id: String,
    pub name: String,
    pub version: String,
    pub folder: String,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct SuiteStatus {
    pub valid_game: bool,
    pub game_root: String,
    pub pck_dir: Option<String>,
    pub game_running: bool,
    pub installed: bool,
    pub loader_installed: bool,
    pub suite_version: Option<String>,
    pub max_players: u32,
    pub installed_mods: Vec<String>,
    pub disabled_mods: Vec<String>,
    pub external_mods: Vec<ExternalModInfo>,
}

pub fn load_catalog() -> Result<GameCatalog, String> {
    serde_json::from_str(EMBEDDED_CATALOG).map_err(|_| "catalogInvalid".to_string())
}

/// Resolves the root folder containing `core/` and `games/` (dev workspace or packaged payload/).
pub fn resolve_payload_root() -> Option<PathBuf> {
    if let Ok(exe) = std::env::current_exe()
        && let Some(dir) = exe.parent()
    {
        let candidates = [
            dir.join("payload"),
            dir.join("resources").join("payload"),
            dir.to_path_buf(),
        ];
        for c in candidates {
            if c.join("core").is_dir() && c.join("games").is_dir() {
                return Some(c);
            }
        }
    }
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    if let Some(repo_root) = manifest_dir
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.parent())
        && repo_root.join("core").is_dir()
        && repo_root.join("games").is_dir()
    {
        return Some(repo_root.to_path_buf());
    }
    None
}

fn should_skip_mod_entry(name: &str) -> bool {
    name.starts_with('.')
        || name == "project.godot"
        || name == "self_test.gd"
        || name == "tests"
        || name.ends_with("_test.gd")
        || name.ends_with(".uid")
        || name.ends_with(".sh")
        || name.ends_with(".md")
        || name.ends_with("_scene.tscn")
}

fn copy_mod_dir(src: &Path, dst: &Path) -> Result<(), String> {
    if dst.exists() {
        fs::remove_dir_all(dst).map_err(|_| "fileWriteError".to_string())?;
    }
    fs::create_dir_all(dst).map_err(|_| "fileWriteError".to_string())?;
    for entry in fs::read_dir(src).map_err(|_| "fileReadError".to_string())? {
        let entry = entry.map_err(|_| "fileReadError".to_string())?;
        let name = entry.file_name();
        let name_str = name.to_string_lossy();
        if should_skip_mod_entry(&name_str) {
            continue;
        }
        let from = entry.path();
        let to = dst.join(&name);
        if from.is_dir() {
            copy_mod_dir(&from, &to)?;
        } else if from.is_file() {
            fs::copy(&from, &to).map_err(|_| "fileWriteError".to_string())?;
        }
    }
    Ok(())
}

fn read_state(mods_dir: &Path) -> ModStateFile {
    fs::read_to_string(mods_dir.join(STATE_FILE))
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or_default()
}

fn write_state(mods_dir: &Path, state: &ModStateFile) -> Result<(), String> {
    fs::create_dir_all(mods_dir).map_err(|_| "fileWriteError".to_string())?;
    let bytes = serde_json::to_vec_pretty(state).map_err(|_| "fileWriteError".to_string())?;
    fs::write(mods_dir.join(STATE_FILE), bytes).map_err(|_| "fileWriteError".to_string())
}

fn read_manifest(mods_dir: &Path) -> Option<InstalledManifest> {
    fs::read_to_string(mods_dir.join(MANIFEST_FILE))
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
}

fn write_multiplayer_config(mods_dir: &Path, max_players: u32) -> Result<(), String> {
    let clamped = max_players.clamp(8, 16);
    let mp_dir = mods_dir.join("mpgm-multiplayer");
    fs::create_dir_all(&mp_dir).map_err(|_| "fileWriteError".to_string())?;
    let cfg = serde_json::json!({
        "max_players": clamped,
        "allowed_presets": [16]
    });
    let bytes = serde_json::to_vec_pretty(&cfg).map_err(|_| "fileWriteError".to_string())?;
    fs::write(mp_dir.join("config.json"), bytes).map_err(|_| "fileWriteError".to_string())
}

fn scan_external_mods(mods_dir: &Path, catalog: &GameCatalog) -> Vec<ExternalModInfo> {
    let mut builtin: BTreeSet<&str> = BTreeSet::new();
    for c in &catalog.core_modules {
        builtin.insert(c.id.as_str());
    }
    for g in &catalog.games {
        builtin.insert(g.id.as_str());
    }
    // Legacy superseded core mods are skipped automatically by mpgm_bootstrap.gd.
    builtin.insert("mpgm-core");
    builtin.insert("lobby-bots");

    let mut out = Vec::new();
    let Ok(entries) = fs::read_dir(mods_dir) else {
        return out;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_dir() {
            continue;
        }
        let folder = entry.file_name().to_string_lossy().to_string();
        if folder.starts_with('.') {
            continue;
        }
        let mod_json_path = path.join("mod.json");
        let Ok(raw) = fs::read_to_string(&mod_json_path) else {
            continue;
        };
        let Ok(val) = serde_json::from_str::<serde_json::Value>(&raw) else {
            continue;
        };
        let Some(id) = val.get("id").and_then(|v| v.as_str()).map(str::trim) else {
            continue;
        };
        if id.is_empty() || builtin.contains(id) {
            continue;
        }
        let name = val
            .get("name")
            .and_then(|v| v.as_str())
            .unwrap_or(id)
            .to_string();
        let version = val
            .get("version")
            .and_then(|v| v.as_str())
            .unwrap_or("0.0.0")
            .to_string();
        out.push(ExternalModInfo {
            id: id.to_string(),
            name,
            version,
            folder,
        });
    }
    out.sort_by(|a, b| a.id.cmp(&b.id));
    out
}

pub fn inspect_status(game_root: &Path) -> Result<SuiteStatus, String> {
    let Some(pck_dir) = game::resolve_pck_dir(game_root) else {
        return Ok(SuiteStatus {
            valid_game: false,
            game_root: game_root.display().to_string(),
            pck_dir: None,
            game_running: false,
            installed: false,
            loader_installed: false,
            suite_version: None,
            max_players: 16,
            installed_mods: vec![],
            disabled_mods: vec![],
            external_mods: vec![],
        });
    };

    let catalog = load_catalog()?;
    let game_running = game::is_game_running(&pck_dir).unwrap_or(false);
    let loader_installed = pck_loader::read_managed_marker(&pck_dir)
        .ok()
        .flatten()
        .is_some();
    let mods_dir = pck_dir.join("mods");
    let manifest = read_manifest(&mods_dir);
    let state = read_state(&mods_dir);
    let external_mods = scan_external_mods(&mods_dir, &catalog);

    let max_players = fs::read_to_string(mods_dir.join("mpgm-multiplayer").join("config.json"))
        .ok()
        .and_then(|s| serde_json::from_str::<serde_json::Value>(&s).ok())
        .and_then(|v| v.get("max_players").and_then(|n| n.as_u64()))
        .map(|n| n as u32)
        .or_else(|| manifest.as_ref().map(|m| m.max_players))
        .unwrap_or(16);

    Ok(SuiteStatus {
        valid_game: true,
        game_root: game_root.display().to_string(),
        pck_dir: Some(pck_dir.display().to_string()),
        game_running,
        installed: loader_installed && manifest.is_some(),
        loader_installed,
        suite_version: manifest.as_ref().map(|m| m.suite_version.clone()),
        max_players,
        installed_mods: manifest.map(|m| m.managed_mods).unwrap_or_default(),
        disabled_mods: state.disabled,
        external_mods,
    })
}

pub fn install_suite(
    game_root: &Path,
    payload_root: &Path,
    backup_dir: &Path,
    max_players: u32,
    disabled_ids: &[String],
) -> Result<SuiteStatus, String> {
    let pck_dir = game::resolve_pck_dir(game_root).ok_or_else(|| "invalidGame".to_string())?;
    if game::is_game_running(&pck_dir)? {
        return Err("gameRunning".into());
    }

    let catalog = load_catalog()?;
    let backup_pck = backup_dir.join("Machine Party.pck.vanilla");
    pck_loader::ensure_loader_installed(&pck_dir, &backup_pck)?;

    let mods_dir = pck_dir.join("mods");
    fs::create_dir_all(&mods_dir).map_err(|_| "fileWriteError".to_string())?;

    // Clean up obsolete legacy mpgm-core directory from earlier installations.
    let legacy_core_dir = mods_dir.join("mpgm-core");
    if legacy_core_dir.is_dir() {
        fs::remove_dir_all(&legacy_core_dir).map_err(|_| "fileWriteError".to_string())?;
    }

    let mut managed_mods = Vec::new();
    for core in &catalog.core_modules {
        let src = payload_root.join(&core.source_dir);
        if !src.is_dir() {
            return Err("payloadMissing".into());
        }
        copy_mod_dir(&src, &mods_dir.join(&core.id))?;
        managed_mods.push(core.id.clone());
    }
    for g in &catalog.games {
        let src = payload_root.join(&g.source_dir);
        if !src.is_dir() {
            return Err("payloadMissing".into());
        }
        copy_mod_dir(&src, &mods_dir.join(&g.id))?;
        managed_mods.push(g.id.clone());
    }

    let clamped_players = max_players.clamp(8, 16);
    write_multiplayer_config(&mods_dir, clamped_players)?;

    let required: BTreeSet<&str> = catalog
        .core_modules
        .iter()
        .filter(|c| c.required)
        .map(|c| c.id.as_str())
        .collect();
    let filtered_disabled: Vec<String> = disabled_ids
        .iter()
        .filter(|id| !required.contains(id.as_str()))
        .cloned()
        .collect();
    write_state(
        &mods_dir,
        &ModStateFile {
            disabled: filtered_disabled,
        },
    )?;

    let manifest = InstalledManifest {
        suite_version: catalog.suite_version,
        managed_mods,
        max_players: clamped_players,
    };
    let manifest_bytes =
        serde_json::to_vec_pretty(&manifest).map_err(|_| "fileWriteError".to_string())?;
    fs::write(mods_dir.join(MANIFEST_FILE), manifest_bytes)
        .map_err(|_| "fileWriteError".to_string())?;

    inspect_status(game_root)
}

pub fn restore_vanilla(game_root: &Path, backup_dir: &Path) -> Result<SuiteStatus, String> {
    let pck_dir = game::resolve_pck_dir(game_root).ok_or_else(|| "invalidGame".to_string())?;
    if game::is_game_running(&pck_dir)? {
        return Err("gameRunning".into());
    }

    let backup_pck = backup_dir.join("Machine Party.pck.vanilla");
    if pck_loader::read_managed_marker(&pck_dir)?.is_some() {
        pck_loader::restore_managed_loader(&pck_dir, &backup_pck)?;
    }

    let mods_dir = pck_dir.join("mods");
    if let Some(manifest) = read_manifest(&mods_dir) {
        for id in &manifest.managed_mods {
            let target = mods_dir.join(id);
            if target.is_dir() {
                fs::remove_dir_all(&target).map_err(|_| "fileWriteError".to_string())?;
            }
        }
        let _ = fs::remove_file(mods_dir.join(MANIFEST_FILE));
        let _ = fs::remove_file(mods_dir.join(STATE_FILE));
    }

    if mods_dir.is_dir()
        && fs::read_dir(&mods_dir)
            .map(|mut it| it.next().is_none())
            .unwrap_or(false)
    {
        let _ = fs::remove_dir(&mods_dir);
    }

    inspect_status(game_root)
}

pub fn set_max_players(game_root: &Path, max_players: u32) -> Result<SuiteStatus, String> {
    let pck_dir = game::resolve_pck_dir(game_root).ok_or_else(|| "invalidGame".to_string())?;
    let mods_dir = pck_dir.join("mods");
    write_multiplayer_config(&mods_dir, max_players)?;
    inspect_status(game_root)
}

pub fn toggle_mod(game_root: &Path, mod_id: &str, enabled: bool) -> Result<SuiteStatus, String> {
    let pck_dir = game::resolve_pck_dir(game_root).ok_or_else(|| "invalidGame".to_string())?;
    let mods_dir = pck_dir.join("mods");
    let mut state = read_state(&mods_dir);
    if enabled {
        state.disabled.retain(|id| id != mod_id);
    } else if !state.disabled.iter().any(|id| id == mod_id) {
        state.disabled.push(mod_id.to_string());
    }
    write_state(&mods_dir, &state)?;
    inspect_status(game_root)
}

fn find_mod_root(dir: &Path) -> Option<PathBuf> {
    if dir.join("mod.json").is_file() {
        return Some(dir.to_path_buf());
    }
    // Handle ZIPs that wrap files inside a single top-level folder.
    let subdirs: Vec<PathBuf> = fs::read_dir(dir)
        .ok()?
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.is_dir())
        .collect();
    if subdirs.len() == 1 && subdirs[0].join("mod.json").is_file() {
        return Some(subdirs[0].clone());
    }
    None
}

fn extract_zip_safe(zip_path: &Path, dest: &Path) -> Result<(), String> {
    let file = File::open(zip_path).map_err(|_| "fileReadError".to_string())?;
    let mut archive = ZipArchive::new(file).map_err(|_| "invalidModPackage".to_string())?;
    for i in 0..archive.len() {
        let mut entry = archive
            .by_index(i)
            .map_err(|_| "invalidModPackage".to_string())?;
        let Some(rel_path) = entry.enclosed_name() else {
            return Err("invalidModPackage".into());
        };
        if rel_path
            .components()
            .any(|c| matches!(c, Component::ParentDir | Component::RootDir))
        {
            return Err("invalidModPackage".into());
        }
        let out_path = dest.join(rel_path);
        if entry.is_dir() {
            fs::create_dir_all(&out_path).map_err(|_| "fileWriteError".to_string())?;
        } else {
            if let Some(parent) = out_path.parent() {
                fs::create_dir_all(parent).map_err(|_| "fileWriteError".to_string())?;
            }
            let mut out_file = File::create(&out_path).map_err(|_| "fileWriteError".to_string())?;
            io::copy(&mut entry, &mut out_file).map_err(|_| "fileWriteError".to_string())?;
        }
    }
    Ok(())
}

/// Imports a third-party community mod (.zip or folder containing mod.json) into `<pckDir>/mods/<id>/`.
pub fn import_external_mod(game_root: &Path, source: &Path) -> Result<SuiteStatus, String> {
    let pck_dir = game::resolve_pck_dir(game_root).ok_or_else(|| "invalidGame".to_string())?;
    if game::is_game_running(&pck_dir)? {
        return Err("gameRunning".into());
    }

    let temp_dir = tempfile::tempdir().map_err(|_| "fileWriteError".to_string())?;
    let mod_root = if source.is_file() {
        extract_zip_safe(source, temp_dir.path())?;
        find_mod_root(temp_dir.path()).ok_or_else(|| "invalidModPackage".to_string())?
    } else if source.is_dir() {
        find_mod_root(source).ok_or_else(|| "invalidModPackage".to_string())?
    } else {
        return Err("invalidModPackage".into());
    };

    let raw = fs::read_to_string(mod_root.join("mod.json"))
        .map_err(|_| "invalidModPackage".to_string())?;
    let val: serde_json::Value =
        serde_json::from_str(&raw).map_err(|_| "invalidModPackage".to_string())?;
    let id = val
        .get("id")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| {
            !s.is_empty()
                && s.bytes()
                    .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-' || b == b'_')
        })
        .ok_or_else(|| "invalidModPackage".to_string())?;
    let entry_rel = val
        .get("entry")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .ok_or_else(|| "invalidModPackage".to_string())?;
    if !mod_root.join(entry_rel).is_file() {
        return Err("invalidModPackage".into());
    }
    if matches!(id, "mpm-core" | "mpgm-multiplayer" | "mpgm-bots") {
        return Err("cannotOverwriteCore".into());
    }

    let mods_dir = pck_dir.join("mods");
    fs::create_dir_all(&mods_dir).map_err(|_| "fileWriteError".to_string())?;
    copy_mod_dir(&mod_root, &mods_dir.join(id))?;
    inspect_status(game_root)
}

pub fn remove_external_mod(game_root: &Path, mod_id: &str) -> Result<SuiteStatus, String> {
    let pck_dir = game::resolve_pck_dir(game_root).ok_or_else(|| "invalidGame".to_string())?;
    if game::is_game_running(&pck_dir)? {
        return Err("gameRunning".into());
    }
    if matches!(mod_id, "mpm-core" | "mpgm-multiplayer" | "mpgm-bots") {
        return Err("cannotOverwriteCore".into());
    }
    let mods_dir = pck_dir.join("mods");
    let target = mods_dir.join(mod_id);
    if target.is_dir() {
        fs::remove_dir_all(&target).map_err(|_| "fileWriteError".to_string())?;
    }
    let mut state = read_state(&mods_dir);
    state.disabled.retain(|id| id != mod_id);
    let _ = write_state(&mods_dir, &state);
    inspect_status(game_root)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn full_install_configure_toggle_import_and_restore_cycle() {
        let game_dir = tempfile::tempdir().unwrap();
        let backup_dir = tempfile::tempdir().unwrap();
        fs::write(game_dir.path().join("Machine Party.exe"), b"exe").unwrap();
        fs::write(
            game_dir.path().join("Machine Party.pck"),
            pck_loader::build_synthetic_pck_v3(),
        )
        .unwrap();
        let original_fp =
            pck_loader::file_fingerprint(&game_dir.path().join("Machine Party.pck")).unwrap();

        let payload_root = resolve_payload_root().expect("repo payload root");
        let status = install_suite(game_dir.path(), &payload_root, backup_dir.path(), 16, &[])
            .expect("install suite");
        assert!(status.installed);
        assert_eq!(status.max_players, 16);

        // Import an external community mod from folder and verify it appears in external_mods.
        let ext_src = tempfile::tempdir().unwrap();
        fs::write(
            ext_src.path().join("mod.json"),
            r#"{"id":"community-demo","name":"Community Demo","version":"1.2.0","entry":"main.gd"}"#,
        )
        .unwrap();
        fs::write(ext_src.path().join("main.gd"), "extends Node\n").unwrap();
        let status = import_external_mod(game_dir.path(), ext_src.path()).unwrap();
        assert_eq!(status.external_mods.len(), 1);
        assert_eq!(status.external_mods[0].id, "community-demo");

        // Remove the external mod cleanly.
        let status = remove_external_mod(game_dir.path(), "community-demo").unwrap();
        assert!(status.external_mods.is_empty());

        // Switch capacity to 12 players and disable one template game.
        let status = set_max_players(game_dir.path(), 12).unwrap();
        assert_eq!(status.max_players, 12);
        let status = toggle_mod(game_dir.path(), "template-arena", false).unwrap();
        assert_eq!(status.disabled_mods, vec!["template-arena".to_string()]);

        // Restore vanilla cleanly and verify exact original PCK SHA-256.
        let restored = restore_vanilla(game_dir.path(), backup_dir.path()).unwrap();
        assert!(!restored.installed);
        assert!(!restored.loader_installed);
        let after_fp =
            pck_loader::file_fingerprint(&game_dir.path().join("Machine Party.pck")).unwrap();
        assert_eq!(after_fp, original_fp);
    }
}

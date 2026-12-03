use std::{
    collections::BTreeSet,
    fs::{self, File},
    io::{self, Read},
    path::{Component, Path, PathBuf},
};

use serde::{Deserialize, Serialize};
use zip::ZipArchive;

use crate::{game, pck_loader};

pub const EMBEDDED_CATALOG: &str = include_str!("../../../../catalog/games.json");
const STATE_FILE: &str = ".mpgm-state.json";
const MANIFEST_FILE: &str = ".mpgm-manifest.json";
const MAX_ZIP_EXTRACT_BYTES: u64 = 256 * 1024 * 1024;
const LEGACY_REMOVED_MODS: &[&str] = &["mpgm-core", "template-sprint", "template-arena"];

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
    #[serde(default)]
    pub disabled: Vec<String>,
    #[serde(default)]
    pub imported: Vec<String>,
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
    pub pck_integrity: pck_loader::PckIntegrity,
    pub other_mods_detected: bool,
    pub detected_conflicts: Vec<String>,
    pub needs_steam_repair: bool,
    pub repair_reason: Option<String>,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct RepairResult {
    pub status: SuiteStatus,
    pub removed_items: Vec<String>,
    pub restored_from_backup: bool,
    pub steam_launched: bool,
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
    let clamped = max_players.clamp(8, 12);
    let mp_dir = mods_dir.join("mpgm-multiplayer");
    fs::create_dir_all(&mp_dir).map_err(|_| "fileWriteError".to_string())?;
    let cfg = serde_json::json!({
        "max_players": clamped,
        "allowed_presets": [12]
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

fn scan_other_mods(
    mods_dir: &Path,
    catalog: &GameCatalog,
    state: &ModStateFile,
    has_manifest: bool,
) -> Vec<String> {
    let mut allowed: BTreeSet<&str> = BTreeSet::new();
    for c in &catalog.core_modules {
        allowed.insert(c.id.as_str());
    }
    for g in &catalog.games {
        allowed.insert(g.id.as_str());
    }
    for imp in &state.imported {
        allowed.insert(imp.as_str());
    }
    if has_manifest {
        allowed.insert("mpgm-core");
    }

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
        if folder.starts_with('.') || allowed.contains(folder.as_str()) {
            continue;
        }
        let mod_json_path = path.join("mod.json");
        if let Ok(raw) = fs::read_to_string(&mod_json_path)
            && let Ok(val) = serde_json::from_str::<serde_json::Value>(&raw)
        {
            if let Some(id) = val.get("id").and_then(|v| v.as_str()).map(str::trim)
                && allowed.contains(id)
            {
                continue;
            }
            let name = val
                .get("name")
                .and_then(|v| v.as_str())
                .map(str::trim)
                .unwrap_or("");
            if !name.is_empty() && name != folder {
                out.push(format!("mods/{folder} ({name})"));
            } else {
                out.push(format!("mods/{folder}"));
            }
            continue;
        }
        let is_non_empty = fs::read_dir(&path)
            .ok()
            .and_then(|mut it| it.next())
            .is_some();
        if is_non_empty {
            out.push(format!("mods/{folder}"));
        }
    }
    out.sort();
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
            max_players: 12,
            installed_mods: vec![],
            disabled_mods: vec![],
            external_mods: vec![],
            pck_integrity: pck_loader::PckIntegrity::CleanVanilla,
            other_mods_detected: false,
            detected_conflicts: vec![],
            needs_steam_repair: false,
            repair_reason: None,
        });
    };

    let catalog = load_catalog()?;
    let game_running = game::is_game_running(&pck_dir).unwrap_or(false);
    let pck_info = pck_loader::inspect_pck(&pck_dir);
    let loader_installed = pck_info.integrity == pck_loader::PckIntegrity::MpgmInstalled;
    let mods_dir = pck_dir.join("mods");
    let manifest = read_manifest(&mods_dir);
    let state = read_state(&mods_dir);
    let external_mods = scan_external_mods(&mods_dir, &catalog);
    let other_mod_dirs = scan_other_mods(&mods_dir, &catalog, &state, manifest.is_some());

    let mut detected_conflicts = pck_info.findings;
    detected_conflicts.extend(other_mod_dirs.iter().cloned());

    let other_mods_detected = pck_info.integrity == pck_loader::PckIntegrity::OtherModDetected
        || !other_mod_dirs.is_empty()
        || (!detected_conflicts.is_empty()
            && pck_info.integrity != pck_loader::PckIntegrity::MismatchOrModified);
    let needs_steam_repair = pck_info.integrity == pck_loader::PckIntegrity::MismatchOrModified;
    let repair_reason = if needs_steam_repair {
        pck_info
            .error_key
            .or_else(|| Some("gameUpdatedOrModified".to_string()))
    } else {
        None
    };

    let max_players = fs::read_to_string(mods_dir.join("mpgm-multiplayer").join("config.json"))
        .ok()
        .and_then(|s| serde_json::from_str::<serde_json::Value>(&s).ok())
        .and_then(|v| v.get("max_players").and_then(|n| n.as_u64()))
        .map(|n| n as u32)
        .or_else(|| manifest.as_ref().map(|m| m.max_players))
        .unwrap_or(12);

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
        pck_integrity: pck_info.integrity,
        other_mods_detected,
        detected_conflicts,
        needs_steam_repair,
        repair_reason,
    })
}

#[cfg(test)]
pub fn install_suite(
    game_root: &Path,
    payload_root: &Path,
    backup_dir: &Path,
    max_players: u32,
    disabled_ids: &[String],
) -> Result<SuiteStatus, String> {
    install_suite_with_progress(
        game_root,
        payload_root,
        backup_dir,
        max_players,
        disabled_ids,
        &|_, _| {},
    )
}

pub fn install_suite_with_progress(
    game_root: &Path,
    payload_root: &Path,
    backup_dir: &Path,
    max_players: u32,
    disabled_ids: &[String],
    on_progress: &dyn Fn(&str, u8),
) -> Result<SuiteStatus, String> {
    on_progress("checking", 5);
    let pck_dir = game::resolve_pck_dir(game_root).ok_or_else(|| "invalidGame".to_string())?;
    if game::is_game_running(&pck_dir)? {
        return Err("gameRunning".into());
    }

    let precheck = pck_loader::inspect_pck(&pck_dir);
    if precheck.integrity == pck_loader::PckIntegrity::MismatchOrModified {
        return Err(precheck
            .error_key
            .unwrap_or_else(|| "gameUpdatedOrModified".to_string()));
    }

    // Preserve Overtime restore snapshots when installing in coexistence mode on an Overtime PCK.
    let preserve_overtime_restore = precheck
        .findings
        .iter()
        .any(|f| f == "MachineParty-Overtime (PCK)");
    let _ = pck_loader::remove_external_sidecars_safe(&pck_dir, preserve_overtime_restore)?;

    let catalog = load_catalog()?;
    let backup_pck = backup_dir.join("Machine Party.pck.vanilla");
    pck_loader::ensure_loader_installed_with_progress(&pck_dir, &backup_pck, on_progress)?;

    let mods_dir = pck_dir.join("mods");
    fs::create_dir_all(&mods_dir).map_err(|_| "fileWriteError".to_string())?;

    // Clean up obsolete removed built-in mod directories, while preserving user's third-party mods.
    for legacy_id in LEGACY_REMOVED_MODS {
        let legacy_dir = mods_dir.join(legacy_id);
        if legacy_dir.is_dir() {
            fs::remove_dir_all(&legacy_dir).map_err(|_| "fileWriteError".to_string())?;
        }
    }
    let existing_state = read_state(&mods_dir);

    let total_mods = catalog.core_modules.len() + catalog.games.len();
    let mut synced_mods = 0usize;
    let mut managed_mods = Vec::new();
    for core in &catalog.core_modules {
        let src = payload_root.join(&core.source_dir);
        if !src.is_dir() {
            return Err("payloadMissing".into());
        }
        copy_mod_dir(&src, &mods_dir.join(&core.id))?;
        managed_mods.push(core.id.clone());
        synced_mods += 1;
        if let Some(step) = (synced_mods * 11).checked_div(total_mods) {
            on_progress("syncingMods", 85 + step as u8);
        }
    }
    for g in &catalog.games {
        let src = payload_root.join(&g.source_dir);
        if !src.is_dir() {
            return Err("payloadMissing".into());
        }
        copy_mod_dir(&src, &mods_dir.join(&g.id))?;
        managed_mods.push(g.id.clone());
        synced_mods += 1;
        if let Some(step) = (synced_mods * 11).checked_div(total_mods) {
            on_progress("syncingMods", 85 + step as u8);
        }
    }

    on_progress("finishing", 98);
    let clamped_players = max_players.clamp(8, 12);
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
            imported: existing_state.imported,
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

    let status = inspect_status(game_root)?;
    on_progress("finishing", 100);
    Ok(status)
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
    for legacy_id in LEGACY_REMOVED_MODS {
        let legacy_dir = mods_dir.join(legacy_id);
        if legacy_dir.is_dir() {
            fs::remove_dir_all(&legacy_dir).map_err(|_| "fileWriteError".to_string())?;
        }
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

fn is_valid_mod_id(mod_id: &str) -> bool {
    !mod_id.is_empty()
        && mod_id
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-' || b == b'_')
}

fn is_safe_relative_entry(entry_rel: &str) -> bool {
    if entry_rel.is_empty() {
        return false;
    }
    let p = Path::new(entry_rel);
    if p.is_absolute() {
        return false;
    }
    p.components().all(|c| matches!(c, Component::Normal(_)))
}

pub fn set_max_players(game_root: &Path, max_players: u32) -> Result<SuiteStatus, String> {
    let pck_dir = game::resolve_pck_dir(game_root).ok_or_else(|| "invalidGame".to_string())?;
    if game::is_game_running(&pck_dir)? {
        return Err("gameRunning".into());
    }
    let mods_dir = pck_dir.join("mods");
    write_multiplayer_config(&mods_dir, max_players)?;
    inspect_status(game_root)
}

pub fn toggle_mod(game_root: &Path, mod_id: &str, enabled: bool) -> Result<SuiteStatus, String> {
    let pck_dir = game::resolve_pck_dir(game_root).ok_or_else(|| "invalidGame".to_string())?;
    if game::is_game_running(&pck_dir)? {
        return Err("gameRunning".into());
    }
    if !enabled {
        let catalog = load_catalog()?;
        if catalog
            .core_modules
            .iter()
            .any(|c| c.required && c.id == mod_id)
        {
            return Err("cannotOverwriteCore".into());
        }
    }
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
    let mut total_written: u64 = 0;
    for i in 0..archive.len() {
        let entry = archive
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
            let remaining = MAX_ZIP_EXTRACT_BYTES.saturating_sub(total_written);
            if remaining == 0 {
                return Err("invalidModPackage".into());
            }
            let mut out_file = File::create(&out_path).map_err(|_| "fileWriteError".to_string())?;
            let mut limited = entry.take(remaining + 1);
            let copied =
                io::copy(&mut limited, &mut out_file).map_err(|_| "fileWriteError".to_string())?;
            total_written = total_written.saturating_add(copied);
            if total_written > MAX_ZIP_EXTRACT_BYTES {
                return Err("invalidModPackage".into());
            }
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
        .filter(|s| is_valid_mod_id(s))
        .ok_or_else(|| "invalidModPackage".to_string())?;
    let entry_rel = val
        .get("entry")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| is_safe_relative_entry(s))
        .ok_or_else(|| "invalidModPackage".to_string())?;
    if !mod_root.join(entry_rel).is_file() {
        return Err("invalidModPackage".into());
    }
    let catalog = load_catalog()?;
    if catalog.core_modules.iter().any(|c| c.id == id) || catalog.games.iter().any(|g| g.id == id) {
        return Err("cannotOverwriteCore".into());
    }

    let mods_dir = pck_dir.join("mods");
    fs::create_dir_all(&mods_dir).map_err(|_| "fileWriteError".to_string())?;
    copy_mod_dir(&mod_root, &mods_dir.join(id))?;
    let mut state = read_state(&mods_dir);
    if !state.imported.iter().any(|item| item == id) {
        state.imported.push(id.to_string());
        write_state(&mods_dir, &state)?;
    }
    inspect_status(game_root)
}

pub fn remove_external_mod(game_root: &Path, mod_id: &str) -> Result<SuiteStatus, String> {
    let pck_dir = game::resolve_pck_dir(game_root).ok_or_else(|| "invalidGame".to_string())?;
    if game::is_game_running(&pck_dir)? {
        return Err("gameRunning".into());
    }
    if !is_valid_mod_id(mod_id) {
        return Err("invalidModPackage".into());
    }
    let catalog = load_catalog()?;
    if catalog.core_modules.iter().any(|c| c.id == mod_id)
        || catalog.games.iter().any(|g| g.id == mod_id)
    {
        return Err("cannotOverwriteCore".into());
    }
    let mods_dir = pck_dir.join("mods");
    let direct_target = mods_dir.join(mod_id);
    if direct_target.is_dir() {
        fs::remove_dir_all(&direct_target).map_err(|_| "fileWriteError".to_string())?;
    } else if mods_dir.is_dir()
        && let Ok(entries) = fs::read_dir(&mods_dir)
    {
        for entry in entries.flatten() {
            let path = entry.path();
            if !path.is_dir() {
                continue;
            }
            if let Ok(raw) = fs::read_to_string(path.join("mod.json"))
                && let Ok(val) = serde_json::from_str::<serde_json::Value>(&raw)
                && val.get("id").and_then(|v| v.as_str()).map(str::trim) == Some(mod_id)
            {
                fs::remove_dir_all(&path).map_err(|_| "fileWriteError".to_string())?;
                break;
            }
        }
    }
    let mut state = read_state(&mods_dir);
    state.disabled.retain(|id| id != mod_id);
    state.imported.retain(|id| id != mod_id);
    let _ = write_state(&mods_dir, &state);
    inspect_status(game_root)
}

fn clean_all_mods_dir_for_repair(mods_dir: &Path) -> Result<Vec<String>, String> {
    if !mods_dir.is_dir() {
        return Ok(Vec::new());
    }
    let mut removed = Vec::new();
    let entries = fs::read_dir(mods_dir).map_err(|_| "fileReadError".to_string())?;
    for entry in entries.flatten() {
        let path = entry.path();
        let name = entry.file_name().to_string_lossy().to_string();
        if path.is_dir() {
            fs::remove_dir_all(&path).map_err(|_| "fileWriteError".to_string())?;
            removed.push(format!("mods/{name}"));
        } else if path.is_file() {
            let lower = name.to_ascii_lowercase();
            if name == MANIFEST_FILE
                || name == STATE_FILE
                || lower.ends_with(".pck")
                || lower.ends_with(".zip")
                || lower.ends_with(".gd")
                || lower.ends_with(".json")
            {
                fs::remove_file(&path).map_err(|_| "fileWriteError".to_string())?;
                if name != MANIFEST_FILE && name != STATE_FILE {
                    removed.push(format!("mods/{name}"));
                }
            }
        }
    }
    if fs::read_dir(mods_dir)
        .map(|mut it| it.next().is_none())
        .unwrap_or(false)
    {
        let _ = fs::remove_dir(mods_dir);
    }
    Ok(removed)
}

/// Thoroughly cleans all external sidecars, `mods/` entries, loader sidecars, and cached PCK backups,
/// then triggers official Steam file integrity verification (`steam://validate/4108000`) when allowed.
pub fn repair_conflicts(
    game_root: &Path,
    backup_dir: &Path,
    allow_steam_launch: bool,
) -> Result<RepairResult, String> {
    let pck_dir = game::resolve_pck_dir(game_root).ok_or_else(|| "invalidGame".to_string())?;
    if game::is_game_running(&pck_dir)? {
        return Err("gameRunning".into());
    }

    let mods_dir = pck_dir.join("mods");
    let mut removed_items = pck_loader::remove_external_sidecars(&pck_dir)?;
    if pck_loader::sidecar_path(&pck_dir).is_file()
        && fs::remove_file(pck_loader::sidecar_path(&pck_dir)).is_ok()
    {
        removed_items.push(pck_loader::LOADER_SIDECAR.to_string());
    }
    removed_items.extend(clean_all_mods_dir_for_repair(&mods_dir)?);

    // Clear any cached vanilla PCK backup so the next install always captures a fresh Steam-verified copy.
    let backup_pck = backup_dir.join("Machine Party.pck.vanilla");
    if backup_pck.is_file() {
        let _ = fs::remove_file(&backup_pck);
        pck_loader::invalidate_fingerprint(&backup_pck);
    }

    let mut steam_launched = false;
    if allow_steam_launch {
        game::open_steam_validate()?;
        steam_launched = true;
    }

    let status = inspect_status(game_root)?;
    Ok(RepairResult {
        status,
        removed_items,
        restored_from_backup: false,
        steam_launched,
    })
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
        let status = install_suite(game_dir.path(), &payload_root, backup_dir.path(), 12, &[])
            .expect("install suite");
        assert!(status.installed);
        assert_eq!(status.max_players, 12);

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
        assert!(!status.needs_steam_repair);
        assert!(!status.other_mods_detected);

        // Remove the external mod cleanly.
        let status = remove_external_mod(game_dir.path(), "community-demo").unwrap();
        assert!(status.external_mods.is_empty());

        // Switch capacity and disable one minigame.
        let status = set_max_players(game_dir.path(), 10).unwrap();
        assert_eq!(status.max_players, 10);
        let status = toggle_mod(game_dir.path(), "play-dead-gatling", false).unwrap();
        assert_eq!(status.disabled_mods, vec!["play-dead-gatling".to_string()]);

        // Restore vanilla cleanly and verify exact original PCK SHA-256.
        let restored = restore_vanilla(game_dir.path(), backup_dir.path()).unwrap();
        assert!(!restored.installed);
        assert!(!restored.loader_installed);
        let after_fp =
            pck_loader::file_fingerprint(&game_dir.path().join("Machine Party.pck")).unwrap();
        assert_eq!(after_fp, original_fp);
    }

    #[test]
    fn inspect_status_coexists_with_third_party_mods_and_detects_tamper() {
        let game_dir = tempfile::tempdir().unwrap();
        let backup_dir = tempfile::tempdir().unwrap();
        fs::write(game_dir.path().join("Machine Party.exe"), b"exe").unwrap();
        fs::write(
            game_dir.path().join("Machine Party.pck"),
            pck_loader::build_synthetic_pck_v3(),
        )
        .unwrap();

        // Simulate third-party Overtime restore sidecar and third-party mods in mods/.
        fs::write(game_dir.path().join("overtime_restore.dat"), b"restore").unwrap();
        let third_party_dir = game_dir.path().join("mods").join("lobby-bots");
        fs::create_dir_all(&third_party_dir).unwrap();
        fs::write(
            third_party_dir.join("mod.json"),
            r#"{"id":"lobby-bots","name":"Lobby Bots","version":"1.0.0","entry":"main.gd"}"#,
        )
        .unwrap();
        let custom_third_party = game_dir.path().join("mods").join("custom-skin");
        fs::create_dir_all(&custom_third_party).unwrap();
        fs::write(
            custom_third_party.join("mod.json"),
            r#"{"id":"custom-skin","name":"Custom Skin","version":"1.0.0","entry":"main.gd"}"#,
        )
        .unwrap();
        fs::write(custom_third_party.join("main.gd"), "extends Node\n").unwrap();

        let status = inspect_status(game_dir.path()).unwrap();
        assert!(status.other_mods_detected);
        assert!(!status.needs_steam_repair);
        assert!(
            status
                .detected_conflicts
                .iter()
                .any(|item| item == "MachineParty-Overtime (overtime_restore.dat)")
        );
        assert!(
            status
                .detected_conflicts
                .iter()
                .any(|item| item == "mods/lobby-bots (Lobby Bots)")
        );

        // Installing MPGM preserves third-party mods instead of blocking or wiping them.
        let payload_root = resolve_payload_root().expect("repo payload root");
        let installed = install_suite(game_dir.path(), &payload_root, backup_dir.path(), 12, &[])
            .expect("install suite in coexistence mode");
        assert!(installed.installed);
        assert!(custom_third_party.join("mod.json").is_file());

        // Mutate PCK externally and verify mismatch detection & Steam repair trigger.
        let mut pck_bytes = fs::read(game_dir.path().join("Machine Party.pck")).unwrap();
        pck_bytes.extend_from_slice(b"EXT_TAMPER");
        fs::write(game_dir.path().join("Machine Party.pck"), pck_bytes).unwrap();

        let status = inspect_status(game_dir.path()).unwrap();
        assert_eq!(
            status.pck_integrity,
            pck_loader::PckIntegrity::MismatchOrModified
        );
        assert!(status.needs_steam_repair);
        assert_eq!(
            status.repair_reason.as_deref(),
            Some("gameUpdatedOrModified")
        );
        assert_eq!(
            restore_vanilla(game_dir.path(), backup_dir.path()).unwrap_err(),
            "gameUpdatedOrModified"
        );

        // One-click repair thoroughly cleans mods, sidecars, and stale vanilla PCK backup.
        let rep = repair_conflicts(game_dir.path(), backup_dir.path(), false).unwrap();
        assert!(!rep.steam_launched);
        assert!(!game_dir.path().join("mods").exists());
        assert!(!pck_loader::sidecar_path(game_dir.path()).exists());
        assert!(!backup_dir.path().join("Machine Party.pck.vanilla").exists());
    }
}

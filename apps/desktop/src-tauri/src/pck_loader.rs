use std::{
    collections::HashMap,
    fs::{self, File, OpenOptions},
    io::{self, Cursor, Read, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
    sync::{Mutex, OnceLock},
    time::UNIX_EPOCH,
};

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

const PCK_MAGIC: &[u8; 4] = b"GDPC";
const ECFG_MAGIC: &[u8; 4] = b"ECFG";
const PACK_DIR_ENCRYPTED: u32 = 1 << 0;
const PACK_REL_FILEBASE: u32 = 1 << 1;

const OFF_FORMAT: usize = 4;
#[cfg(test)]
const OFF_VERSION: usize = 8;
const OFF_FLAGS: usize = 20;
const OFF_FILE_BASE: usize = 24;
const OFF_DIR_OFFSET: usize = 32;
const HEAD_SCAN_LIMIT: usize = 256;
const MAX_PCK_ENTRIES: u32 = 5_000_000;

pub const LOADER_SIDECAR: &str = "Machine Party.pck.mpgm-loader.json";
pub const MANAGED_BY: &str = "machine-party-game-mods";
pub const LOADER_VERSION: &str = "3";

pub const KNOWN_EXTERNAL_SIDECARS: &[(&str, &str)] = &[
    (
        "Machine Party.pck.modloader.json",
        "MPML / Machine Party Mod Manager",
    ),
    ("overtime_restore.dat", "MachineParty-Overtime"),
    ("mp8_restore.dat", "MachineParty-Overtime (Legacy)"),
    ("Machine Party.pck.vanilla", "Legacy PCK Backup (.vanilla)"),
    ("override.cfg", "External Godot Override (override.cfg)"),
];
const IO_BUF_SIZE: usize = 1024 * 1024;
const NETWORK_MANAGER_RES: &str = "res://modules/multiplayer/network_manager.gd";
const NETWORK_MANAGER_GDC_RES: &str = "res://modules/multiplayer/network_manager.gdc";
const OVERTIME_MARKER: &[u8] = b"MP8_VERSION_TAG";

const BOOTSTRAP_SRC: &str = include_str!("../assets/mpgm_bootstrap.gd");
const AUTOLOAD_KEY: &str = "autoload/ModLoader";
const AUTOLOAD_VALUE: &str = "*res://modloader/bootstrap.gd";
const BOOTSTRAP_RES: &str = "res://modloader/bootstrap.gd";
const STAMP_RES: &str = "res://modloader/.stamp";
const PROJECT_BINARY_RES: &str = "res://project.binary";

#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum PckIntegrity {
    CleanVanilla,
    MpgmInstalled,
    StaleSidecarOnVanilla,
    MismatchOrModified,
    OtherModDetected,
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PckInspection {
    pub integrity: PckIntegrity,
    pub findings: Vec<String>,
    pub pck_is_clean_vanilla: bool,
    pub error_key: Option<String>,
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
pub struct FileFingerprint {
    pub size: u64,
    pub sha256: String,
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
pub struct ManagedLoaderState {
    pub managed_by: String,
    pub loader_version: String,
    pub vanilla_dir_offset: u64,
    pub vanilla_size: u64,
    pub vanilla_sha256: String,
    pub dir_field: u64,
    pub dir_field_base: u64,
    pub patched_size: u64,
    pub patched_sha256: String,
}

type FingerprintCache = Mutex<HashMap<PathBuf, (u64, u128, String)>>;

fn fp_cache() -> &'static FingerprintCache {
    static CACHE: OnceLock<FingerprintCache> = OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

fn file_meta_stamp(path: &Path) -> Option<(u64, u128)> {
    let meta = fs::metadata(path).ok()?;
    let mtime = meta
        .modified()
        .ok()?
        .duration_since(UNIX_EPOCH)
        .ok()?
        .as_nanos();
    Some((meta.len(), mtime))
}

pub fn cache_fingerprint(path: &Path, fp: &FileFingerprint) {
    if let Some((size, mtime)) = file_meta_stamp(path)
        && size == fp.size
        && let Ok(mut guard) = fp_cache().lock()
    {
        guard.insert(path.to_path_buf(), (size, mtime, fp.sha256.clone()));
    }
}

pub fn invalidate_fingerprint(path: &Path) {
    if let Ok(mut guard) = fp_cache().lock() {
        guard.remove(path);
    }
}

pub fn file_fingerprint(path: &Path) -> Result<FileFingerprint, String> {
    file_fingerprint_with_progress(path, &|_| {})
}

pub fn file_fingerprint_with_progress(
    path: &Path,
    on_progress: &dyn Fn(u8),
) -> Result<FileFingerprint, String> {
    let mut file = File::open(path).map_err(|_| "fileReadError".to_string())?;
    let size = file
        .metadata()
        .map_err(|_| "fileReadError".to_string())?
        .len();
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; IO_BUF_SIZE];
    let mut processed: u64 = 0;
    let mut next_report: u64 = 16 * 1024 * 1024;
    loop {
        let n = file
            .read(&mut buf)
            .map_err(|_| "fileReadError".to_string())?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        processed += n as u64;
        if size > 0 && processed >= next_report {
            let pct = ((processed.saturating_mul(100)) / size).min(100) as u8;
            on_progress(pct);
            next_report = processed.saturating_add(16 * 1024 * 1024);
        }
    }
    on_progress(100);
    let fp = FileFingerprint {
        size,
        sha256: hex::encode(hasher.finalize()),
    };
    cache_fingerprint(path, &fp);
    Ok(fp)
}

pub fn file_fingerprint_cached(path: &Path) -> Result<FileFingerprint, String> {
    if let Some((size, mtime)) = file_meta_stamp(path)
        && let Ok(guard) = fp_cache().lock()
        && let Some((c_size, c_mtime, c_hash)) = guard.get(path)
        && *c_size == size
        && *c_mtime == mtime
    {
        return Ok(FileFingerprint {
            size,
            sha256: c_hash.clone(),
        });
    }
    file_fingerprint(path)
}

pub fn copy_and_hash(src: &Path, dst: &Path) -> Result<FileFingerprint, String> {
    copy_and_hash_with_progress(src, dst, &|_| {})
}

pub fn copy_and_hash_with_progress(
    src: &Path,
    dst: &Path,
    on_progress: &dyn Fn(u8),
) -> Result<FileFingerprint, String> {
    let mut reader = File::open(src).map_err(|_| "fileReadError".to_string())?;
    let total_size = reader
        .metadata()
        .map_err(|_| "fileReadError".to_string())?
        .len();
    let mut writer = File::create(dst).map_err(|_| "fileWriteError".to_string())?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; IO_BUF_SIZE];
    let mut total: u64 = 0;
    let mut next_report: u64 = 16 * 1024 * 1024;
    loop {
        let n = reader
            .read(&mut buf)
            .map_err(|_| "fileReadError".to_string())?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        writer
            .write_all(&buf[..n])
            .map_err(|_| "fileWriteError".to_string())?;
        total += n as u64;
        if total_size > 0 && total >= next_report {
            let pct = ((total.saturating_mul(100)) / total_size).min(100) as u8;
            on_progress(pct);
            next_report = total.saturating_add(16 * 1024 * 1024);
        }
    }
    writer.flush().map_err(|_| "fileWriteError".to_string())?;
    on_progress(100);
    let fp = FileFingerprint {
        size: total,
        sha256: hex::encode(hasher.finalize()),
    };
    cache_fingerprint(dst, &fp);
    Ok(fp)
}

pub fn cleanup_orphan_temp_files(pck_dir: &Path) {
    let Ok(entries) = fs::read_dir(pck_dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        let name = entry.file_name().to_string_lossy().to_string();
        if let Some(suffix) = name.strip_prefix(".tmp")
            && suffix.len() >= 3
            && suffix.bytes().all(|b| b.is_ascii_alphanumeric())
        {
            let _ = fs::remove_file(path);
        }
    }
}

pub fn md5_digest(input: &[u8]) -> [u8; 16] {
    const SHIFTS: [u32; 64] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20, 5,
        9, 14, 20, 5, 9, 14, 20, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 6, 10,
        15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    ];
    const K: [u32; 64] = [
        0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613,
        0xfd469501, 0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193,
        0xa679438e, 0x49b40821, 0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d,
        0x02441453, 0xd8a1e681, 0xe7d3fbc8, 0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
        0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a, 0xfffa3942, 0x8771f681, 0x6d9d6122,
        0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70, 0x289b7ec6, 0xeaa127fa,
        0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665, 0xf4292244,
        0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
        0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb,
        0xeb86d391,
    ];

    let bit_len = (input.len() as u64).wrapping_mul(8);
    let mut msg = input.to_vec();
    msg.push(0x80);
    while (msg.len() % 64) != 56 {
        msg.push(0);
    }
    msg.extend_from_slice(&bit_len.to_le_bytes());

    let (mut a0, mut b0, mut c0, mut d0) = (0x67452301u32, 0xefcdab89, 0x98badcfe, 0x10325476);
    for chunk in msg.as_chunks::<64>().0 {
        let mut m = [0u32; 16];
        for (idx, word) in m.iter_mut().enumerate() {
            let off = idx * 4;
            *word =
                u32::from_le_bytes([chunk[off], chunk[off + 1], chunk[off + 2], chunk[off + 3]]);
        }
        let (mut a, mut b, mut c, mut d) = (a0, b0, c0, d0);
        for i in 0..64 {
            let (f, g) = match i {
                0..=15 => ((b & c) | ((!b) & d), i),
                16..=31 => ((d & b) | ((!d) & c), (5 * i + 1) % 16),
                32..=47 => (b ^ c ^ d, (3 * i + 5) % 16),
                _ => (c ^ (b | (!d)), (7 * i) % 16),
            };
            let sum = a.wrapping_add(f).wrapping_add(K[i]).wrapping_add(m[g]);
            a = d;
            d = c;
            c = b;
            b = b.wrapping_add(sum.rotate_left(SHIFTS[i]));
        }
        a0 = a0.wrapping_add(a);
        b0 = b0.wrapping_add(b);
        c0 = c0.wrapping_add(c);
        d0 = d0.wrapping_add(d);
    }
    let mut out = [0u8; 16];
    out[0..4].copy_from_slice(&a0.to_le_bytes());
    out[4..8].copy_from_slice(&b0.to_le_bytes());
    out[8..12].copy_from_slice(&c0.to_le_bytes());
    out[12..16].copy_from_slice(&d0.to_le_bytes());
    out
}

fn pad4_len(len: usize) -> usize {
    len + ((4 - (len % 4)) % 4)
}

fn read_le_u32(slice: &[u8], off: usize) -> Option<u32> {
    Some(u32::from_le_bytes(
        slice.get(off..off + 4)?.try_into().ok()?,
    ))
}

fn read_le_u64(slice: &[u8], off: usize) -> Option<u64> {
    Some(u64::from_le_bytes(
        slice.get(off..off + 8)?.try_into().ok()?,
    ))
}

#[derive(Clone)]
struct PckEntry {
    path: String,
    offset: u64,
    size: u64,
    md5: [u8; 16],
    flags: u32,
    pending_data: Option<Vec<u8>>,
}

struct PckArchive {
    path: PathBuf,
    flags: u32,
    file_base: u64,
    dir_offset: u64,
    dir_field: u64,
    dir_field_base: u64,
    dir_has_count: bool,
    res_prefix: bool,
    entries: Vec<PckEntry>,
}

impl PckArchive {
    fn open(path: &Path) -> Result<Self, String> {
        let mut file = File::open(path).map_err(|_| "fileReadError".to_string())?;
        let filesize = file
            .metadata()
            .map_err(|_| "fileReadError".to_string())?
            .len();
        let head_len = usize::try_from(filesize.min(HEAD_SCAN_LIMIT as u64)).unwrap_or(0);
        let mut head = vec![0u8; head_len];
        file.read_exact(&mut head)
            .map_err(|_| "fileReadError".to_string())?;

        if head.get(..4) != Some(PCK_MAGIC) {
            return Err("gameUpdatedOrModified".into());
        }
        let fmt = read_le_u32(&head, OFF_FORMAT).ok_or("gameUpdatedOrModified")?;
        if fmt < 3 {
            return Err("gameUpdatedOrModified".into());
        }
        let flags = read_le_u32(&head, OFF_FLAGS).ok_or("gameUpdatedOrModified")?;
        let file_base = read_le_u64(&head, OFF_FILE_BASE).ok_or("gameUpdatedOrModified")?;
        if flags & PACK_DIR_ENCRYPTED != 0 {
            return Err("gameUpdatedOrModified".into());
        }

        let rel = (flags & PACK_REL_FILEBASE) != 0;
        let mut fields = vec![OFF_DIR_OFFSET];
        for f in (24..112).step_by(8) {
            if f != OFF_DIR_OFFSET {
                fields.push(f);
            }
        }
        for field in fields {
            let Some(raw) = read_le_u64(&head, field) else {
                continue;
            };
            for base in [0u64, file_base] {
                let Some(target) = raw.checked_add(base) else {
                    continue;
                };
                if target <= file_base || target >= filesize {
                    continue;
                }
                for has_count in [true, false] {
                    if let Some(entries) = Self::parse_directory(
                        &mut file, filesize, file_base, rel, target, has_count,
                    )? {
                        let res_prefix = entries
                            .first()
                            .is_none_or(|first| first.path.starts_with("res://"));
                        return Ok(Self {
                            path: path.to_path_buf(),
                            flags,
                            file_base,
                            dir_offset: target,
                            dir_field: field as u64,
                            dir_field_base: base,
                            dir_has_count: has_count,
                            res_prefix,
                            entries,
                        });
                    }
                }
            }
        }
        Err("gameUpdatedOrModified".into())
    }

    fn parse_directory(
        file: &mut File,
        filesize: u64,
        file_base: u64,
        rel: bool,
        start: u64,
        has_count: bool,
    ) -> Result<Option<Vec<PckEntry>>, String> {
        let dir_len = filesize.saturating_sub(start);
        if dir_len == 0 || dir_len > 64 * 1024 * 1024 {
            return Ok(None);
        }
        file.seek(SeekFrom::Start(start))
            .map_err(|_| "fileReadError".to_string())?;
        let mut region = vec![0u8; usize::try_from(dir_len).map_err(|_| "fileReadError")?];
        file.read_exact(&mut region)
            .map_err(|_| "fileReadError".to_string())?;

        let mut pos = 0usize;
        let expected_count = if has_count {
            let Some(count) = read_le_u32(&region, 0) else {
                return Ok(None);
            };
            if count == 0 || count > MAX_PCK_ENTRIES {
                return Ok(None);
            }
            pos = 4;
            Some(count)
        } else {
            None
        };

        let mut entries = Vec::new();
        while pos < region.len() {
            if expected_count.is_some_and(|c| entries.len() >= c as usize) {
                break;
            }
            let Some(plen) = read_le_u32(&region, pos) else {
                return Ok(None);
            };
            pos += 4;
            if !(4..=4096).contains(&plen) || plen % 4 != 0 {
                return Ok(None);
            }
            let plen_usize = plen as usize;
            let Some(raw_path) = region.get(pos..pos + plen_usize) else {
                return Ok(None);
            };
            pos += plen_usize;
            let trimmed = match raw_path.iter().rposition(|&b| b != 0) {
                Some(last) => &raw_path[..=last],
                None => return Ok(None),
            };
            let Ok(path_str) = std::str::from_utf8(trimmed) else {
                return Ok(None);
            };
            if path_str.is_empty() {
                return Ok(None);
            }
            let (Some(off), Some(size)) =
                (read_le_u64(&region, pos), read_le_u64(&region, pos + 8))
            else {
                return Ok(None);
            };
            pos += 16;
            let Some(md5_slice) = region.get(pos..pos + 16) else {
                return Ok(None);
            };
            let mut md5 = [0u8; 16];
            md5.copy_from_slice(md5_slice);
            pos += 16;
            let Some(eflags) = read_le_u32(&region, pos) else {
                return Ok(None);
            };
            pos += 4;

            let abs_off = if rel {
                let Some(val) = off.checked_add(file_base) else {
                    return Ok(None);
                };
                val
            } else {
                off
            };
            let Some(end) = abs_off.checked_add(size) else {
                return Ok(None);
            };
            if end > filesize {
                return Ok(None);
            }
            entries.push(PckEntry {
                path: path_str.to_string(),
                offset: abs_off,
                size,
                md5,
                flags: eflags,
                pending_data: None,
            });
        }
        if entries.is_empty() || pos != region.len() {
            return Ok(None);
        }
        if expected_count.is_some_and(|c| entries.len() != c as usize) {
            return Ok(None);
        }
        Ok(Some(entries))
    }

    fn norm(&self, res_path: &str) -> String {
        match (self.res_prefix, res_path.strip_prefix("res://")) {
            (true, None) => format!("res://{res_path}"),
            (false, Some(bare)) => bare.to_string(),
            _ => res_path.to_string(),
        }
    }

    fn read_file(&self, res_path: &str) -> Result<Option<Vec<u8>>, String> {
        let key = self.norm(res_path);
        let Some(entry) = self.entries.iter().find(|e| e.path == key) else {
            return Ok(None);
        };
        if let Some(data) = &entry.pending_data {
            return Ok(Some(data.clone()));
        }
        let mut file = File::open(&self.path).map_err(|_| "fileReadError".to_string())?;
        file.seek(SeekFrom::Start(entry.offset))
            .map_err(|_| "fileReadError".to_string())?;
        let mut buf = vec![0u8; usize::try_from(entry.size).map_err(|_| "fileReadError")?];
        file.read_exact(&mut buf)
            .map_err(|_| "fileReadError".to_string())?;
        Ok(Some(buf))
    }

    fn put(&mut self, res_path: &str, data: Vec<u8>) {
        let key = self.norm(res_path);
        let md5 = md5_digest(&data);
        let size = data.len() as u64;
        if let Some(existing) = self.entries.iter_mut().find(|e| e.path == key) {
            existing.size = size;
            existing.md5 = md5;
            existing.pending_data = Some(data);
        } else {
            self.entries.push(PckEntry {
                path: key,
                offset: 0,
                size,
                md5,
                flags: 0,
                pending_data: Some(data),
            });
        }
    }

    fn encode_index(&self, sorted: &[&PckEntry]) -> Vec<u8> {
        let rel = (self.flags & PACK_REL_FILEBASE) != 0;
        let mut out = Vec::new();
        if self.dir_has_count {
            out.extend_from_slice(&(sorted.len() as u32).to_le_bytes());
        }
        for e in sorted {
            let pbytes = e.path.as_bytes();
            let padded_len = pad4_len(pbytes.len()).max(4);
            let stored_off = if rel {
                e.offset.saturating_sub(self.file_base)
            } else {
                e.offset
            };
            out.extend_from_slice(&(padded_len as u32).to_le_bytes());
            out.extend_from_slice(pbytes);
            out.resize(out.len() + (padded_len - pbytes.len()), 0);
            out.extend_from_slice(&stored_off.to_le_bytes());
            out.extend_from_slice(&e.size.to_le_bytes());
            out.extend_from_slice(&e.md5);
            out.extend_from_slice(&e.flags.to_le_bytes());
        }
        out
    }

    fn append_patch_v3(&mut self) -> Result<u64, String> {
        let mut file = OpenOptions::new()
            .read(true)
            .write(true)
            .open(&self.path)
            .map_err(|e| match e.kind() {
                io::ErrorKind::PermissionDenied => "gamePermissionDenied".to_string(),
                _ => "fileWriteError".to_string(),
            })?;
        file.seek(SeekFrom::End(0))
            .map_err(|_| "fileWriteError".to_string())?;
        for entry in &mut self.entries {
            if let Some(data) = &entry.pending_data {
                entry.offset = file
                    .stream_position()
                    .map_err(|_| "fileWriteError".to_string())?;
                file.write_all(data)
                    .map_err(|_| "fileWriteError".to_string())?;
            }
        }
        let new_dir = file
            .stream_position()
            .map_err(|_| "fileWriteError".to_string())?;
        let mut sorted: Vec<&PckEntry> = self.entries.iter().collect();
        sorted.sort_by(|a, b| a.path.cmp(&b.path));
        let index = self.encode_index(&sorted);
        file.write_all(&index)
            .map_err(|_| "fileWriteError".to_string())?;
        file.flush().map_err(|_| "fileWriteError".to_string())?;

        let ptr = new_dir
            .checked_sub(self.dir_field_base)
            .ok_or("fileWriteError")?;
        file.seek(SeekFrom::Start(self.dir_field))
            .map_err(|_| "fileWriteError".to_string())?;
        file.write_all(&ptr.to_le_bytes())
            .map_err(|_| "fileWriteError".to_string())?;
        file.sync_all().map_err(|_| "fileWriteError".to_string())?;
        self.dir_offset = new_dir;
        Ok(new_dir)
    }
}

fn read_cursor_u32(cursor: &mut Cursor<&[u8]>) -> Result<u32, String> {
    let mut b = [0u8; 4];
    cursor
        .read_exact(&mut b)
        .map_err(|_| "gameUpdatedOrModified".to_string())?;
    Ok(u32::from_le_bytes(b))
}

fn ecfg_parse(data: &[u8]) -> Result<Vec<(String, Vec<u8>)>, String> {
    if data.get(..4) != Some(ECFG_MAGIC) {
        return Err("gameUpdatedOrModified".into());
    }
    let mut cursor = Cursor::new(&data[4..]);
    let count = read_cursor_u32(&mut cursor)?;
    let mut entries = Vec::with_capacity(count.min(4096) as usize);
    for _ in 0..count {
        let klen = read_cursor_u32(&mut cursor)? as usize;
        let mut key_bytes = vec![0u8; klen];
        cursor
            .read_exact(&mut key_bytes)
            .map_err(|_| "gameUpdatedOrModified".to_string())?;
        let key = String::from_utf8(key_bytes).map_err(|_| "gameUpdatedOrModified")?;
        let vlen = read_cursor_u32(&mut cursor)? as usize;
        let mut val_bytes = vec![0u8; vlen];
        cursor
            .read_exact(&mut val_bytes)
            .map_err(|_| "gameUpdatedOrModified".to_string())?;
        entries.push((key, val_bytes));
    }
    Ok(entries)
}

fn ecfg_build(entries: &[(String, Vec<u8>)]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(ECFG_MAGIC);
    out.extend_from_slice(&(entries.len() as u32).to_le_bytes());
    for (key, val) in entries {
        let kb = key.as_bytes();
        out.extend_from_slice(&(kb.len() as u32).to_le_bytes());
        out.extend_from_slice(kb);
        out.extend_from_slice(&(val.len() as u32).to_le_bytes());
        out.extend_from_slice(val);
    }
    out
}

fn enc_godot_string(value: &str) -> Vec<u8> {
    let b = value.as_bytes();
    let mut out = Vec::with_capacity(8 + pad4_len(b.len()));
    out.extend_from_slice(&4u32.to_le_bytes());
    out.extend_from_slice(&(b.len() as u32).to_le_bytes());
    out.extend_from_slice(b);
    let pad = (4 - (out.len() % 4)) % 4;
    out.resize(out.len() + pad, 0);
    out
}

pub fn sidecar_path(pck_dir: &Path) -> PathBuf {
    pck_dir.join(LOADER_SIDECAR)
}

fn expected_stamp() -> String {
    let boot_hash = hex::encode(Sha256::digest(BOOTSTRAP_SRC.as_bytes()));
    format!("{LOADER_VERSION}:{}", &boot_hash[..16])
}

fn collect_dynamic_sidecar_paths(pck_dir: &Path) -> Vec<(PathBuf, String)> {
    let mut out = Vec::new();
    let mut known_lower: std::collections::BTreeSet<String> = KNOWN_EXTERNAL_SIDECARS
        .iter()
        .map(|(f, _)| f.to_ascii_lowercase())
        .collect();
    known_lower.insert("machine party.pck".to_string());
    known_lower.insert(LOADER_SIDECAR.to_ascii_lowercase());

    let Ok(entries) = fs::read_dir(pck_dir) else {
        return out;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        let name = entry.file_name().to_string_lossy().to_string();
        let lower = name.to_ascii_lowercase();
        if known_lower.contains(&lower) {
            continue;
        }
        if lower.ends_with(".pck")
            || lower.ends_with(".pck.bak")
            || lower.ends_with(".restore.dat")
            || lower.ends_with(".modloader.json")
        {
            out.push((path, format!("External Mod File ({name})")));
        }
    }
    out.sort_by(|a, b| a.1.cmp(&b.1));
    out
}

fn scan_external_sidecars(pck_dir: &Path) -> Vec<String> {
    let mut out: Vec<String> = KNOWN_EXTERNAL_SIDECARS
        .iter()
        .filter(|(filename, _)| pck_dir.join(filename).is_file())
        .map(|(filename, label)| format!("{label} ({filename})"))
        .collect();
    for (_, label) in collect_dynamic_sidecar_paths(pck_dir) {
        out.push(label);
    }
    out
}

pub fn remove_external_sidecars(pck_dir: &Path) -> Result<Vec<String>, String> {
    remove_external_sidecars_safe(pck_dir, false)
}

pub fn remove_external_sidecars_safe(
    pck_dir: &Path,
    preserve_overtime_restore: bool,
) -> Result<Vec<String>, String> {
    let mut removed = Vec::new();
    for (filename, label) in KNOWN_EXTERNAL_SIDECARS {
        if preserve_overtime_restore
            && (*filename == "overtime_restore.dat" || *filename == "mp8_restore.dat")
        {
            continue;
        }
        let path = pck_dir.join(filename);
        if path.is_file() {
            fs::remove_file(&path).map_err(|_| "fileWriteError".to_string())?;
            removed.push(format!("{label} ({filename})"));
        }
    }
    for (path, label) in collect_dynamic_sidecar_paths(pck_dir) {
        if path.is_file() {
            fs::remove_file(&path).map_err(|_| "fileWriteError".to_string())?;
            removed.push(label);
        }
    }
    Ok(removed)
}

pub fn inspect_pck(pck_dir: &Path) -> PckInspection {
    let sidecar_findings = scan_external_sidecars(pck_dir);
    let pck_path = pck_dir.join("Machine Party.pck");

    let pck = match PckArchive::open(&pck_path) {
        Ok(archive) => archive,
        Err(_) => {
            let mut findings = vec!["Machine Party.pck (unreadable or modified)".to_string()];
            findings.extend(sidecar_findings);
            return PckInspection {
                integrity: PckIntegrity::MismatchOrModified,
                findings,
                pck_is_clean_vanilla: false,
                error_key: Some("gameUpdatedOrModified".into()),
            };
        }
    };

    let entries = match pck
        .read_file(PROJECT_BINARY_RES)
        .ok()
        .flatten()
        .and_then(|pb| ecfg_parse(&pb).ok())
    {
        Some(entries) => entries,
        None => {
            let mut findings = vec!["Machine Party.pck (unreadable or modified)".to_string()];
            findings.extend(sidecar_findings);
            return PckInspection {
                integrity: PckIntegrity::MismatchOrModified,
                findings,
                pck_is_clean_vanilla: false,
                error_key: Some("gameUpdatedOrModified".into()),
            };
        }
    };

    let has_autoload_modloader = entries.iter().any(|(k, _)| k == AUTOLOAD_KEY);
    let stamp_bytes = pck.read_file(STAMP_RES).ok().flatten();
    let has_stamp = stamp_bytes.is_some();
    let has_overtime_marker = [NETWORK_MANAGER_RES, NETWORK_MANAGER_GDC_RES]
        .iter()
        .any(|res| {
            pck.read_file(res).ok().flatten().is_some_and(|bytes| {
                bytes
                    .windows(OVERTIME_MARKER.len())
                    .any(|window| window == OVERTIME_MARKER)
            })
        });

    let mut pck_findings = Vec::new();
    if has_overtime_marker {
        pck_findings.push("MachineParty-Overtime (PCK)".to_string());
    }
    let pck_is_clean_vanilla = !has_autoload_modloader && !has_stamp && !has_overtime_marker;

    match read_managed_marker(pck_dir) {
        Err(err_key) => {
            let mut findings = vec![format!("{err_key} ({LOADER_SIDECAR})")];
            findings.extend(pck_findings);
            findings.extend(sidecar_findings);
            PckInspection {
                integrity: PckIntegrity::MismatchOrModified,
                findings,
                pck_is_clean_vanilla,
                error_key: Some(err_key),
            }
        }
        Ok(Some(state)) => {
            let live_size = fs::metadata(&pck_path).map(|m| m.len()).unwrap_or(0);
            if live_size == state.patched_size
                && has_autoload_modloader
                && file_fingerprint_cached(&pck_path).is_ok_and(|fp| {
                    fp.size == state.patched_size
                        && fp.sha256.eq_ignore_ascii_case(&state.patched_sha256)
                })
            {
                let mut findings = pck_findings;
                findings.extend(sidecar_findings);
                return PckInspection {
                    integrity: PckIntegrity::MpgmInstalled,
                    findings,
                    pck_is_clean_vanilla: false,
                    error_key: None,
                };
            }

            if pck_is_clean_vanilla
                || (live_size == state.vanilla_size
                    && file_fingerprint_cached(&pck_path).is_ok_and(|fp| {
                        fp.size == state.vanilla_size
                            && fp.sha256.eq_ignore_ascii_case(&state.vanilla_sha256)
                    }))
            {
                return PckInspection {
                    integrity: PckIntegrity::StaleSidecarOnVanilla,
                    findings: sidecar_findings,
                    pck_is_clean_vanilla: true,
                    error_key: None,
                };
            }

            let mut findings = vec!["Machine Party.pck (fingerprint mismatch)".to_string()];
            findings.extend(pck_findings);
            findings.extend(sidecar_findings);
            PckInspection {
                integrity: PckIntegrity::MismatchOrModified,
                findings,
                pck_is_clean_vanilla: false,
                error_key: Some("gameUpdatedOrModified".into()),
            }
        }
        Ok(None) => {
            if has_overtime_marker {
                let mut findings = pck_findings;
                findings.extend(sidecar_findings);
                PckInspection {
                    integrity: PckIntegrity::OtherModDetected,
                    findings,
                    pck_is_clean_vanilla: false,
                    error_key: Some("otherModsDetected".into()),
                }
            } else if has_autoload_modloader || has_stamp {
                pck_findings.push("External ModLoader (PCK)".to_string());
                let mut findings = pck_findings;
                findings.extend(sidecar_findings);
                PckInspection {
                    integrity: PckIntegrity::OtherModDetected,
                    findings,
                    pck_is_clean_vanilla: false,
                    error_key: Some("externalLoaderPresent".into()),
                }
            } else {
                PckInspection {
                    integrity: PckIntegrity::CleanVanilla,
                    findings: sidecar_findings,
                    pck_is_clean_vanilla: true,
                    error_key: None,
                }
            }
        }
    }
}

pub fn read_managed_marker(pck_dir: &Path) -> Result<Option<ManagedLoaderState>, String> {
    let path = sidecar_path(pck_dir);
    let bytes = match fs::read(&path) {
        Ok(b) => b,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(_) => return Err("fileReadError".into()),
    };
    let state: ManagedLoaderState =
        serde_json::from_slice(&bytes).map_err(|_| "restoreCorrupt".to_string())?;
    if state.managed_by != MANAGED_BY {
        return Err("externalLoaderPresent".into());
    }
    Ok(Some(state))
}

#[cfg(test)]
pub fn ensure_loader_installed(
    pck_dir: &Path,
    backup_pck: &Path,
) -> Result<ManagedLoaderState, String> {
    ensure_loader_installed_with_progress(pck_dir, backup_pck, &|_, _| {})
}

pub fn ensure_loader_installed_with_progress(
    pck_dir: &Path,
    backup_pck: &Path,
    on_progress: &dyn Fn(&str, u8),
) -> Result<ManagedLoaderState, String> {
    cleanup_orphan_temp_files(pck_dir);
    let pck_path = pck_dir.join("Machine Party.pck");
    let expected = expected_stamp();
    let live_size = fs::metadata(&pck_path)
        .map_err(|_| "fileReadError".to_string())?
        .len();

    if let Some(existing) = read_managed_marker(pck_dir)? {
        let current = file_fingerprint_cached(&pck_path)?;
        if current.size == existing.patched_size
            && current
                .sha256
                .eq_ignore_ascii_case(&existing.patched_sha256)
        {
            let stamp_ok = PckArchive::open(&pck_path)
                .ok()
                .and_then(|arc| arc.read_file(STAMP_RES).ok().flatten())
                .is_some_and(|b| b == expected.as_bytes());
            if existing.loader_version == LOADER_VERSION && stamp_ok {
                return Ok(existing);
            }
            // Loader version or bootstrap stamp changed: cleanly restore vanilla before re-patching.
            let _ = restore_managed_loader(pck_dir, backup_pck)?;
        } else if (current.size == existing.vanilla_size
            && current
                .sha256
                .eq_ignore_ascii_case(&existing.vanilla_sha256))
            || inspect_pck(pck_dir).pck_is_clean_vanilla
        {
            let _ = fs::remove_file(sidecar_path(pck_dir));
        } else {
            return Err("gameUpdatedOrModified".into());
        }
    }

    let precheck = inspect_pck(pck_dir);
    if precheck.integrity == PckIntegrity::MismatchOrModified {
        return Err(precheck
            .error_key
            .unwrap_or_else(|| "gameUpdatedOrModified".to_string()));
    }

    if let Some(parent) = backup_pck.parent() {
        fs::create_dir_all(parent).map_err(|_| "fileWriteError".to_string())?;
    }

    // Back up Machine Party.pck and compute its SHA-256 in a single pass when backup is absent or stale.
    let backup_size = fs::metadata(backup_pck).ok().map(|m| m.len());
    let vanilla = if backup_size == Some(live_size) {
        let pck_fp = file_fingerprint_with_progress(&pck_path, &|pct| {
            on_progress("backup", 10 + (pct / 5));
        })?;
        let bak_fp = file_fingerprint_with_progress(backup_pck, &|pct| {
            on_progress("backup", 30 + (pct / 4));
        })?;
        if bak_fp == pck_fp {
            pck_fp
        } else {
            let copied_fp = copy_and_hash_with_progress(&pck_path, backup_pck, &|pct| {
                on_progress("backup", 10 + ((pct as u16 * 45) / 100) as u8);
            })?;
            if copied_fp != pck_fp {
                return Err("fileWriteError".into());
            }
            cache_fingerprint(&pck_path, &copied_fp);
            copied_fp
        }
    } else {
        let copied_fp = copy_and_hash_with_progress(&pck_path, backup_pck, &|pct| {
            on_progress("backup", 10 + ((pct as u16 * 45) / 100) as u8);
        })?;
        cache_fingerprint(&pck_path, &copied_fp);
        copied_fp
    };

    on_progress("patching", 60);
    let mut pck = PckArchive::open(&pck_path)?;
    let Some(pb) = pck.read_file(PROJECT_BINARY_RES)? else {
        return Err("gameUpdatedOrModified".into());
    };
    let entries = ecfg_parse(&pb)?;
    let mut new_entries = vec![(AUTOLOAD_KEY.to_string(), enc_godot_string(AUTOLOAD_VALUE))];
    for (k, v) in entries {
        if k != AUTOLOAD_KEY {
            new_entries.push((k, v));
        }
    }

    let vanilla_dir_offset = pck.dir_offset;
    let dir_field = pck.dir_field;
    let dir_field_base = pck.dir_field_base;

    pck.put(PROJECT_BINARY_RES, ecfg_build(&new_entries));
    pck.put(BOOTSTRAP_RES, BOOTSTRAP_SRC.as_bytes().to_vec());
    pck.put(STAMP_RES, expected.into_bytes());

    if let Err(err) = pck.append_patch_v3() {
        let _ = copy_and_hash(backup_pck, &pck_path);
        invalidate_fingerprint(&pck_path);
        return Err(err);
    }

    let verify_ok = PckArchive::open(&pck_path)
        .ok()
        .and_then(|v| v.read_file(BOOTSTRAP_RES).ok().flatten())
        .is_some_and(|b| b == BOOTSTRAP_SRC.as_bytes());
    if !verify_ok {
        let _ = copy_and_hash(backup_pck, &pck_path);
        invalidate_fingerprint(&pck_path);
        return Err("installFailed".into());
    }

    invalidate_fingerprint(&pck_path);
    let patched = file_fingerprint_with_progress(&pck_path, &|pct| {
        on_progress("verifying", 65 + ((pct as u16 * 17) / 100) as u8);
    })?;
    let state = ManagedLoaderState {
        managed_by: MANAGED_BY.into(),
        loader_version: LOADER_VERSION.into(),
        vanilla_dir_offset,
        vanilla_size: vanilla.size,
        vanilla_sha256: vanilla.sha256,
        dir_field,
        dir_field_base,
        patched_size: patched.size,
        patched_sha256: patched.sha256.clone(),
    };
    let state_bytes = serde_json::to_vec_pretty(&state).map_err(|_| "fileWriteError")?;
    fs::write(sidecar_path(pck_dir), state_bytes).map_err(|_| "fileWriteError")?;
    cache_fingerprint(&pck_path, &patched);
    Ok(state)
}

pub fn restore_managed_loader(
    pck_dir: &Path,
    backup_pck: &Path,
) -> Result<FileFingerprint, String> {
    let state = read_managed_marker(pck_dir)?.ok_or_else(|| "loaderNotInstalled".to_string())?;
    let pck_path = pck_dir.join("Machine Party.pck");
    let current = file_fingerprint_cached(&pck_path)?;

    if (current.size == state.vanilla_size
        && current.sha256.eq_ignore_ascii_case(&state.vanilla_sha256))
        || inspect_pck(pck_dir).pck_is_clean_vanilla
    {
        let _ = fs::remove_file(sidecar_path(pck_dir));
        return Ok(current);
    }
    if current.size != state.patched_size
        || !current.sha256.eq_ignore_ascii_case(&state.patched_sha256)
    {
        return Err("gameUpdatedOrModified".into());
    }

    let candidate = tempfile::NamedTempFile::new_in(pck_dir)
        .map_err(|_| "fileWriteError".to_string())?
        .into_temp_path();

    let ptr = state
        .vanilla_dir_offset
        .checked_sub(state.dir_field_base)
        .ok_or("restoreCorrupt")?;
    let ptr_bytes = ptr.to_le_bytes();

    // Single-pass streaming restore: copy exactly vanilla_size bytes, splice 8-byte dir_field,
    // and compute SHA-256 on the fly without re-reading the entire PCK.
    let mut restored = {
        let mut reader = File::open(&pck_path).map_err(|_| "fileReadError".to_string())?;
        let mut writer = File::create(&candidate).map_err(|_| "fileWriteError".to_string())?;
        let mut hasher = Sha256::new();
        let mut buf = vec![0u8; IO_BUF_SIZE];
        let mut written: u64 = 0;
        let patch_start = state.dir_field;
        let patch_end = patch_start.saturating_add(8);
        while written < state.vanilla_size {
            let remaining = (state.vanilla_size - written) as usize;
            let to_read = remaining.min(buf.len());
            let n = reader
                .read(&mut buf[..to_read])
                .map_err(|_| "fileReadError".to_string())?;
            if n == 0 {
                break;
            }
            let chunk_start = written;
            let chunk_end = written + n as u64;
            if chunk_end > patch_start && chunk_start < patch_end {
                let overlap_start = chunk_start.max(patch_start);
                let overlap_end = chunk_end.min(patch_end);
                for abs_off in overlap_start..overlap_end {
                    buf[(abs_off - chunk_start) as usize] =
                        ptr_bytes[(abs_off - patch_start) as usize];
                }
            }
            hasher.update(&buf[..n]);
            writer
                .write_all(&buf[..n])
                .map_err(|_| "fileWriteError".to_string())?;
            written += n as u64;
        }
        writer
            .sync_all()
            .map_err(|_| "fileWriteError".to_string())?;
        FileFingerprint {
            size: written,
            sha256: hex::encode(hasher.finalize()),
        }
    };

    if (restored.size != state.vanilla_size
        || !restored.sha256.eq_ignore_ascii_case(&state.vanilla_sha256))
        && backup_pck.is_file()
    {
        restored = copy_and_hash(backup_pck, &candidate)?;
    }
    if restored.size != state.vanilla_size
        || !restored.sha256.eq_ignore_ascii_case(&state.vanilla_sha256)
    {
        return Err("restoreVerifyFailed".into());
    }

    candidate
        .persist(&pck_path)
        .map_err(|_| "fileWriteError".to_string())?;
    let _ = fs::remove_file(sidecar_path(pck_dir));
    cache_fingerprint(&pck_path, &restored);
    Ok(restored)
}

#[cfg(test)]
pub(crate) fn build_synthetic_pck_v3() -> Vec<u8> {
    let pb_bytes = ecfg_build(&[
        (
            "autoload/Globals".to_string(),
            enc_godot_string("*res://autoloads/globals.gd"),
        ),
        (
            "application/config/name".to_string(),
            enc_godot_string("Machine Party"),
        ),
    ]);
    let other_bytes = b"extends Node\n".to_vec();
    let file_base = 112u64;
    let mut out = vec![0u8; file_base as usize];
    out[0..4].copy_from_slice(PCK_MAGIC);
    out[OFF_FORMAT..OFF_FORMAT + 4].copy_from_slice(&3u32.to_le_bytes());
    out[OFF_VERSION..OFF_VERSION + 4].copy_from_slice(&4u32.to_le_bytes());
    out[OFF_VERSION + 4..OFF_VERSION + 8].copy_from_slice(&5u32.to_le_bytes());
    out[OFF_VERSION + 8..OFF_VERSION + 12].copy_from_slice(&2u32.to_le_bytes());
    out[OFF_FLAGS..OFF_FLAGS + 4].copy_from_slice(&0u32.to_le_bytes());
    out[OFF_FILE_BASE..OFF_FILE_BASE + 8].copy_from_slice(&file_base.to_le_bytes());

    let off1 = out.len() as u64;
    out.extend_from_slice(&other_bytes);
    let off2 = out.len() as u64;
    out.extend_from_slice(&pb_bytes);
    let dir_offset = out.len() as u64;
    out[OFF_DIR_OFFSET..OFF_DIR_OFFSET + 8].copy_from_slice(&dir_offset.to_le_bytes());

    let e1 = PckEntry {
        path: "res://autoloads/globals.gd".into(),
        offset: off1,
        size: other_bytes.len() as u64,
        md5: md5_digest(&other_bytes),
        flags: 0,
        pending_data: None,
    };
    let e2 = PckEntry {
        path: "res://project.binary".into(),
        offset: off2,
        size: pb_bytes.len() as u64,
        md5: md5_digest(&pb_bytes),
        flags: 0,
        pending_data: None,
    };
    let archive = PckArchive {
        path: PathBuf::new(),
        flags: 0,
        file_base,
        dir_offset,
        dir_field: OFF_DIR_OFFSET as u64,
        dir_field_base: 0,
        dir_has_count: true,
        res_prefix: true,
        entries: Vec::new(),
    };
    out.extend_from_slice(&archive.encode_index(&[&e1, &e2]));
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn write_vanilla_pck(dir: &Path) -> PathBuf {
        let pck = dir.join("Machine Party.pck");
        fs::write(&pck, build_synthetic_pck_v3()).unwrap();
        pck
    }

    #[test]
    fn patches_and_restores_pck_losslessly() {
        let dir = tempfile::tempdir().unwrap();
        let pck = write_vanilla_pck(dir.path());
        let backup = dir.path().join("backup.pck");
        let original = file_fingerprint(&pck).unwrap();

        let state = ensure_loader_installed(dir.path(), &backup).unwrap();
        assert_eq!(state.vanilla_sha256, original.sha256);
        assert_ne!(state.patched_sha256, original.sha256);

        let restored = restore_managed_loader(dir.path(), &backup).unwrap();
        assert_eq!(restored, original);
        assert!(!sidecar_path(dir.path()).exists());
    }

    #[test]
    fn inspect_detects_clean_vanilla_pck() {
        let dir = tempfile::tempdir().unwrap();
        write_vanilla_pck(dir.path());

        let inspection = inspect_pck(dir.path());
        assert_eq!(inspection.integrity, PckIntegrity::CleanVanilla);
        assert!(inspection.pck_is_clean_vanilla);
        assert!(inspection.findings.is_empty());
        assert_eq!(inspection.error_key, None);
    }

    #[test]
    fn inspect_detects_overtime_pck_and_coexists_on_install() {
        let dir = tempfile::tempdir().unwrap();
        let pck = write_vanilla_pck(dir.path());
        let backup = dir.path().join("backup.pck");

        let mut archive = PckArchive::open(&pck).unwrap();
        archive.put(
            NETWORK_MANAGER_RES,
            b"extends Node\nconst MP8_VERSION_TAG := \"overtime-1.7\"\n".to_vec(),
        );
        archive.append_patch_v3().unwrap();
        let pre_install = file_fingerprint(&pck).unwrap();

        let inspection = inspect_pck(dir.path());
        assert_eq!(inspection.integrity, PckIntegrity::OtherModDetected);
        assert!(!inspection.pck_is_clean_vanilla);
        assert_eq!(inspection.error_key.as_deref(), Some("otherModsDetected"));
        assert!(
            inspection
                .findings
                .iter()
                .any(|f| f == "MachineParty-Overtime (PCK)")
        );

        let state = ensure_loader_installed(dir.path(), &backup).unwrap();
        assert_eq!(state.vanilla_sha256, pre_install.sha256);
        assert_eq!(
            inspect_pck(dir.path()).integrity,
            PckIntegrity::MpgmInstalled
        );
        let restored = restore_managed_loader(dir.path(), &backup).unwrap();
        assert_eq!(restored, pre_install);
    }

    #[test]
    fn inspect_detects_foreign_modloader_and_coexists_on_install() {
        let dir = tempfile::tempdir().unwrap();
        let pck = write_vanilla_pck(dir.path());
        let backup = dir.path().join("backup.pck");

        let mut archive = PckArchive::open(&pck).unwrap();
        let pb = archive.read_file(PROJECT_BINARY_RES).unwrap().unwrap();
        let mut entries = ecfg_parse(&pb).unwrap();
        entries.insert(
            0,
            (
                AUTOLOAD_KEY.to_string(),
                enc_godot_string("*res://foreign_modloader.gd"),
            ),
        );
        archive.put(PROJECT_BINARY_RES, ecfg_build(&entries));
        archive.append_patch_v3().unwrap();
        let pre_install = file_fingerprint(&pck).unwrap();

        let inspection = inspect_pck(dir.path());
        assert_eq!(inspection.integrity, PckIntegrity::OtherModDetected);
        assert!(!inspection.pck_is_clean_vanilla);
        assert_eq!(
            inspection.error_key.as_deref(),
            Some("externalLoaderPresent")
        );
        assert!(
            inspection
                .findings
                .iter()
                .any(|f| f == "External ModLoader (PCK)")
        );

        ensure_loader_installed(dir.path(), &backup).unwrap();
        assert_eq!(
            inspect_pck(dir.path()).integrity,
            PckIntegrity::MpgmInstalled
        );
        let restored = restore_managed_loader(dir.path(), &backup).unwrap();
        assert_eq!(restored, pre_install);
    }

    #[test]
    fn inspect_detects_external_sidecars() {
        let dir = tempfile::tempdir().unwrap();
        write_vanilla_pck(dir.path());
        fs::write(dir.path().join("overtime_restore.dat"), b"restore").unwrap();
        fs::write(dir.path().join("Machine Party.pck.modloader.json"), b"{}").unwrap();

        let inspection = inspect_pck(dir.path());
        assert_eq!(inspection.integrity, PckIntegrity::CleanVanilla);
        assert!(
            inspection
                .findings
                .iter()
                .any(|f| f == "MachineParty-Overtime (overtime_restore.dat)")
        );
        assert!(inspection
            .findings
            .iter()
            .any(|f| f == "MPML / Machine Party Mod Manager (Machine Party.pck.modloader.json)"));
    }

    #[test]
    fn inspect_detects_pck_mismatch_after_mpgm_install() {
        let dir = tempfile::tempdir().unwrap();
        let pck = write_vanilla_pck(dir.path());
        let backup = dir.path().join("backup.pck");
        ensure_loader_installed(dir.path(), &backup).unwrap();

        // Simulate external modification after MPGM install (e.g. Overtime overwritten PCK).
        let mut archive = PckArchive::open(&pck).unwrap();
        archive.put(
            NETWORK_MANAGER_RES,
            b"extends Node\nconst MP8_VERSION_TAG := \"overtime-1.7\"\n".to_vec(),
        );
        archive.append_patch_v3().unwrap();

        let inspection = inspect_pck(dir.path());
        assert_eq!(inspection.integrity, PckIntegrity::MismatchOrModified);
        assert_eq!(
            inspection.error_key.as_deref(),
            Some("gameUpdatedOrModified")
        );
        assert!(
            inspection
                .findings
                .iter()
                .any(|f| f == "Machine Party.pck (fingerprint mismatch)")
        );
        assert!(
            inspection
                .findings
                .iter()
                .any(|f| f == "MachineParty-Overtime (PCK)")
        );

        let err = restore_managed_loader(dir.path(), &backup).unwrap_err();
        assert_eq!(err, "gameUpdatedOrModified");
    }

    #[test]
    fn recovers_cleanly_after_steam_restores_vanilla_pck() {
        let dir = tempfile::tempdir().unwrap();
        let pck = write_vanilla_pck(dir.path());
        let backup = dir.path().join("backup.pck");
        ensure_loader_installed(dir.path(), &backup).unwrap();

        // Write a stale sidecar whose recorded vanilla_sha256 doesn't match the new Steam vanilla PCK.
        let mut state = read_managed_marker(dir.path()).unwrap().unwrap();
        state.vanilla_sha256 = "0".repeat(64);
        fs::write(
            sidecar_path(dir.path()),
            serde_json::to_vec_pretty(&state).unwrap(),
        )
        .unwrap();

        // Steam repair restores clean vanilla PCK bytes.
        fs::write(&pck, build_synthetic_pck_v3()).unwrap();

        let inspection = inspect_pck(dir.path());
        assert_eq!(inspection.integrity, PckIntegrity::StaleSidecarOnVanilla);
        assert!(inspection.pck_is_clean_vanilla);
        assert_eq!(inspection.error_key, None);

        // Fresh reinstall succeeds cleanly without getting stuck on stale vanilla_sha256.
        let reinstalled = ensure_loader_installed(dir.path(), &backup).unwrap();
        assert_eq!(
            inspect_pck(dir.path()).integrity,
            PckIntegrity::MpgmInstalled
        );
        assert_ne!(reinstalled.vanilla_sha256, "0".repeat(64));
    }

    #[test]
    fn inspect_detects_overtime_gdc_in_pck_and_coexists() {
        let dir = tempfile::tempdir().unwrap();
        let pck = write_vanilla_pck(dir.path());
        let backup = dir.path().join("backup.pck");

        let mut archive = PckArchive::open(&pck).unwrap();
        archive.put(
            NETWORK_MANAGER_GDC_RES,
            b"GDSC_MOCK\0MP8_VERSION_TAG\0overtime-1.7\0".to_vec(),
        );
        archive.append_patch_v3().unwrap();

        let inspection = inspect_pck(dir.path());
        assert_eq!(inspection.integrity, PckIntegrity::OtherModDetected);
        assert_eq!(inspection.error_key.as_deref(), Some("otherModsDetected"));
        assert!(
            inspection
                .findings
                .iter()
                .any(|f| f == "MachineParty-Overtime (PCK)")
        );
        ensure_loader_installed(dir.path(), &backup).unwrap();
        assert_eq!(
            inspect_pck(dir.path()).integrity,
            PckIntegrity::MpgmInstalled
        );
    }

    #[test]
    fn cleans_orphan_temp_files_and_upgrades_changed_stamp_smoothly() {
        let dir = tempfile::tempdir().unwrap();
        let pck = write_vanilla_pck(dir.path());
        let backup = dir.path().join("backup.pck");
        let original = file_fingerprint(&pck).unwrap();

        let orphan_tmp = dir.path().join(".tmpIOJSKs");
        fs::write(&orphan_tmp, b"leftover").unwrap();
        assert!(orphan_tmp.is_file());

        ensure_loader_installed(dir.path(), &backup).unwrap();
        assert!(!orphan_tmp.exists());

        // Simulate an older MPGM bootstrap stamp inside the installed PCK and update sidecar hash.
        let mut archive = PckArchive::open(&pck).unwrap();
        archive.put(STAMP_RES, b"3:oldstamp00000000".to_vec());
        archive.append_patch_v3().unwrap();
        let old_patched = file_fingerprint(&pck).unwrap();
        let mut state = read_managed_marker(dir.path()).unwrap().unwrap();
        state.patched_size = old_patched.size;
        state.patched_sha256 = old_patched.sha256;
        fs::write(
            sidecar_path(dir.path()),
            serde_json::to_vec_pretty(&state).unwrap(),
        )
        .unwrap();

        assert_eq!(
            inspect_pck(dir.path()).integrity,
            PckIntegrity::MpgmInstalled
        );

        ensure_loader_installed(dir.path(), &backup).unwrap();
        let upgraded_archive = PckArchive::open(&pck).unwrap();
        assert_eq!(
            upgraded_archive.read_file(STAMP_RES).unwrap(),
            Some(expected_stamp().into_bytes())
        );

        let restored = restore_managed_loader(dir.path(), &backup).unwrap();
        assert_eq!(restored, original);
    }

    #[test]
    fn recovers_cleanly_when_steam_updates_pck_to_newer_version() {
        let dir = tempfile::tempdir().unwrap();
        let pck = write_vanilla_pck(dir.path());
        let backup = dir.path().join("backup.pck");
        ensure_loader_installed(dir.path(), &backup).unwrap();

        // Simulate Steam updating Machine Party.pck to a brand-new official version
        // with extra scripts/assets while the old .mpgm-loader.json sidecar remains on disk.
        let fresh_pck_bytes = build_synthetic_pck_v3();
        fs::write(&pck, &fresh_pck_bytes).unwrap();
        let mut fresh_archive = PckArchive::open(&pck).unwrap();
        fresh_archive.put(
            "res://minigames/new_official_game/main.gdc",
            b"NEW_VER_DATA".to_vec(),
        );
        fresh_archive.append_patch_v3().unwrap();
        let updated_vanilla_fp = file_fingerprint(&pck).unwrap();

        let inspection = inspect_pck(dir.path());
        assert_eq!(inspection.integrity, PckIntegrity::StaleSidecarOnVanilla);
        assert!(inspection.pck_is_clean_vanilla);
        assert_eq!(inspection.error_key, None);

        let reinstalled = ensure_loader_installed(dir.path(), &backup).unwrap();
        assert_eq!(reinstalled.vanilla_sha256, updated_vanilla_fp.sha256);
        assert_eq!(
            inspect_pck(dir.path()).integrity,
            PckIntegrity::MpgmInstalled
        );

        let restored = restore_managed_loader(dir.path(), &backup).unwrap();
        assert_eq!(restored, updated_vanilla_fp);
    }
}

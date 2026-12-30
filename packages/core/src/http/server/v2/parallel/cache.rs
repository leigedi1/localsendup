//! Best-effort private checkpoints. A cache hit is never trusted by name or
//! length: the sender must supply the current digest and the bytes are rehashed.
use super::{sha256_hex, Bytes, FileDto, PART_BYTES};
use std::{
    path::PathBuf,
    time::{Duration, SystemTime},
};
use tokio::{
    fs,
    io::{AsyncReadExt, AsyncSeekExt, AsyncWriteExt, SeekFrom},
};

const TTL: Duration = Duration::from_secs(24 * 3600);
const MAX_BYTES: u64 = 2 * 1024 * 1024 * 1024;

fn root() -> Option<PathBuf> {
    if cfg!(target_os = "android") {
        std::env::var_os("LSU_PRIVATE_CACHE")
            .map(PathBuf::from)
            .map(|p| p.join("chunks-v1"))
    } else if cfg!(windows) {
        std::env::var_os("LOCALAPPDATA")
            .map(PathBuf::from)
            .map(|p| p.join("localsendup").join("chunks-v1"))
    } else {
        None
    }
}

fn usable(meta: &std::fs::Metadata) -> bool {
    meta.is_file()
        && meta.len() <= MAX_BYTES
        && meta
            .modified()
            .ok()
            .and_then(|m| m.elapsed().ok())
            .is_some_and(|age| age < TTL)
}

#[cfg(windows)]
fn available(path: &std::path::Path) -> Option<u64> {
    use std::os::windows::ffi::OsStrExt;
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetDiskFreeSpaceExW(
            path: *const u16,
            available: *mut u64,
            total: *mut u64,
            free: *mut u64,
        ) -> i32;
    }
    let path: Vec<u16> = path.as_os_str().encode_wide().chain([0]).collect();
    let mut bytes = 0;
    // SAFETY: a live NUL-terminated path, one writable output, two optional outputs.
    let ok = unsafe {
        GetDiskFreeSpaceExW(
            path.as_ptr(),
            &mut bytes,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
        )
    };
    (ok != 0).then_some(bytes)
}
#[cfg(target_os = "android")]
fn available(path: &std::path::Path) -> Option<u64> {
    use std::os::unix::ffi::OsStrExt;
    let path = std::ffi::CString::new(path.as_os_str().as_bytes()).ok()?;
    let mut stat = std::mem::MaybeUninit::<libc::statvfs>::uninit();
    // SAFETY: statvfs initializes the output if and only if the call succeeds.
    let stat = unsafe {
        if libc::statvfs(path.as_ptr(), stat.as_mut_ptr()) != 0 {
            return None;
        }
        stat.assume_init()
    };
    (stat.f_bavail as u64).checked_mul(stat.f_frsize as u64)
}
#[cfg(not(any(windows, target_os = "android")))]
fn available(_: &std::path::Path) -> Option<u64> {
    None
}

pub(super) struct Cache {
    size: u64,
    cursor: u64,
    path: Option<PathBuf>,
    file: Option<fs::File>,
}

impl Cache {
    pub fn key(peer: &str, file: &FileDto) -> String {
        sha256_hex(format!("{peer}\0{}\0{}", file.size, file.file_name).as_bytes())
    }
    pub async fn length(key: &str) -> Option<u64> {
        let meta = fs::symlink_metadata(root()?.join(key)).await.ok()?;
        (meta.len() > 0 && usable(&meta)).then_some(meta.len())
    }
    pub async fn read(key: &str, index: u64, len: usize, digest: &str) -> Option<Bytes> {
        let path = root()?.join(key);
        let offset = index.checked_mul(PART_BYTES as u64)?;
        let meta = fs::symlink_metadata(&path).await.ok()?;
        if !usable(&meta) || offset.checked_add(len as u64)? > meta.len() {
            return None;
        }
        let mut file = fs::File::open(path).await.ok()?;
        file.seek(SeekFrom::Start(offset)).await.ok()?;
        let mut bytes = vec![0; len];
        file.read_exact(&mut bytes).await.ok()?;
        (sha256_hex(&bytes) == digest).then(|| Bytes::from(bytes))
    }
    pub async fn open(key: &str, size: u64) -> Self {
        let mut cache = Self {
            file: None,
            path: None,
            size,
            cursor: 0,
        };
        let Some(root) = root() else {
            return cache;
        };
        if fs::create_dir_all(&root).await.is_err() {
            return cache;
        }
        let path = root.join(key);
        if let Ok(mut entries) = fs::read_dir(&root).await {
            let mut files = Vec::new();
            while let Ok(Some(e)) = entries.next_entry().await {
                let name = e.file_name();
                let name = name.to_string_lossy();
                if name.len() != 64 || !name.bytes().all(|c| c.is_ascii_hexdigit()) {
                    continue;
                }
                if let Ok(m) = fs::symlink_metadata(e.path()).await {
                    if !usable(&m) {
                        let _ = fs::remove_file(e.path()).await;
                    } else {
                        files.push((
                            m.modified().unwrap_or(SystemTime::UNIX_EPOCH),
                            m.len(),
                            e.path(),
                        ));
                    }
                }
            }
            files.sort_unstable();
            let mut total = 0;
            for (_, len, p) in files.into_iter().rev() {
                total += len;
                if total > MAX_BYTES {
                    let _ = fs::remove_file(p).await;
                }
            }
        }
        if fs::symlink_metadata(&path)
            .await
            .is_ok_and(|m| !m.is_file())
        {
            return cache;
        }
        cache.file = fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(false)
            .open(&path)
            .await
            .ok();
        cache.path = Some(path);
        cache
    }
    pub async fn put(&mut self, index: u64, data: &[u8], cached: bool) {
        if cached || self.file.is_none() {
            return;
        }
        let offset = index * PART_BYTES as u64;
        if offset >= MAX_BYTES {
            self.file = None;
            return;
        }
        // Recheck free space every 32 MiB and after skipping cached data.
        // Always leave room for the actual destination and a safety margin.
        if index.is_multiple_of(32) || offset != self.cursor {
            let Some(root) = root() else {
                return;
            };
            let free = tokio::task::spawn_blocking(move || available(&root))
                .await
                .ok()
                .flatten()
                .unwrap_or(0);
            if free
                < self
                    .size
                    .saturating_sub(offset)
                    .saturating_add(256 * 1024 * 1024)
            {
                self.file = None;
                return;
            }
        }
        let Some(f) = self.file.as_mut() else {
            return;
        };
        if (offset != self.cursor && f.seek(SeekFrom::Start(offset)).await.is_err())
            || f.write_all(data).await.is_err()
            || f.flush().await.is_err()
        {
            self.file = None;
        }
        self.cursor = offset + data.len() as u64;
    }
    pub async fn clear(&mut self) {
        self.file = None;
        if let Some(path) = self.path.take() {
            let _ = fs::remove_file(path).await;
        }
    }
}

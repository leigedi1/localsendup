//! A single reader and a single writer share the device until both exit.
#[cfg(windows)]
mod platform {
    use std::ffi::c_void;
    use std::sync::atomic::{AtomicI64, Ordering};
    static KEY: AtomicI64 = AtomicI64::new(0);
    pub fn key() -> i64 {
        KEY.load(Ordering::Acquire)
    }
    extern "C" fn id_hash(id: *const u16) -> i64 {
        // CM_Get_Device_IDW supplies a zero-terminated MAX_DEVICE_ID_LEN buffer.
        let words = unsafe { std::slice::from_raw_parts(id, 200) };
        let hash = localsend::crypto::hash::sha256_hex(
            String::from_utf16_lossy(&words[..words.iter().position(|v| *v == 0).unwrap_or(200)])
                .as_bytes(),
        );
        i64::from_str_radix(&hash[..15], 16).unwrap_or_default()
    }
    unsafe extern "C" {
        fn lsu_find_device(
            approved: i64,
            output: *mut *mut c_void,
            id: *mut u16,
            hash: extern "C" fn(*const u16) -> i64,
        ) -> i32;
        fn lsu_read(handle: *mut c_void, data: *mut u8, capacity: u32) -> i32;
        fn lsu_write(handle: *mut c_void, data: *const u8, size: u32) -> i32;
        fn lsu_abort(handle: *mut c_void);
        fn lsu_release(handle: *mut c_void);
    }
    pub struct Port(*mut c_void);
    // SAFETY: WinUSB allows one independent operation per bulk pipe. Only
    // Arc's last owner releases the handle after both workers have exited.
    unsafe impl Send for Port {}
    unsafe impl Sync for Port {}
    impl Drop for Port {
        fn drop(&mut self) {
            unsafe { lsu_release(self.0) }
        }
    }
    pub fn open(_: i32, approved: i64) -> Result<Port, i32> {
        let mut id = [0u16; 200];
        let mut handle = std::ptr::null_mut();
        let status = unsafe { lsu_find_device(approved, &mut handle, id.as_mut_ptr(), id_hash) };
        KEY.store(
            if id[0] == 0 { 0 } else { id_hash(id.as_ptr()) },
            Ordering::Release,
        );
        if status == 1 && !handle.is_null() {
            Ok(Port(handle))
        } else {
            Err(status)
        }
    }
    impl Port {
        pub fn read(&self, b: &mut [u8]) -> i32 {
            unsafe { lsu_read(self.0, b.as_mut_ptr(), b.len() as u32) }
        }
        pub fn write(&self, b: &[u8]) -> bool {
            unsafe { lsu_write(self.0, b.as_ptr(), b.len() as u32) == 1 }
        }
        pub fn abort(&self) {
            unsafe { lsu_abort(self.0) }
        }
    }
}
#[cfg(target_os = "android")]
mod platform {
    use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
    pub fn key() -> i64 {
        0
    }
    pub struct Port(OwnedFd);
    pub fn open(fd: i32, _: i64) -> Result<Port, i32> {
        if fd < 0 {
            return Err(0);
        }
        // SAFETY: ownership passed once by ParcelFileDescriptor.detachFd().
        Ok(Port(unsafe { OwnedFd::from_raw_fd(fd) }))
    }
    impl Port {
        pub fn read(&self, b: &mut [u8]) -> i32 {
            let fd = self.0.as_raw_fd();
            let mut p = libc::pollfd {
                fd,
                events: libc::POLLIN,
                revents: 0,
            };
            // SAFETY: fd stays open for this worker, and the buffer is writable.
            unsafe {
                let ready = libc::poll(&mut p, 1, 1000);
                if ready <= 0 {
                    return ready;
                }
                let n = libc::read(fd, b.as_mut_ptr().cast(), b.len());
                if n == 0 { -1 } else { n as i32 }
            }
        }
        pub fn write(&self, b: &[u8]) -> bool {
            // SAFETY: each frame fits one Android accessory request.
            unsafe {
                libc::write(self.0.as_raw_fd(), b.as_ptr().cast(), b.len()) == b.len() as isize
            }
        }
        pub fn abort(&self) {}
    }
}
pub use platform::*;

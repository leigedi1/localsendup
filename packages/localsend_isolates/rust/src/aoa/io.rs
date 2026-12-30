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
    // SAFETY: One reader owns all the slots. Writes use a separate pipe. Only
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
    use std::sync::{Arc, Mutex, OnceLock};

    // f_accessory is exclusive. A blocked read can keep the driver open even
    // after the USB detach broadcast and a close() on another thread. Wake the
    // two native workers with EINTR, without cancelling the threads themselves.
    extern "C" fn wake(_: libc::c_int) {}

    fn interrupt_signal() -> Option<i32> {
        static SIGNAL: OnceLock<Option<i32>> = OnceLock::new();
        *SIGNAL.get_or_init(|| unsafe {
            // Use an unclaimed application realtime signal. Leave ART, Bionic
            // and any signal already owned by a plugin alone. No SA_RESTART.
            for sig in (libc::SIGRTMIN()..=libc::SIGRTMAX()).rev() {
                let mut old: libc::sigaction = std::mem::zeroed();
                if libc::sigaction(sig, std::ptr::null(), &mut old) != 0
                    || old.sa_sigaction != libc::SIG_DFL
                {
                    continue;
                }
                let mut action: libc::sigaction = std::mem::zeroed();
                action.sa_sigaction = wake as *const () as libc::sighandler_t;
                libc::sigemptyset(&mut action.sa_mask);
                if libc::sigaction(sig, &action, std::ptr::null_mut()) == 0 {
                    return Some(sig);
                }
            }
            None
        })
    }

    struct State {
        fd: Option<Arc<OwnedFd>>,
        active: [Option<libc::pthread_t>; 2],
        unblocked: [bool; 2],
    }
    pub struct Port {
        state: Mutex<State>,
        signal: i32,
    }
    pub fn open(fd: i32, _: i64) -> Result<Port, i32> {
        if fd < 0 {
            return Err(0);
        }
        // SAFETY: ownership passed once by ParcelFileDescriptor.detachFd().
        let fd = unsafe { OwnedFd::from_raw_fd(fd) };
        Ok(Port {
            signal: interrupt_signal().ok_or(-3)?,
            state: Mutex::new(State {
                fd: Some(Arc::new(fd)),
                active: [None; 2],
                unblocked: [false; 2],
            }),
        })
    }
    impl Port {
        fn transfer(&self, lane: usize, operation: impl FnOnce(i32) -> isize) -> isize {
            let fd = {
                let mut state = self.state.lock().unwrap();
                let Some(fd) = state.fd.clone() else {
                    return -1;
                };
                // Each lane has a single dedicated thread for its entire life.
                unsafe {
                    if !state.unblocked[lane] {
                        let mut set: libc::sigset_t = std::mem::zeroed();
                        libc::sigemptyset(&mut set);
                        libc::sigaddset(&mut set, self.signal);
                        if libc::pthread_sigmask(libc::SIG_UNBLOCK, &set, std::ptr::null_mut()) != 0
                        {
                            return -1;
                        }
                        state.unblocked[lane] = true;
                    }
                    state.active[lane] = Some(libc::pthread_self());
                }
                fd
            };
            let result = operation(fd.as_raw_fd());
            drop(fd);
            self.state.lock().unwrap().active[lane] = None;
            result
        }
        pub fn read(&self, b: &mut [u8]) -> i32 {
            // The driver has no poll callback. A successful poll did not
            // guarantee that the subsequent read would return on detach.
            let n = self.transfer(0, |fd| unsafe {
                libc::read(fd, b.as_mut_ptr().cast(), b.len())
            });
            if n <= 0 { -1 } else { n as i32 }
        }
        pub fn write(&self, b: &[u8]) -> bool {
            self.transfer(1, |fd| unsafe {
                libc::write(fd, b.as_ptr().cast(), b.len())
            }) == b.len() as isize
        }
        pub fn abort(&self) {
            // Revoke new operations first. Workers hold their own reference
            // only for the duration of a syscall, never while waiting on queues.
            self.state.lock().unwrap().fd.take();
            // A worker might have registered but not yet entered read/write.
            // Retry off the UI thread to cover that small race.
            for _ in 0..25 {
                {
                    let state = self.state.lock().unwrap();
                    if state.active == [None; 2] {
                        return;
                    }
                    for &id in state.active.iter().flatten() {
                        // SAFETY: the worker clears its entry under this lock
                        // before it can exit, so the pthread ID cannot be stale.
                        unsafe {
                            libc::pthread_kill(id, self.signal);
                        }
                    }
                }
                std::thread::sleep(std::time::Duration::from_millis(10));
            }
        }
    }
}
pub use platform::*;

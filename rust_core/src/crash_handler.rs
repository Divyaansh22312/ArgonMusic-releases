use std::fs::{self, OpenOptions};
use std::io::Write;
use std::panic::{self, AssertUnwindSafe};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};

static CRASH_HANDLER_INSTALLED: AtomicBool = AtomicBool::new(false);

pub fn crash_log_path() -> PathBuf {
    let candidates = [
        PathBuf::from("logs/crash.log"),
        PathBuf::from("../logs/crash.log"),
        PathBuf::from("../../logs/crash.log"),
    ];

    for c in &candidates {
        if let Some(parent) = c.parent() {
            if parent.exists() {
                return c.clone();
            }
        }
    }

    let _ = fs::create_dir_all("logs");
    PathBuf::from("logs/crash.log")
}

fn iso_timestamp() -> String {
    use std::time::SystemTime;
    let now = SystemTime::now()
        .duration_since(SystemTime::UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let sec = now % 60;
    let min = (now / 60) % 60;
    let hour = (now / 3600) % 24;
    format!("{:02}:{:02}:{:02} UTC", hour, min, sec)
}

pub fn append_crash_log(tag: &str, details: &str) {
    let path = crash_log_path();
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let timestamp = iso_timestamp();
    let entry = format!("[{}] [{}] {}\n------------------------------------------------------------\n", timestamp, tag, details);
    if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(&path) {
        let _ = file.write_all(entry.as_bytes());
        let _ = file.flush();
    }
    eprintln!("[CrashLog] [{}] {}", tag, details);
}

pub fn init_crash_handler() {
    if CRASH_HANDLER_INSTALLED.swap(true, Ordering::SeqCst) {
        return;
    }

    // Install Rust panic hook
    panic::set_hook(Box::new(|info| {
        let thread = std::thread::current();
        let thread_name = thread.name().unwrap_or("unnamed-thread");
        let payload = if let Some(s) = info.payload().downcast_ref::<&str>() {
            (*s).to_string()
        } else if let Some(s) = info.payload().downcast_ref::<String>() {
            s.clone()
        } else {
            "Non-string panic payload".to_string()
        };

        let location = if let Some(loc) = info.location() {
            format!("{}:{}:{}", loc.file(), loc.line(), loc.column())
        } else {
            "unknown location".to_string()
        };

        let bt = std::backtrace::Backtrace::force_capture();
        let report = format!(
            "Thread: {}\nLocation: {}\nMessage: {}\nBacktrace:\n{:?}",
            thread_name, location, payload, bt
        );

        append_crash_log("RUST_PANIC", &report);
    }));

    #[cfg(windows)]
    install_windows_crash_dump_handler();
}

#[cfg(windows)]
fn install_windows_crash_dump_handler() {
    use windows::Win32::System::Diagnostics::Debug::SetUnhandledExceptionFilter;

    unsafe {
        SetUnhandledExceptionFilter(Some(unhandled_exception_callback));
    }
}

#[cfg(windows)]
unsafe extern "system" fn unhandled_exception_callback(
    ex_pointers: *const windows::Win32::System::Diagnostics::Debug::EXCEPTION_POINTERS,
) -> i32 {
    let mut details =
        "Unhandled Windows exception encountered. Writing crash minidump to logs/crash.dmp...".to_string();

    if !ex_pointers.is_null() {
        let record_ptr = (*ex_pointers).ExceptionRecord;
        if !record_ptr.is_null() {
            let code = (*record_ptr).ExceptionCode.0 as u32;
            let addr = (*record_ptr).ExceptionAddress as usize;
            let (mod_name, offset) = resolve_module_and_offset(addr);
            details = format!(
                "Unhandled Windows exception: code=0x{:08X}, addr=0x{:X}, module={}, offset=0x{:X}. Writing minidump to logs/crash.dmp...",
                code, addr, mod_name, offset
            );
        }
    }
    append_crash_log("WINDOWS_CRASH_EXCEPTION", &details);

    write_windows_minidump(ex_pointers);

    // Continue to default exception handler
    0 // EXCEPTION_CONTINUE_SEARCH
}

#[cfg(windows)]
unsafe fn resolve_module_and_offset(addr: usize) -> (String, usize) {
    use windows::core::PCWSTR;
    use windows::Win32::Foundation::HMODULE;
    use windows::Win32::System::LibraryLoader::{
        GetModuleFileNameW, GetModuleHandleExW, GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS,
        GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
    };

    let mut hmod = HMODULE::default();
    let ok = GetModuleHandleExW(
        GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        PCWSTR(addr as *const u16),
        &mut hmod,
    );
    if ok.is_ok() && !hmod.is_invalid() {
        let mut buf = [0u16; 260];
        let len = GetModuleFileNameW(hmod, &mut buf) as usize;
        if len > 0 && len <= buf.len() {
            let full = String::from_utf16_lossy(&buf[..len]);
            let name = full.rsplit('\\').next().unwrap_or(&full).to_string();
            let base = hmod.0 as usize;
            return (name, addr.saturating_sub(base));
        }
    }
    ("unknown".to_string(), 0)
}

#[cfg(windows)]
unsafe fn write_windows_minidump(
    ex_pointers: *const windows::Win32::System::Diagnostics::Debug::EXCEPTION_POINTERS,
) {
    use std::ffi::c_void;
    use windows::core::PCWSTR;
    use windows::Win32::Foundation::{CloseHandle, HANDLE};
    use windows::Win32::Storage::FileSystem::{
        CreateFileW, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, FILE_GENERIC_WRITE, FILE_SHARE_READ,
    };
    use windows::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryW};

    let logs_dir = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.join("logs")))
        .unwrap_or_else(|| std::path::PathBuf::from("logs"));
    let _ = fs::create_dir_all(&logs_dir);
    let dump_path = logs_dir.join("crash.dmp");
    let mut dump_path_wide: Vec<u16> = dump_path.to_string_lossy().encode_utf16().collect();
    dump_path_wide.push(0);
    let h_file = CreateFileW(
        PCWSTR(dump_path_wide.as_ptr()),
        FILE_GENERIC_WRITE.0,
        FILE_SHARE_READ,
        None,
        CREATE_ALWAYS,
        FILE_ATTRIBUTE_NORMAL,
        HANDLE::default(),
    );

    if let Ok(file_handle) = h_file {
        if !file_handle.is_invalid() {
            let dbghelp_name: Vec<u16> = "dbghelp.dll\0".encode_utf16().collect();
            if let Ok(h_dbghelp) = LoadLibraryW(PCWSTR(dbghelp_name.as_ptr())) {
                type MiniDumpWriteDumpFn = unsafe extern "system" fn(
                    h_process: HANDLE,
                    process_id: u32,
                    h_file: HANDLE,
                    dump_type: u32,
                    exception_param: *const c_void,
                    user_stream_param: *const c_void,
                    callback_param: *const c_void,
                ) -> i32;

                if let Some(proc) = GetProcAddress(h_dbghelp, windows::core::s!("MiniDumpWriteDump")) {
                    let dump_func: MiniDumpWriteDumpFn = std::mem::transmute(proc);

                    #[repr(C)]
                    struct MiniDumpExceptionInformation {
                        thread_id: u32,
                        exception_pointers: *const windows::Win32::System::Diagnostics::Debug::EXCEPTION_POINTERS,
                        client_pointers: i32,
                    }

                    let ex_info = MiniDumpExceptionInformation {
                        thread_id: windows::Win32::System::Threading::GetCurrentThreadId(),
                        exception_pointers: ex_pointers,
                        client_pointers: 0,
                    };

                    let current_process = windows::Win32::System::Threading::GetCurrentProcess();
                    let current_pid = windows::Win32::System::Threading::GetCurrentProcessId();

                    // MiniDumpNormal = 0x00000000, MiniDumpWithDataSegs = 0x00000001
                    let _ = dump_func(
                        current_process,
                        current_pid,
                        file_handle,
                        0x00000000, // MiniDumpNormal
                        &ex_info as *const _ as *const c_void,
                        std::ptr::null(),
                        std::ptr::null(),
                    );
                }
            }
            let _ = CloseHandle(file_handle);
        }
    }
}

/// Helper to safely execute any FFI operation returning `Result<T, String>`
pub fn catch_ffi<T, F: FnOnce() -> Result<T, String>>(op_name: &'static str, f: F) -> Result<T, String> {
    match panic::catch_unwind(AssertUnwindSafe(f)) {
        Ok(res) => res,
        Err(err) => {
            let msg = if let Some(s) = err.downcast_ref::<&str>() {
                (*s).to_string()
            } else if let Some(s) = err.downcast_ref::<String>() {
                s.clone()
            } else {
                "Unknown Rust panic payload".to_string()
            };
            let bt = std::backtrace::Backtrace::force_capture();
            let report = format!("FFI Panic caught in {}:\nMessage: {}\n{:?}", op_name, msg, bt);
            append_crash_log("FFI_CATCH_UNWIND", &report);
            Err(format!("Rust engine error in {}: {}", op_name, msg))
        }
    }
}

/// Helper to safely execute any FFI operation returning a raw value `T` with a safe default
pub fn catch_ffi_val<T, F: FnOnce() -> T>(op_name: &'static str, default: T, f: F) -> T {
    match panic::catch_unwind(AssertUnwindSafe(f)) {
        Ok(res) => res,
        Err(err) => {
            let msg = if let Some(s) = err.downcast_ref::<&str>() {
                (*s).to_string()
            } else if let Some(s) = err.downcast_ref::<String>() {
                s.clone()
            } else {
                "Unknown Rust panic payload".to_string()
            };
            let bt = std::backtrace::Backtrace::force_capture();
            let report = format!("FFI Panic caught in {}:\nMessage: {}\n{:?}", op_name, msg, bt);
            append_crash_log("FFI_CATCH_UNWIND", &report);
            default
        }
    }
}

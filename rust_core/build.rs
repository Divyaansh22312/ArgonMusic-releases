fn main() {
    let target_os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    if target_os == "android" {
        // Explicitly link the Android NDK C++ shared runtime (libc++_shared.so).
        // This provides __cxa_pure_virtual, C++ ABI runtime, and standard C++ symbols
        // required by oboe-sys / cpal when targeting Android.
        println!("cargo:rustc-link-lib=dylib=c++_shared");
    }
}

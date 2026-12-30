fn main() {
    #[cfg(windows)]
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        println!("cargo:rerun-if-changed=src/aoa/winusb.cpp");
        cc::Build::new()
            .cpp(true)
            .file("src/aoa/winusb.cpp")
            .flag_if_supported("/std:c++17")
            .flag_if_supported("/EHsc")
            .compile("lsu_winusb");
        for lib in ["winusb", "setupapi", "cfgmgr32", "ole32", "advapi32"] {
            println!("cargo:rustc-link-lib={lib}");
        }
    }
}

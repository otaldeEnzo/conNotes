use std::env;
use std::path::Path;

fn main() {
    println!("cargo::rustc-check-cfg=cfg(has_zinnia_c_src)");

    let zinnia_dir = Path::new("third_party/zinnia");
    let entry_cpp = zinnia_dir.join("libzinnia.cpp");
    println!("cargo:rerun-if-changed=third_party/zinnia/libzinnia.cpp");

    let zinnia_enabled = env::var_os("CARGO_FEATURE_HWR_ZINNIA").is_some();
    if zinnia_enabled && entry_cpp.exists() {
        let mut build = cc::Build::new();
        build
            .cpp(true)
            .std("c++14")
            .include(zinnia_dir)
            // Compila estritamente os arquivos de inferencia (exclui trainer.cpp e svm.cpp)
            .file(zinnia_dir.join("recognizer.cpp"))
            .file(zinnia_dir.join("character.cpp"))
            .file(zinnia_dir.join("sexp.cpp"))
            .file(zinnia_dir.join("feature.cpp"))
            .file(&entry_cpp)
            .warnings(false);

        if env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("msvc") {
            build.define("_HAS_AUTO_PTR_ETC", "1");
        }

        build.compile("zinnia_inference");
        println!("cargo:rustc-cfg=has_zinnia_c_src");
    }
}

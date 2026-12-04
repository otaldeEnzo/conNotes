use std::env;
use std::path::Path;

fn main() {
    println!("cargo::rustc-check-cfg=cfg(has_zinnia_c_src)");

    let nested_dir = Path::new("third_party/zinnia/zinnia");
    let flat_dir = Path::new("third_party/zinnia");
    let zinnia_dir = if nested_dir.join("recognizer.cpp").exists() {
        nested_dir
    } else {
        flat_dir
    };

    let recognizer_cpp = zinnia_dir.join("recognizer.cpp");
    println!("cargo:rerun-if-changed=third_party/zinnia/zinnia/recognizer.cpp");
    println!("cargo:rerun-if-changed=third_party/zinnia/recognizer.cpp");
    println!("cargo:rerun-if-changed=src/hwr/zinnia_c_wrapper.cpp");

    let zinnia_enabled = env::var_os("CARGO_FEATURE_HWR_ZINNIA").is_some();
    if zinnia_enabled && recognizer_cpp.exists() {
        let mut build = cc::Build::new();
        build
            .cpp(true)
            .std("c++14")
            .include(zinnia_dir)
            // Compila estritamente os arquivos de inferencia + wrapper C fino (exclui trainer/svm/param)
            .file(&recognizer_cpp)
            .file(zinnia_dir.join("character.cpp"))
            .file(zinnia_dir.join("sexp.cpp"))
            .file(zinnia_dir.join("feature.cpp"))
            .file("src/hwr/zinnia_c_wrapper.cpp")
            .warnings(false);

        if env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("msvc") {
            build
                .define("_HAS_AUTO_PTR_ETC", "1")
                .define("DLL_EXPORT", "")
                .define("NOMINMAX", None)
                .flag("/EHsc")
                .flag("/FIwindows.h");
        }

        build.compile("zinnia_inference");
        println!("cargo:rustc-cfg=has_zinnia_c_src");
    }
}

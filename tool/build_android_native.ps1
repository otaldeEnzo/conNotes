# Script para compilar connotes_core para Android (arm64-v8a) e copiar para jniLibs
$ErrorActionPreference = "Stop"

$ndkPath = "C:\Users\Enzo\AppData\Local\Android\Sdk\ndk\28.2.13676358"
if (Test-Path $ndkPath) {
    $env:ANDROID_NDK_HOME = $ndkPath
}

Write-Host "Compilando connotes_core para arm64-v8a..." -ForegroundColor Cyan
Push-Location "connotes_core"
try {
    cargo ndk -t arm64-v8a build --release
} finally {
    Pop-Location
}

$soSource = "connotes_core/target/aarch64-linux-android/release/libconnotes_core.so"
$destDir = "app/android/app/src/main/jniLibs/arm64-v8a"

if (Test-Path $soSource) {
    New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    Copy-Item $soSource "$destDir/libconnotes_core.so" -Force
    Write-Host "libconnotes_core.so copiado com sucesso para $destDir" -ForegroundColor Green
} else {
    Write-Error "Arquivo $soSource não encontrado após compilação."
}

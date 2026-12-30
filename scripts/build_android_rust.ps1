# Builds connotes_core for Android (arm64-v8a) and copies libconnotes_core.so into Flutter jniLibs.
param(
  [string]$Abi = "arm64-v8a",
  [string]$NdkVersion = ""
)

$ErrorActionPreference = "Stop"

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$sdkNdkRoot = Join-Path $env:LOCALAPPDATA "Android\Sdk\ndk"

if (-not $env:ANDROID_NDK_HOME) {
  if ($NdkVersion -and (Test-Path (Join-Path $sdkNdkRoot $NdkVersion))) {
    $env:ANDROID_NDK_HOME = Join-Path $sdkNdkRoot $NdkVersion
  } elseif (Test-Path $sdkNdkRoot) {
    $latest = Get-ChildItem $sdkNdkRoot -Directory | Sort-Object Name -Descending | Select-Object -First 1
    if ($latest) {
      $env:ANDROID_NDK_HOME = $latest.FullName
    }
  }
}

if (-not $env:ANDROID_NDK_HOME -or -not (Test-Path $env:ANDROID_NDK_HOME)) {
  throw "ANDROID_NDK_HOME nao encontrado. Instale o Android NDK ou defina ANDROID_NDK_HOME."
}

$jniLibsDir = Join-Path $repoRoot "app\android\app\src\main\jniLibs"
New-Item -ItemType Directory -Force -Path $jniLibsDir | Out-Null

Write-Host "Compilando connotes_core para Android ($Abi) usando NDK: $env:ANDROID_NDK_HOME"
Push-Location (Join-Path $repoRoot "connotes_core")
try {
  cargo ndk -t $Abi -o $jniLibsDir build --release
  if ($LASTEXITCODE -ne 0) {
    throw "cargo ndk falhou com codigo $LASTEXITCODE"
  }
} finally {
  Pop-Location
}

$soPath = Join-Path $jniLibsDir "$Abi\libconnotes_core.so"
if (Test-Path $soPath) {
  $sizeMb = [Math]::Round((Get-Item $soPath).Length / 1MB, 2)
  Write-Host "OK: $soPath ($sizeMb MB)"
} else {
  throw "Artefato esperado nao encontrado: $soPath"
}

# Copia libc++_shared.so exigido por libconnotes_core.so (devido ao Zinnia C++)
$targetTriple = switch ($Abi) {
  "arm64-v8a" { "aarch64-linux-android" }
  "armeabi-v7a" { "arm-linux-androideabi" }
  "x86_64" { "x86_64-linux-android" }
  default { "" }
}
if ($targetTriple) {
  $libCppSrc = Join-Path $env:ANDROID_NDK_HOME "toolchains\llvm\prebuilt\windows-x86_64\sysroot\usr\lib\$targetTriple\libc++_shared.so"
  if (Test-Path $libCppSrc) {
    $libCppDst = Join-Path $jniLibsDir "$Abi\libc++_shared.so"
    Copy-Item $libCppSrc $libCppDst -Force
    $cppMb = [Math]::Round((Get-Item $libCppDst).Length / 1MB, 2)
    Write-Host "OK: $libCppDst ($cppMb MB)"
  }
}

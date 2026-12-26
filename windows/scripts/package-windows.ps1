# ScreenMind Windows build, test, portable ZIP & NSIS setup.exe packaging script
param(
    [switch]$SkipTests,
    [switch]$BuildRelease
)
$ErrorActionPreference = "Stop"

$env:HTTP_PROXY = ""
$env:HTTPS_PROXY = ""
$env:CARGO_HTTP_PROXY = ""
$env:GIT_CONFIG_COUNT = "2"
$env:GIT_CONFIG_KEY_0 = "http.proxy"
$env:GIT_CONFIG_VALUE_0 = ""
$env:GIT_CONFIG_KEY_1 = "https.proxy"
$env:GIT_CONFIG_VALUE_1 = ""

$Root = Split-Path -Parent $PSScriptRoot
$Cargo = Join-Path $env:USERPROFILE ".cargo\bin\cargo.exe"
if (-not (Test-Path $Cargo)) { $Cargo = "cargo" }

function Find-MakeNsis {
    $cmd = Get-Command makensis -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $prog = "C:\Program Files (x86)\NSIS\makensis.exe"
    if (Test-Path $prog) { return $prog }
    $localRoot = Join-Path $env:LOCALAPPDATA "ScreenMindTools\nsis"
    if (Test-Path $localRoot) {
        $found = Get-ChildItem -Path $localRoot -Recurse -Filter "makensis.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { return $found.FullName }
    }
    return $null
}

Write-Output "==> [1/4] Building and testing UI..."
npm --prefix "$Root\ui" run build
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
if (-not $SkipTests) {
    npm --prefix "$Root\ui" test
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

Write-Output "==> [2/4] Checking Rust workspace..."
& $Cargo --config "http.proxy=''" check --manifest-path "$Root\Cargo.toml" --workspace
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

if (-not $SkipTests) {
    Write-Output "==> [3/4] Running Rust workspace tests..."
    & $Cargo --config "http.proxy=''" test --manifest-path "$Root\Cargo.toml" --workspace
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

if ($BuildRelease) {
    Write-Output "==> [4/4] Building Release executable, portable ZIP & NSIS installer..."
    & $Cargo --config "http.proxy=''" build --manifest-path "$Root\Cargo.toml" --release -p screenmind-windows
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $DistDir = Join-Path $Root "dist"
    New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
    $Exe = Join-Path $Root "target\release\screenmind-windows.exe"
    $PortableStage = Join-Path $DistDir "ScreenMind-0.1.0-x64-portable"
    if (Test-Path $PortableStage) { Remove-Item -Recurse -Force $PortableStage }
    New-Item -ItemType Directory -Force -Path $PortableStage | Out-Null
    Copy-Item $Exe (Join-Path $PortableStage "ScreenMind.exe") -Force

    $ZipPath = Join-Path $DistDir "ScreenMind-0.1.0-x64-portable.zip"
    if (Test-Path $ZipPath) { Remove-Item -Force $ZipPath }
    Compress-Archive -Path "$PortableStage\*" -DestinationPath $ZipPath -Force
    Remove-Item -Recurse -Force $PortableStage

    $ZipHash = (Get-FileHash -Path $ZipPath -Algorithm SHA256).Hash.ToLower()
    "$ZipHash  ScreenMind-0.1.0-x64-portable.zip" | Set-Content -Path "$ZipPath.sha256" -Encoding ASCII
    Write-Output "PORTABLE: $ZipPath"
    Write-Output "PORTABLE_SHA256: $ZipHash"

    $MakeNsis = Find-MakeNsis
    if ($MakeNsis) {
        Write-Output "==> Building NSIS setup installer with: $MakeNsis"
        $NsiScript = Join-Path $PSScriptRoot "installer.nsi"
        & $MakeNsis $NsiScript
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $SetupPath = Join-Path $DistDir "ScreenMind-0.1.0-x64-setup.exe"
        $SetupHash = (Get-FileHash -Path $SetupPath -Algorithm SHA256).Hash.ToLower()
        "$SetupHash  ScreenMind-0.1.0-x64-setup.exe" | Set-Content -Path "$SetupPath.sha256" -Encoding ASCII
        Write-Output "INSTALLER: $SetupPath"
        Write-Output "INSTALLER_SHA256: $SetupHash"
    } else {
        Write-Output "WARN: makensis.exe not found; skipped NSIS setup.exe build."
    }
}

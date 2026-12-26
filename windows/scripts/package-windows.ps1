# ScreenMind Windows build, test, portable ZIP & NSIS packaging script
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
    Write-Output "==> [4/4] Building Release executable & portable ZIP..."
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

    $Hash = (Get-FileHash -Path $ZipPath -Algorithm SHA256).Hash.ToLower()
    "$Hash  ScreenMind-0.1.0-x64-portable.zip" | Set-Content -Path "$ZipPath.sha256" -Encoding ASCII
    Write-Output "DONE: $ZipPath"
    Write-Output "SHA256: $Hash"
}

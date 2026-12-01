param(
    [string]$PayloadDirectory,
    [string]$InstallerPath
)

$ErrorActionPreference = "Stop"
$repository = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).Path
$versionHeader = Get-Content -LiteralPath (Join-Path $repository "src/version.h") -Raw
$versionMatch = [regex]::Match($versionHeader, '(?m)^#define\s+OPENXCOM_VERSION_SHORT\s+"([^"]+)"')
$numericMatch = [regex]::Match($versionHeader, '(?m)^#define\s+OPENXCOM_VERSION_NUMBER\s+([0-9]+\s*,\s*[0-9]+\s*,\s*[0-9]+\s*,\s*[0-9]+)')
if (-not $versionMatch.Success -or -not $numericMatch.Success) {
    throw "Could not read the release version from src/version.h."
}
$version = $versionMatch.Groups[1].Value
$numericVersion = $numericMatch.Groups[1].Value -replace '\s*,\s*', '.'

if (-not $PayloadDirectory) {
    $PayloadDirectory = Join-Path $repository "obj/BlindXCom-v$version-win32"
}
elseif (-not [IO.Path]::IsPathRooted($PayloadDirectory)) {
    $PayloadDirectory = Join-Path $repository $PayloadDirectory
}
$payload = (Resolve-Path -LiteralPath $PayloadDirectory).Path

if (-not $InstallerPath) {
    $InstallerPath = Join-Path $payload "BlindXCom-v$version-setup.exe"
}
elseif (-not [IO.Path]::IsPathRooted($InstallerPath)) {
    $InstallerPath = Join-Path $repository $InstallerPath
}
$installerDirectory = Split-Path -Parent $InstallerPath
if (-not (Test-Path -LiteralPath $installerDirectory -PathType Container)) {
    throw "Installer output directory does not exist: $installerDirectory"
}

function Get-PeMachine([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -lt 64 -or [BitConverter]::ToUInt16($bytes, 0) -ne 0x5a4d) {
        throw "Not a PE file: $Path"
    }
    $header = [BitConverter]::ToInt32($bytes, 0x3c)
    if ($header -lt 0 -or $header + 6 -gt $bytes.Length -or [BitConverter]::ToUInt32($bytes, $header) -ne 0x4550) {
        throw "Invalid PE header: $Path"
    }
    return [BitConverter]::ToUInt16($bytes, $header + 4)
}

$executable = Join-Path $payload "openxcom.exe"
$readme = Join-Path $payload "readme.md"
foreach ($required in @($executable, $readme, (Join-Path $payload "common"), (Join-Path $payload "standard"))) {
    if (-not (Test-Path -LiteralPath $required)) { throw "Missing release payload: $required" }
}
if ((Get-PeMachine $executable) -ne 0x14c) { throw "The installer requires a 32-bit openxcom.exe." }
if (Test-Path -LiteralPath (Join-Path $payload "yaml-cppd.dll")) {
    throw "Debug runtime yaml-cppd.dll must not be included in the release payload."
}

$runtimeDirectory = Join-Path $repository "deps/lib/Win32"
foreach ($dependency in Get-ChildItem -LiteralPath $runtimeDirectory -Filter "*.dll" -File) {
    if ($dependency.Name -eq "yaml-cppd.dll") { continue }
    $staged = Join-Path $payload $dependency.Name
    if (-not (Test-Path -LiteralPath $staged -PathType Leaf)) { throw "Missing Win32 runtime: $staged" }
    if ((Get-PeMachine $staged) -ne 0x14c) { throw "Runtime is not Win32: $staged" }
    if ((Get-FileHash -LiteralPath $staged -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $dependency.FullName -Algorithm SHA256).Hash) {
        throw "Staged runtime differs from deps/lib/Win32: $staged"
    }
}
foreach ($name in @("Tolk.dll", "nvdaControllerClient32.dll", "SAAPI32.dll")) {
    if (-not (Test-Path -LiteralPath (Join-Path $payload $name))) { throw "Missing accessibility runtime: $name" }
}
foreach ($language in @("en-US", "en-GB", "ru")) {
    $relative = "common/Language/$language.yml"
    $source = Join-Path $repository "bin/$relative"
    $staged = Join-Path $payload $relative
    if (-not (Test-Path -LiteralPath $staged)) { throw "Missing language: $staged" }
    if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $staged -Algorithm SHA256).Hash) {
        throw "Staged language differs from source: $staged"
    }
}
if ((Get-FileHash -LiteralPath $readme -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath (Join-Path $repository "docs/gameplay_guide_ru.md") -Algorithm SHA256).Hash) {
    throw "The release readme.md differs from the player guide."
}

$executableTime = (Get-Item -LiteralPath $executable).LastWriteTimeUtc
$newerSource = Get-ChildItem -LiteralPath (Join-Path $repository "src") -Recurse -File -Include "*.cpp", "*.h" |
    Where-Object { $_.LastWriteTimeUtc -gt $executableTime } |
    Select-Object -First 1
if ($newerSource) { throw "Source is newer than the Win32 executable: $($newerSource.FullName). Rebuild the release first." }

$makensis = Get-Command "makensis.exe" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -First 1
if (-not $makensis) {
    foreach ($candidate in @("C:\Program Files (x86)\NSIS\Bin\makensis.exe", "C:\Program Files (x86)\NSIS\makensis.exe", "C:\Program Files\NSIS\Bin\makensis.exe", "C:\Program Files\NSIS\makensis.exe")) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { $makensis = $candidate; break }
    }
}
if (-not $makensis) { throw "NSIS makensis.exe was not found." }

$log = Join-Path $repository "obj/BlindXCom-v$version-installer-build.log"
$arguments = @(
    "/INPUTCHARSET", "UTF8",
    "/V4",
    "/DBLINDXCOM_BUILD",
    "/DBLINDXCOM_PAYLOAD=$payload",
    "/DBLINDXCOM_VERSION=$version",
    "/DBLINDXCOM_VERSION_NUMBER=$numericVersion",
    "/DBLINDXCOM_OUTPUT=$InstallerPath",
    "installer.nsi"
)
Push-Location (Join-Path $repository "install/win")
try {
    & $makensis @arguments *> $log
    if ($LASTEXITCODE -ne 0) {
        Get-Content -LiteralPath $log -Tail 60 | Write-Output
        throw "NSIS failed with exit code $LASTEXITCODE."
    }
}
finally {
    Pop-Location
}
if (-not (Test-Path -LiteralPath $InstallerPath -PathType Leaf)) {
    throw "NSIS reported success, but the installer was not created: $InstallerPath"
}
$result = Get-Item -LiteralPath $InstallerPath
Write-Output "Installer: $($result.FullName)"
Write-Output "Size: $($result.Length) bytes"
Write-Output "Build log: $log"

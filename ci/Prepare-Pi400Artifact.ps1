# Pi 400-specific artifact staging. This script never installs drivers.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$BuildOutput,
    [Parameter(Mandatory = $true)][string]$UpstreamRoot,
    [Parameter(Mandatory = $true)][string]$Destination,
    [Parameter(Mandatory = $true)][ValidatePattern('^[0-9a-f]{40}$')][string]$UpstreamCommit
)
$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$BuildOutput = (Resolve-Path -LiteralPath $BuildOutput).Path
$UpstreamRoot = (Resolve-Path -LiteralPath $UpstreamRoot).Path
# Canonicalize Destination before using it for both filesystem operations and
# the relative-path calculation in SHA256SUMS.txt. The workflow passes a
# relative path (./artifact/...), so substring against it would corrupt hashes.
$Destination = [IO.Path]::GetFullPath($Destination)
$sourcePackage = Join-Path $BuildOutput "cyw43455"
$infPath = Join-Path $sourcePackage "cyw43455.inf"
$sysPath = Join-Path $sourcePackage "cyw43455.sys"
$catPath = Join-Path $sourcePackage "cyw43455.cat"

foreach ($path in @($infPath, $sysPath, $catPath)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required FN1 build output missing: $path"
    }
}

# Ensure the produced kernel image is PE/COFF ARM64 (IMAGE_FILE_MACHINE_ARM64).
$bytes = [IO.File]::ReadAllBytes($sysPath)
if ($bytes.Length -lt 256 -or [BitConverter]::ToUInt16($bytes, 0) -ne 0x5A4D) {
    throw "cyw43455.sys does not have a valid DOS/PE header."
}
$peOffset = [BitConverter]::ToInt32($bytes, 0x3C)
if ($peOffset -lt 0 -or ($peOffset + 6) -gt $bytes.Length -or [BitConverter]::ToUInt32($bytes, $peOffset) -ne 0x00004550) {
    throw "cyw43455.sys PE signature is invalid."
}
$machine = [BitConverter]::ToUInt16($bytes, $peOffset + 4)
if ($machine -ne 0xAA64) {
    throw ("Expected ARM64 PE machine 0xAA64, got 0x{0:X4}." -f $machine)
}

# This hardware uses PID_A9A6. The miniport must bind only FN1.
$inf = Get-Content -LiteralPath $infPath -Raw
if ($inf -notmatch '(?im)^\s*.*SD\\VID_02D0&PID_A9A6&FN_1\s*$') {
    throw "INF does not contain the target hardware ID PID_A9A6&FN_1."
}
if ($inf -match '(?i)SD\\VID_02D0&PID_A9A6&FN_[23]') {
    throw "Refusing to package an INF that binds the A9A6 FN2/FN3 functions."
}

$firmware = @(
    "brcmfmac43455-sdio.bin",
    "brcmfmac43455-sdio.txt",
    "brcmfmac43455-sdio.clm_blob"
)
foreach ($name in $firmware) {
    if (-not (Test-Path -LiteralPath (Join-Path $sourcePackage "fw/$name") -PathType Leaf)) {
        throw "Required CYW43455 firmware file missing: $name"
    }
}

if (Test-Path -LiteralPath $Destination) {
    Remove-Item -LiteralPath $Destination -Recurse -Force
}
New-Item -ItemType Directory -Path $Destination -Force | Out-Null

# Only the miniport for FN1 is staged. The upstream FN3 null INF does not
# match this target's A9A6 FN3 ID; FN2 must remain completely unbound.
Copy-Item -Path (Join-Path $sourcePackage "*") -Destination $Destination -Recurse -Force
Remove-Item -LiteralPath (Join-Path $Destination "cyw43455null") -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path -LiteralPath (Join-Path $Destination "cyw43455null.inf")) {
    throw "Unexpected FN3 package found in FN1-only artifact."
}

$licenseDir = Join-Path $Destination "licenses"
New-Item -ItemType Directory -Path $licenseDir -Force | Out-Null
$driverRoot = Join-Path $UpstreamRoot "drivers/wifi-cyw43455"
foreach ($name in @("COPYING", "LICENSE.brcmfmac-ISC", "NOTICE.md")) {
    $path = Join-Path $driverRoot $name
    if (Test-Path -LiteralPath $path) { Copy-Item -LiteralPath $path -Destination $licenseDir }
}
foreach ($name in @("LICENCE.broadcom_bcm43xx", "LICENCE.cypress", "WHENCE")) {
    $path = Join-Path $driverRoot "fw/$name"
    if (Test-Path -LiteralPath $path) { Copy-Item -LiteralPath $path -Destination $licenseDir }
}
$diag = Join-Path $driverRoot "tools/read_diag.ps1"
if (Test-Path -LiteralPath $diag) {
    New-Item -ItemType Directory -Path (Join-Path $Destination "tools") -Force | Out-Null
    Copy-Item -LiteralPath $diag -Destination (Join-Path $Destination "tools/read_diag.ps1")
}

@"
Pi 400 / Raspberry Pi 400 - CYW43455 Wi-Fi test package
=======================================================

Source: https://github.com/TypixNode/rpi-windows-arm64-drivers
Pinned source commit: $UpstreamCommit
Driver directory: drivers/wifi-cyw43455
Package: FN1 NDIS miniport only; unsigned test build.

HARDWARE BINDING
- Target hardware ID: SD\VID_02D0&PID_A9A6&FN_1
- This artifact intentionally includes only cyw43455.inf + cyw43455.sys + firmware.
- Do not install any driver on FN2.
- Do not install the upstream FN3 null package on this Pi 400: its INF does not
  list PID_A9A6&FN_3.
- Do not use the upstream tools/install.ps1 here; it also attempts FN3.

SIGNING / INSTALL
- The package is unsigned. With Secure Boot disabled and Windows test-signing
  enabled, sign cyw43455.sys with a trusted test certificate and regenerate
  cyw43455.cat before pnputil installation.
- Stage and inspect first. Do not uninstall the existing Rust SDIO dummy
  package until the new driver is staged and the current driver state is
  recorded. Preserve the existing dummy-driver backup.

TEST STATUS
- Upstream reports validation on CM5, not Pi 400. Pi 4/400 is untested.
- A successful CI build confirms compilation/package layout, not hardware
  compatibility. Hardware bring-up must record DiagSvcStage and NDIS/WLAN
  behavior.

See licenses/ for source and firmware license notices.
"@ | Set-Content -LiteralPath (Join-Path $Destination "PI400-READ-ME.txt") -Encoding UTF8

$manifest = @"
UpstreamRepository=https://github.com/TypixNode/rpi-windows-arm64-drivers
UpstreamCommit=$UpstreamCommit
TargetHardwareId=SD\VID_02D0&PID_A9A6&FN_1
TargetArchitecture=ARM64
BuildConfiguration=Release
PackageScope=FN1-only
Signing=unsigned
"@
$manifest | Set-Content -LiteralPath (Join-Path $Destination "BUILD-PROVENANCE.txt") -Encoding UTF8

$hashLines = Get-ChildItem -LiteralPath $Destination -File -Recurse |
    Where-Object { $_.Name -ne "SHA256SUMS.txt" } |
    Sort-Object FullName |
    ForEach-Object {
        $relative = $_.FullName.Substring($Destination.Length).TrimStart('\','/')
        "{0}  {1}" -f (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash, $relative
    }
$hashLines | Set-Content -LiteralPath (Join-Path $Destination "SHA256SUMS.txt") -Encoding ASCII

Write-Host "Prepared FN1-only Pi 400 artifact at $Destination"
Write-Host ("PE machine: 0x{0:X4} (ARM64)" -f $machine)
Write-Host "FN2 and FN3 are not part of this artifact; no device was modified."

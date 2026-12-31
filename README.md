# Raspberry Pi 400 CYW43455 Wi-Fi driver build

This sandbox builds the Windows ARM64 CYW43455 SDIO miniport from
[TypixNode/rpi-windows-arm64-drivers](https://github.com/TypixNode/rpi-windows-arm64-drivers)
at the pinned commit:

`d1d36f460ab96f37d6b28ba1f6a634cbc708b372`

## Target-specific guardrails

The Pi 400 currently enumerates the Wi-Fi function as
`SD\VID_02D0&PID_A9A6&FN_1`. The upstream `cyw43455.inf` contains that
FN1 hardware ID. The workflow validates the resulting `.sys` as PE/COFF
ARM64 and publishes an FN1-only package.

- **FN1 only:** the published artifact contains `cyw43455.inf`, the ARM64
  miniport binary and firmware.
- **FN2 stays unbound:** never install any driver on FN2.
- **FN3 stays untouched:** upstream `cyw43455null.inf` does not list this
  target's `PID_A9A6&FN_3`, so it is deliberately excluded.
- Do not run the upstream `tools/install.ps1` on this target because it also
  attempts to install the FN3 null package.
- The existing Rust SDIO dummy driver is backed up separately; preserve that
  backup and do not uninstall it before the new package is safely staged.

## Build

GitHub Actions workflow:
`.github/workflows/pi400-cyw43455.yml`

It checks out the exact upstream commit, restores Microsoft WDK/SDK NuGet
packages (10.0.26100.1), builds on a Windows 2022 x64 host with the ARM64 MSVC
cross compiler, validates the PE machine type and hardware ID, and uploads a
30-day artifact.

The artifact is intentionally **unsigned**. It must be signed with a trusted
test certificate on the target (or via a separately trusted signing
certificate) before installation. A green CI build proves compilation and
packaging only.

## Hardware status

TypixNode documents testing on CM5 + CM5 IO Board; Raspberry Pi 4/400 is
explicitly untested upstream. The Pi 400 test must therefore capture at least:

1. driver service load and PnP status for FN1;
2. driver diagnostics (especially `DiagSvcStage`: 120 = miniport ready,
   130 = scan results, 140 = connected);
3. NDIS adapter presence, WLAN scan, WPA2 connection and DHCP/IP traffic.

Reference: [upstream Wi-Fi driver README](https://github.com/TypixNode/rpi-windows-arm64-drivers/tree/d1d36f460ab96f37d6b28ba1f6a634cbc708b372/drivers/wifi-cyw43455).

## Licensing

The Windows driver source is GPL-3.0-or-later; Linux-derived files and
firmware carry separate notices. The CI artifact includes the applicable
license and notice files. See upstream `COPYING`, `LICENSE.brcmfmac-ISC`,
firmware `WHENCE`, and `NOTICE.md`.

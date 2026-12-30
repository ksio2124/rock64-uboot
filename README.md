# rock64-uboot

Mainline U-Boot builds and patches for the **Pine64 ROCK64 (RK3328)** that fix boot failures with modern large Linux kernels (common on NixOS and rolling Linux distributions).

## Why this is needed

Stock U-Boot `include/configs/rk3328_common.h` puts `ramdisk_addr_r` at `0x06000000`, which leaves only ~62 MiB above `kernel_addr_r` (`0x02080000`). Modern kernels relocate past `0x06000000` and fail before Linux starts:

```text
Moving Image from 0x2080000 to 0x2200000, end=0x6800000
ERROR: RD image overlaps OS image (OS=2200000..6800000)
```

This repository applies [`patches/0001-rockchip-rk3328-expand-space-for-decompressed-kernel.patch`](patches/0001-rockchip-rk3328-expand-space-for-decompressed-kernel.patch), which aligns `rk3328_common.h` with the upstream memory layout already used by `rk3399` (commit `ddb3d7e635c4`) and `rk35xx` (commit `69b73877f02c`):

| Variable | Old (RK3328 stock) | New (`rk3399`/`rk35xx` layout) | Notes |
| --- | --- | --- | --- |
| `scriptaddr` | `0x00500000` | `0x00c00000` | |
| `pxefile_addr_r` | `0x00600000` | `0x00e00000` | |
| `kernel_addr_r` | `0x02080000` | `0x02000000` | 32 MiB |
| `kernel_comp_addr_r` | `0x08000000` | `0x0a000000` | 128 MiB gap for kernel image |
| `kernel_comp_size` | `0x2000000` (32 MiB) | `0x8000000` (128 MiB) | Decompression buffer |
| `fdt_addr_r` | `0x01e00000` | `0x12000000` | 288 MiB (cleanly above buffer) |
| `fdtoverlay_addr_r` | `0x01f00000` | `0x12100000` | 1 MiB above FDT |
| `ramdisk_addr_r` | `0x06000000` | `0x12180000` | 289.5 MiB (stays below 512 MiB) |

> **Why not `0x10000000` / `0x20000000`?** Earlier local NixOS workarounds moved `ramdisk_addr_r=0x10000000` and `fdt_addr_r=0x20000000`. That works on 4 GiB boards, but `0x20000000` (512 MiB) is unsafe on 512 MiB RK3328 boards and diverges from upstream Rockchip conventions. Aligning with `rk3399`/`rk35xx` keeps all load addresses below 512 MiB while giving 128 MiB for the kernel and 128 MiB for decompression.

## Included variants (Nix flake)

All packages include the memory-layout patch and install:
- `idbloader.img` — SPL/TPL (SD/eMMC sector `64`)
- `u-boot.itb` — FIT image with U-Boot proper + BL31 (SD/eMMC sector `16384`)
- `u-boot-rockchip.bin` — combined SD/eMMC image (`idbloader.img` + padding + `u-boot.itb`, sector `64`)
- `u-boot-rockchip-spi.bin` — SPI NOR flash image

| Flake output | DDR timing | When to use |
| --- | --- | --- |
| `.#uboot-rock64-666` (`default`) | 666 MT/s (`ubootRock64v2`) | Safest default for **ROCK64 v2** boards with marginal DDR3 routing |
| `.#uboot-rock64-1600` | 1600 MT/s (`ubootRock64`) | Stock mainline U-Boot timing (try on v3 or known-stable boards) |
| `.#uboot-rock64-933` | 933 MHz / 1866 MT/s (`rkbin` v1.22) | Optional tuned LPDDR3 timings (1848 MHz DPLL / 924 MHz DDR) — **see warning below** |

## Optional: 933 MHz (`1866` MT/s) LPDDR3 timings

[`dts/rk3328-sdram-lpddr3-1866.dtsi`](dts/rk3328-sdram-lpddr3-1866.dtsi) contains LPDDR3 SDRAM timing parameters extracted from Rockchip **`rkbin` v1.22** (`lp3_freq=933` → **1848 MHz DPLL / 924 MHz DDR**).

In the Nix flake, `uboot-rock64-933` enables it by replacing the default `rk3328-sdram-lpddr3-1600.dtsi` in `postPatch`:

```nix
cp ./dts/rk3328-sdram-lpddr3-1866.dtsi arch/arm/dts/rk3328-sdram-lpddr3-1600.dtsi
```

And in a manual (non-Nix) U-Boot build, copy the file before running `make`:

```sh
cp /path/to/rock64-uboot/dts/rk3328-sdram-lpddr3-1866.dtsi arch/arm/dts/rk3328-sdram-lpddr3-1600.dtsi
```

> **Note:** `arch/arm/dts/rk3328-rock64-u-boot.dtsi` includes `"rk3328-sdram-lpddr3-1600.dtsi"` by name, so replacing that file swaps in the `933` timings without needing an extra DTS patch.

### Stability warning for 933 timings
Not all ROCK64 boards are stable above 666 MT/s — especially early ROCK64 v2 hardware with marginal DDR3 routing. Treat `uboot-rock64-933` as **experimental overclocking/tuning**:
1. Test from a **spare SD card** first (never flash directly to SPI before validating).
2. Stress-test memory thoroughly on your specific board (e.g., `memtester`, `tinymembench`, `stress-ng`).
3. If you see random crashes, filesystem corruption, or hang during boot, drop back to `uboot-rock64-666` (or `uboot-rock64-1600`).

*(On a NixOS config using flakes, this same pattern works as an `ubootRock64.overrideAttrs` with `patches` + the `cp` line in `postPatch` — just keep your `boot.loader.generic-extlinux-compatible.enable = true;` setup and leave the legacy `0x10000000`/`0x20000000` overrides out if using the patch in this repo.)*

## Building with Nix

Cross-compiling from `x86_64-linux` or building natively on `aarch64-linux` works identically:

```sh
# Safest ROCK64 v2 default (666 MT/s)
nix build github:ksio2124/rock64-uboot#uboot-rock64-666

# Stock mainline timing (1600 MT/s)
nix build github:ksio2124/rock64-uboot#uboot-rock64-1600

# Experimental rkbin v1.22 timing (933 -> 1848 MHz DPLL / 924 MHz DDR)
nix build github:ksio2124/rock64-uboot#uboot-rock64-933
```

Outputs appear in `./result/`: `idbloader.img`, `u-boot.itb`, `u-boot-rockchip.bin`, and `u-boot-rockchip-spi.bin`.

## Building on any Linux distribution (non-Nix)

1. Install build tools and an `aarch64-linux-gnu-` cross-compiler (plus `dtc`, `bison`, `flex`, `swig`, `python3-pyelftools`, `python3-libfdt`, `libssl-dev`, `xxd`, `bc`).
2. Build Rockchip `rk3328` ARM Trusted Firmware (`bl31.elf`) from [Trusted Firmware-A](https://github.com/ARM-software/arm-trusted-firmware) with `PLAT=rk3328 bl31`.
3. Clone U-Boot and apply the patch:
   ```sh
   git clone https://source.denx.de/u-boot/u-boot.git
   cd u-boot
   git am /path/to/rock64-uboot/patches/0001-rockchip-rk3328-expand-space-for-decompressed-kernel.patch
   ```
4. *(Optional)* Choose DDR timing before configuring:
   - **666 MT/s (ROCK64 v2 safe):**
     ```sh
     sed -i 's/rk3328-sdram-lpddr3-1600.dtsi/rk3328-sdram-lpddr3-666.dtsi/' arch/arm/dts/rk3328-rock64-u-boot.dtsi
     ```
   - **1600 MT/s:** leave as-is.
   - **933 / 1866 MT/s (experimental):**
     ```sh
     cp /path/to/rock64-uboot/dts/rk3328-sdram-lpddr3-1866.dtsi arch/arm/dts/rk3328-sdram-lpddr3-1600.dtsi
     ```
5. Build:
   ```sh
   export CROSS_COMPILE=aarch64-linux-gnu-
   export BL31=/path/to/bl31.elf
   make rock64-rk3328_defconfig
   make -j"$(nproc)"
   ```
   Outputs in the build tree: `idbloader.img`, `u-boot.itb`, `u-boot-rockchip.bin`, `u-boot-rockchip-spi.bin`.

## Flashing to an SD card (or eMMC)

> Verify your target device with `lsblk` and confirm partition 1 starts after sector **`18500`** (`sudo fdisk -l /dev/sdX`). Unmount all partitions on `/dev/sdX` first.

1. Back up existing bootloader sectors:
   ```sh
   sudo dd if=/dev/sdX of=~/rock64-uboot-backup.img bs=512 count=32768 status=progress
   ```
2. Write the bootloader (either **two-file** or **one-file** — they produce the same layout):
   ```sh
   # Two-file method
   sudo dd if=result/idbloader.img of=/dev/sdX bs=512 seek=64 conv=notrunc status=progress
   sudo dd if=result/u-boot.itb of=/dev/sdX bs=512 seek=16384 conv=notrunc status=progress
   sync
   ```
   ```sh
   # Equivalent single-file method (u-boot-rockchip.bin bundles both)
   sudo dd if=result/u-boot-rockchip.bin of=/dev/sdX bs=512 seek=64 conv=notrunc status=progress
   sync
   ```
   *(Rollback: `sudo dd if=~/rock64-uboot-backup.img of=/dev/sdX bs=512 conv=notrunc status=progress && sync`.)*

## Booting from SD when SPI flash already has U-Boot

ROCK64 BootROM boot order is **SPI → eMMC → SD card**. To test a new U-Boot from SD without modifying SPI:

1. Power off the board completely.
2. Bridge **Pin 23 (`SPI_CLK_M2`)** and **Pin 25 (`GND`)** on the 40-pin Pi-2 bus header with a jumper cap or wire.
   *(If an eMMC module is installed, also disable it with the 2-pin eMMC disable header near the eMMC socket.)*
3. Power on with the test SD card inserted, wait **~2–3 seconds**, and remove the jumper.

## Verifying on serial console (`1500000` baud, `8N1`)

Interrupt autoboot and check the active environment:

```text
printenv scriptaddr pxefile_addr_r kernel_addr_r kernel_comp_addr_r kernel_comp_size fdt_addr_r fdtoverlay_addr_r ramdisk_addr_r
```

> **Saved environment caveat:** `rock64-rk3328_defconfig` sets `CONFIG_ENV_IS_IN_MMC=y`. A previously saved U-Boot environment on SD/eMMC will override the compiled-in defaults. To test the new defaults temporarily without overwriting your saved environment, run `env default -a` (do **not** run `saveenv`), verify `printenv`, then run `boot`.

## Hardware validation status

- The memory-layout patch is formatted against upstream U-Boot `2027.01-rc5` and passed `scripts/checkpatch.pl` with `0 errors, 0 warnings`.
- The earlier local address workaround (`ramdisk_addr_r=0x10000000`, `fdt_addr_r=0x20000000`) was hardware-tested on a 4 GiB ROCK64 v2 booting NixOS Linux `6.18.60`.
- The unified `rk3399`/`rk35xx`-aligned layout (`0x12000000` / `0x12100000` / `0x12180000`) is **build-verified**; hardware cold-boot testing on ROCK64 v2 is in progress.

## License

`GPL-2.0-or-later` (matching U-Boot and the SPDX header on `dts/rk3328-sdram-lpddr3-1866.dtsi`). See [`LICENSE`](LICENSE).

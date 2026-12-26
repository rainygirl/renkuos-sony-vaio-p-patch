# VAIO P Haiku OS Patch Scripts

한국어 버전은 [`README.ko.md`](README.ko.md) 참고 / For Korean, see [`README.ko.md`](README.ko.md).

This folder contains the scripts that apply the Sony VAIO P (VGN-P70H_G) boot/install/hardware patches to [RenkuOS](https://github.com/RenkuOS/Source), an operating system forked from [Haiku](https://www.haiku-os.org/), and build it into a **32-bit** ISO.

The patches are applied to the latest RenkuOS/Source `main` commit at build time, not to Haiku's own source. The builder applies `vaio-p-patches.diff` to that checkout before building. The diff was last rebased and verified on `b2f4bd0324` (RenkuOS `main`, 2026-12-22); set `RENKU_REF=b2f4bd0324` to build exactly that.

RenkuOS publishes x86_64 images, which the VAIO P cannot run: its Atom Z520 has no long mode. This project builds the latest source as an `x86_gcc2h` hybrid instead.

## Current ISO

`renku-vaio-p-current.iso.gz` is RenkuOS/Source commit
`b2f4bd0324` (`main` on 2026-12-22) with the patches in this repository
and the patched wpa_supplicant from
[`wpa_supplicant/`](wpa_supplicant/). [Download it from the GitHub release](https://github.com/rainygirl/renkuos-sony-vaio-p-patch/releases/tag/2026.12.26)
and unpack it with `gunzip` before writing it to a USB stick.

- `renku-vaio-p-current.iso.gz` SHA-256: `c54509e520b6deb8df5a6d48aa8c9db0541c28016e9843c74747f55377108376`
- `renku-vaio-p-current.iso` (unpacked) SHA-256: `ed06a106248c5ef82803190a83050de262327864d54cacce20d35f218c22cfd3`

The ISO was tested in QEMU with the VAIO P's CPU (`qemu-system-i386 -cpu n270 -smp 1`):
it boots to the Welcome dialog and, with "Try it out", to the desktop with
Deskbar and Tracker. The same system packages were installed on a VAIO P
first: two CPUs, Wi-Fi joined by itself, Bluetooth online, the camera live in
CodyCam, and the Fn brightness keys working.

## Repeated reboots at power-on are expected

On the VAIO P the second CPU cannot always be started: whether it answers is decided by the firmware once per power-on, and the only thing found to change the outcome is another POST. So when it does not answer, the boot loader **reboots the machine on purpose** and tries again, showing:

```
SMP: second CPU did not answer. Rebooting on purpose to re-roll the firmware state.
This is expected and may repeat several times before the machine finishes booting.
```

- It retries **at most 8 times**. Each retry is one POST of about 30 seconds, so allow **4-5 minutes** before deciding anything is wrong.
- It ends one of two ways: the second CPU answers and the machine boots with **two CPUs**, or all 8 retries are used and it boots with **one CPU**. Neither is a failure.
- Not normal: the same message repeating well beyond 8 reboots, or a `Kernel Debugging Land` / `PANIC` screen.

After it is up, this shows what happened on that boot:

```sh
grep -iE 'reroll|early wake' /var/log/syslog
```

`AP came up after N deliberate reboot(s)` means it got both CPUs; `AP unresponsive after 8 reroll(s)` means the retries ran out and it continued with one.

## Do not run `pkgman update` (or update through HaikuDepot) on this machine

`pkgman update`/HaikuDepot's "Update" pull the latest `haiku` package -- which contains the kernel, all kernel add-ons, and the kits -- from the online repository and replace the one this ISO was built with, silently undoing every hardware-specific fix these patches make (in particular, re-enabling `x86_acpi_cstates` on this exact CPU, which hard-hangs the machine). Confirmed on real hardware: a freshly installed, working system stopped booting (Haiku logo shows, then freezes, no boot icons, no debug output even with it enabled -- because the machine reboots into a system now missing this ISO's fixes) immediately after running `pkgman update`. There is no supported way to update this system other than rebuilding and reinstalling from a newer patch baseline.

## Files

| File | Description |
|---|---|
| `vaio-p-patches.diff` | Unified diff containing every VAIO P patch. Generated with `git diff --cached --binary` in the patched source tree; without `--binary` a binary file becomes a "Binary files ... differ" line that `git apply` silently skips. |
| `check-vaio-p-patches.sh` | Run before committing a regenerated diff (see below): `git apply --check` on a clean worktree of the base revision, then `jam -n @nightly-anyboot` on the result. |
| `build-vaio-p-iso.sh` | Runs on **Linux (amd64)**. Clones RenkuOS/Source and buildtools, checks out the commit the current RenkuOS nightly was built from, applies the patch, builds the 32-bit cross-toolchain, and runs `jam -q @nightly-anyboot`. |
| `docker-build-vaio-p-iso.sh` | **macOS**-side wrapper. Sets up an amd64 Docker container (`ubuntu:22.04`, Rosetta-accelerated, named `vaio-p-builder`) with the whole build on a Docker named volume, runs `build-vaio-p-iso.sh` inside it, and copies the ISO out. |
| `LICENSE` | MIT license covering the new code added by these patches (the `sony_ec` and `intel_est` drivers in particular). |
| `wpa_supplicant/` | A patch for Haiku's wpa_supplicant, and the package built from it (`wpa_supplicant-2.11.haiku.1.renku1-1-x86_gcc2.hpkg`), which the image carries instead of the HaikuPorts one: a join that net_server started by itself no longer ends in a modal password dialog that blocks every later join. Goes with the `NetServer.cpp` change in the diff; see its README for why, how the package is built, and how the image picks it up. |

The legacy `x86_gcc2` cross-compiler requires `-m32` host support, which neither macOS nor arm64 Linux provide -- so it cannot be built directly on macOS, nor in an arm64 container. On macOS, always build through `docker-build-vaio-p-iso.sh`, which runs everything inside an amd64 Linux container and refuses to reuse a container of another architecture.

## Usage

### macOS

```sh
cd tools/vaio-p
./docker-build-vaio-p-iso.sh ~/renku-vaio-p.iso
```

Make sure Docker Desktop has **Use Virtualization Framework** and **Use Rosetta for x86/amd64 emulation** enabled — otherwise the build runs under full QEMU emulation instead of Rosetta acceleration and takes many hours instead of ~1-2.

### Linux

```sh
cd tools/vaio-p
./build-vaio-p-iso.sh ~/vaio-p-work ~/renku-vaio-p.iso
```

### Environment variables

- `SKIP_CROSS_TOOLS=1` : Skip rebuilding the cross-compiler if it already exists (useful when only a patch changed — the cross-tools build alone takes ~1-1.5 hours).
- `RENKU_REF` : Branch/tag/commit of RenkuOS/Source to build. Defaults to the latest `main` commit. Set this to a commit or branch to reproduce an older build.
- `DISTRO_COMPATIBILITY` : `configure --distro-compatibility`. Defaults to `default`, as the RenkuOS nightly uses.
- `IMAGE_LABEL` : `HAIKU_IMAGE_LABEL`. Defaults to `RenkuOS`, as the nightly uses.
- `CONTAINER_NAME` (macOS wrapper only) : Build container name. Defaults to `vaio-p-builder`.
- `WORK_VOLUME_NAME` (macOS wrapper only) : Docker named volume holding the whole build -- source, toolchain and objects. Defaults to `haiku-vaio-p-work`. It must not be a macOS bind mount: the build reads and writes file types as extended attributes, which bind mounts (virtiofs) do not support.
- `JOBS` : Parallelism for `configure`/`jam`. Defaults to `nproc`.
- `JAM_TARGET` : Build a single target (such as `app_server`) instead of the image. It is built as `jam @nightly-anyboot build <target>`: outside the image's profile the OpenSSL build feature is off, and `libbnetapi`/`haiku.hpkg` come out without HTTPS. An image build removes a `haiku.hpkg` that lacks `lib:libssl`/`lib:libcrypto` and checks the finished one.

### Before committing a regenerated diff

Inside the build container (or on the Linux build host), with the RenkuOS/Source checkout the diff was made from and its configured output directory:

```sh
./check-vaio-p-patches.sh /path/to/renku /path/to/generated.x86_gcc2h <base-commit>
```

It applies the diff to a clean detached worktree of `<base-commit>` (default: that checkout's `HEAD`) and runs a jam dry run of `@nightly-anyboot` there, so a file that exists only in your working tree -- not in the diff -- fails here with `don't know how to make <file>` instead of in the next build. It needs the packages in `vaio-p-packages` beside the source tree, which `build-vaio-p-iso.sh` downloads. Set `JAM` if jam is not on `PATH`.

Intel microcode is not stored in this repository. The image build downloads it from Intel's [Intel-Linux-Processor-Microcode-Data-Files](https://github.com/intel/Intel-Linux-Processor-Microcode-Data-Files) at a pinned commit and checks each file's SHA-256, through RenkuOS's own list in `build/jam/images/definitions/regular`, to which the patch adds the VAIO P's `06-1c-02`. Intel's license file is installed beside the microcode as `LICENSE.intel-ucode`.

### Why `--distro-compatibility default`

That is what the RenkuOS nightly builds with. It ships no trademarked artwork, so an installed system comes up without the desktop logo; [`restore-haiku-logo.sh`](restore-haiku-logo.sh) puts it back. The boot splash is RenkuOS's own, unchanged: no logo, a row of stage icons, each of which turns into a letter of R-E-N-K-U-O-S as boot progresses.

## Graphics

The ISO carries a small driver for this machine's Intel SCH US15W (Poulsbo,
"GMA500"), so the mouse pointer is drawn by the display engine rather than by
app_server in software. Nothing has to be installed or turned on; `ls
/dev/graphics/` shows `poulsbo` next to `vesa` on a patched system.

The driver also drives the chip's PowerVR SGX 2D engine and offers the blit,
fill and invert hooks, but app_server never calls them: it composes everything
in a back buffer in main memory and pushes finished rectangles to the screen, so
it never copies inside the frame buffer. Measured here, that back buffer work
costs about as much as the engine would. There is no 3D acceleration.

The chip's video overlay engine is offered through the overlay hooks: it takes
`B_YCbCr422` up to 1920x1088 (or `B_RGB32` up to 960x1080) and scales it in
hardware, so MediaPlayer does no colour conversion or scaling on the CPU.
Buffers are system RAM bound into the GPU's address table, so 720p and 1080p
both fit. The overlay registers, the order they must be set in and the display
FIFO split come from Alex's (ishad0w)
[Poulsback](https://github.com/ishad0w/poulsback), the open driver and
documentation for the GMA 500/600; its MIT register-image encoder is carried
with its notice. Earlier versions of this patch said the chip had no overlay
and used the RGB-only sprite plane instead; that was wrong.

The same driver is available separately, for unpatched systems, at
[haiku-gma500-driver](https://github.com/rainygirl/renkuos-gma500-driver).

## Video

WebPositive plays HTML5 video, YouTube included, and the H.264 is decoded on
the GMA500's video decoder: 360p from YouTube costs 5.8 ms of CPU per frame
against 17.1 ms in software. The ISO ships four packages for it from the
`x86_gcc2-webpositive` repository on pkgman.rainygirl.com --
`haikuwebkit_x86` 1.9.19-30 (HaikuWebKit 1.9.19 never registered its media
engine, so no `<video>` played at all), the `msvdx_media_x86` Media Kit
decoder, Intel's `msvdx_firmware`, and `webpositive_hwvideo` tying them
together. Source and notes:
[haiku-webpositive-msvdx](https://github.com/rainygirl/renkuos-webpositive-msvdx).
`MSVDX_MEDIA=0` in WebPositive's environment forces software decoding.
Since 2026.12.26 the four are RENKU builds (`haikuwebkit_x86` 1.9.19-30,
`msvdx_media_x86` 1.0.0-4, `msvdx_firmware` 0.30-2, `webpositive_hwvideo`
1.0.0-2), the same files as in the repository.

## CA certificates

The x86_gcc2 build-packages snapshot the image is built against pins
`ca_root_certificates` 2026_07_16, and that snapshot cannot be bumped from
here. The ISO carries the current HaikuPorts bundle instead,
`ca_root_certificates-2026_10_20-1-any.hpkg`, which `build-vaio-p-iso.sh`
downloads and checks against a pinned SHA-256. The build warns once the
pinned bundle is more than about six months old; then update the file name and
hash in `build-vaio-p-iso.sh` and the file name in the diff's
`vaioPCaRootPackages`.

## Boot volume grows into free disk space

The image keeps the size it was built with: written to a larger disk, or run
as a raw image on a larger virtual disk, `/boot` still had about 74 MiB free.
`renku_grow_boot` (a `desktop` job in `data/launch/user`) now gives the boot
volume the free space right after it, ported from RenkuOS arm64's 0046/0108:

- It changes something only when the boot volume is a writable BFS volume
  with the home folder on it, and either the whole (unpartitioned) disk or a
  primary partition of an MBR that no other partition follows, with at least
  64 MiB unpartitioned after it. Then it stretches that one MBR entry over the
  free space (nothing else on the disk is written), writes
  `~/config/settings/kernel/drivers/bfs`, shows a "Restart" alert and
  restarts. GPT disks, logical partitions, a partition with another one after
  it, the CD and an installed system whose partition already ends where the
  next one starts or at the end of the disk are left alone.
- On the next boot BFS grows the file system into its partition while the
  volume is being mounted (`Volume::_GrowToPartition()`), only with a clean
  journal. The settings name the volume's current size in blocks and the
  partition's size in bytes, so they cannot make any other BFS volume grow;
  `renku_grow_boot` removes them once the volume fills its partition. It
  restarts only once: if the volume did not grow, a later boot does it.
- The growth is capped where BFS's journal would drop below 512 blocks (with
  2 KiB blocks and a 2048 block journal, 48 GiB more; with the 4096 block
  journal of a volume made larger than 1 GiB, about 112 GiB more), and the
  partition is stretched no further than that.
- `renku_grow_boot --dry-run` says what it would do and changes nothing.

## TLB flushes from another address space (Haiku backport)

The diff carries Haiku 790c7a9315 ("kernel/x86: Use the correct page directory
for TLB invalidation.", which amends 3214eedc80) unchanged; the file comes out
byte for byte as upstream has it. `X86VMTranslationMap::Flush()` passed the
current CR3 as the invalidation context, and since 3214eedc80 a CPU skips the
flush when its own CR3 differs from the context. So when a user address space
was changed from another one -- by a kernel thread such as the page daemon or
the page writer, which keeps whichever page directory last ran, or by another
team -- the CPUs actually running that team ignored the flush and kept stale
TLB entries. The context is now the map's own page directory (`pgdir_phys`,
on PAE the PDPT address that is loaded into CR3 at a context switch).

It only matters with two or more CPUs: the VAIO P's Atom Z520 has two logical
CPUs and runs the PAE paging. On one CPU nothing to flush is left behind --
without PCIDs, loading another CR3 already drops the user entries -- so the
local flush that the change now skips there was never needed.

Tested in QEMU (`-cpu n270`), on two images that differ only in
`kernel_x86`. The two-CPU case itself could not be run there: with `-smp 2`
the boot loader triple-faults while starting the second CPU and resets over
and over, with or without this change, so the kernel is never reached. On one
CPU, 50 boots of each: no kernel panic, no KDL and no failed boot either way.
The separate page-corruption bug showed up in both (Deskbar's file corrupted in
4 boots before and 2 after; an app crash in 6 and 3), as it should, since one
CPU never needed this fix.

## After building

A successful build only verifies the source compiles — real verification requires the actual hardware: boot from USB with ACPI on and no Safe Mode, install to the internal disk (create an Intel partition map + BFS partition in DriveSetup first, then install), then confirm it survives a reboot.

## AI disclaimer

These patches were produced by a human working with Claude. The work was driven by measurements taken on the actual machine -- syslogs, KDL sessions, disassembled DSDT, direct reads of PCI config space and physical memory, and vendor errata documents -- and every fix described here was verified on the real hardware before being written down. Several conclusions in earlier drafts were wrong and were corrected only because the measurements contradicted them; a few open questions are still marked as unresolved rather than papered over.

**The Haiku project does not accept AI-assisted contributions, and none of this has been or should be submitted upstream.** It is a personal patch set for one machine, published in that spirit under the same MIT terms as the code it modifies. If you reuse any of it, please carry this notice with it.

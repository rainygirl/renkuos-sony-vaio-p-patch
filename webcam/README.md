# VAIO P webcam patches

한국어: [`README.ko.md`](README.ko.md) / Italiano: [`README.it.md`](README.it.md)

This folder holds the USB webcam (UVC) changes from `../vaio-p-patches.diff`, split out so they can be handed on separately. The hunks are copied unchanged: `vaio-p-patches.diff` still contains them, and the VAIO P ISO build still uses that file.

Background: the Sony VAIO P's built-in camera is a USB 2.0 UVC device that streams YUY2. Haiku's `usb_webcam` media add-on ships with UVC compiled out. Even with it compiled in, capture fails at several layers: the add-on, the USB Kit, `usb_raw`, and the EHCI driver. These patches fix each layer.

## Files

Apply in numeric order. Each diff is a plain `git diff` against the source tree root. There is no `03` or `05` any more: RenkuOS `b70572c9e5` already carries equivalent fixes (see below), and the other numbers are kept as they were.

| File | Scope | What it does |
|---|---|---|
| `01-usb_webcam-uvc.diff` | `src/add-ons/media/media-add-ons/usb_webcam/` (7 files) | Enables UVC in the Jamfile and fixes the UVC path. The main fix: `AcceptVideoFrame()` sent the 0-based list position as the 1-based UVC frame index, so the camera streamed a different resolution than the host decoded. Also: YUY2 decoding with bounds clamps; high-bandwidth `wMaxPacketSize` decoding; fixed-stride packet walking; double-buffered capture on the new Queue/Wait API; FID-anchored deframing; a stale-frame drain; no black flashes on dropped frames; a `StopTransfer()` teardown order fix (it caused a "USB object did not become idle" panic); and a lock around `fFrames.AddItem()` on the USB thread. On `b70572c9e5` it also replaces the UVC deframer RenkuOS rewrote in `5f1a56a623` with the one the VAIO P runs. |
| `02-usbkit-queued-isochronous.diff` | `usb_raw.cpp`/`.h`, `USBEndpoint.cpp`, `USBKit.h` | New `B_USB_RAW_COMMAND_QUEUE_ISOCHRONOUS`/`WAIT_ISOCHRONOUS` ioctls and `BUSBEndpoint::QueueIsochronous()`/`WaitIsochronous()`. They let two isochronous transfers be outstanding at once, so a capture loop leaves no gap for the device to transmit into. They sit beside RenkuOS's own isochronous stream ioctls, which are left as they are, as is the old blocking ioctl. **`01` does not compile without this.** |
| `04-codycam.diff` | `src/apps/codycam/VideoConsumer.cpp`/`.h` | CodyCam display: letterboxing instead of stretching, and rotating through all three bitmaps when the producer owns the buffers (fixes a tearing race). Independent of the others. |
| `06-default-video-input.diff` | `src/servers/media/DefaultManager.cpp`/`.h`, `NodeManager.cpp`/`.h`, `src/apps/codycam/CodyCam.cpp`/`.h` | A default video input that is always a camera that exists. The media server only looked for a video input during a rescan and only while none was set, and it never forgot a node that went away: once the camera's node was replaced (the add-on reloaded, the device re-enumerated), `BMediaRoster::GetVideoInput()` failed until the media services restarted, with the new node running. Now a node that goes away stops being the default, and `GetVideoInput()` with no default picks the first live physical video producer, as the default audio input is the first real physical input; a camera saved as the default in Media still wins when it is present. CodyCam gets a "Video input" menu listing the live cameras, the one in use marked, to switch between them; with none it says so, and a camera that appears later can be picked there. Switching keeps CodyCam's video window node, as releasing it closes the window. Independent of the others; needs RenkuOS `d1028141c2` or later (see below). |

These patches also rely on a `BUSBInterface::SetAlternate()` fix: without it, `EndpointAt()` keeps returning alternate 0's endpoints and no isochronous data ever arrives. That fix is not included here because RenkuOS and Haiku master already carry it.

## On RenkuOS `b2f4bd0324` and later (2026-12-22)

RenkuOS fixed the same camera problems itself (atomozero `36d4e66bf2`, `937ba97d0d`, `84d0f05801`, `2815b7b17f`: frame index, YUY2, bounds, stream reading, unplug, and a deframer with a lock, drop-oldest, FID resync and broken-frame drop; `9bfe15f03a`: a dead default video input is forgotten and rescanned). So from `b2f4bd0324` on, `vaio-p-patches.diff` uses upstream's code and no longer carries `01`, `02` or `06`; they stay here, unchanged, for `b70572c9e5` and earlier. On `b2f4bd0324` neither `01` nor `06` applies, and `02` would apply but nothing uses it. CodyCam's "Video input" menu from `06` is not in the image built from `b2f4bd0324`.

`04` was regenerated against `b2f4bd0324`, the only one of the four still in `vaio-p-patches.diff`: `git apply --check` passes on a clean checkout of it.

## Base and verification

All four diffs are cut from the VAIO P patch set on [RenkuOS](https://github.com/RenkuOS/Source), a fork of Haiku, at `b70572c9e5` (2026-11-30), the revision the VAIO P image is built from. On a clean checkout of it, `git apply --check` passes for each on its own and `git apply` of all four in order succeeds. The files they produce are byte-identical to the same files with the full patch set applied, and compiled for 32-bit `x86_gcc2h` with only these four diffs applied, every object file of `usb_webcam.media_addon`, `CodyCam`, `libdevice.so`, `usb_raw` and `media_server` is byte-identical to the one in the build the VAIO P runs.

- `01` and `02` were rebased onto `b70572c9e5`. RenkuOS rewrote the UVC deframer in `5f1a56a623` and added its own isochronous stream ioctls to `usb_raw` and the USB Kit (pull requests #594 and #595), so the earlier versions no longer applied.
- `03` was dropped. RenkuOS reworked EHCI isochronous scheduling (pull request #596 and the `ehci:` commits up to `ab491009dd`), and the build the VAIO P runs carries none of its hunks.
- `05` was dropped. RenkuOS `aff0339349` keeps the event loop running without a time source, the same fix.
- `06` is unchanged. It builds on the media server's saved-default fallback, which RenkuOS added in `d1028141c2` and `e95a210256` (October 2026). The image built from the full patch set was tested in QEMU with a stand-in camera (a test media add-on with one or two physical video producers, and an application that registers its own): the default follows a replaced node, the menu switches between two cameras, and CodyCam starts and offers the menu with none.
- The earlier five-diff set was cut against RenkuOS `f04d7eb54a` (`hrev60072+55`) and checked on RenkuOS `68a8443336` and Haiku master `d8655a1bdc` (2026-09-17). It is in this repository's history up to commit `deaa354`, and does not apply to `b70572c9e5`.
- They were developed and run on the VAIO P as part of the full patch set. They were not tested on other hardware.

```sh
cd /path/to/haiku-or-renku-source
git apply /path/to/webcam/*.diff
```

## Testing notes

- **Replacing a media add-on without reinstalling.** A copy in `non-packaged/add-ons/media` loads *in addition to* the packaged one. Both then claim the camera and neither works. Hide the packaged file first with `/boot/system/settings/packages`:

  ```
  Package haiku {
  	BlockedEntries {
  		add-ons/media/usb_webcam.media_addon
  	}
  }
  ```

  Then put the built add-on in `/boot/system/non-packaged/add-ons/media/` and reboot. Remove the blocklist once a package with the fix is installed, or it hides the fixed add-on too.
- **Kernel/kit side.** `02` changes `usb_raw` (kernel) and `libdevice.so` together, and the new ioctl numbers must match. Ship both, or neither.
- **A "no camera" result that is not one.** Without `06`, `BMediaRoster::GetVideoInput()` can fail with the camera enumerated and producing frames: no default video input is assigned, or the default is a node that is gone. Check the syslog for `usb_webcam deframer` lines first. With `06` the media server logs `media_server: default video input ... is gone` and `media_server: no default video input; using node ...` when it changes the default.
- **Do not load another UVC add-on beside it.** For example, [haiku-uvc-webcam](https://github.com/atomozero/haiku-uvc-webcam) and this `usb_webcam` both claim the same device.

## Notice

These patches were produced by a human working with Claude, and were verified on the actual VAIO P hardware.

**The Haiku project does not accept AI-assisted contributions, and none of this has been or should be submitted upstream.** It is published under the same MIT terms as the code it modifies (see `../LICENSE`). If you reuse any of it, please carry this notice with it.

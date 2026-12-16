# wpa_supplicant: no modal dialog after an automatic join

`automatic-join-no-dialog.patch` changes Haiku's wpa_supplicant front end
(`wpa_supplicant/wpa_gui-haiku/main_haiku.cpp`). It goes together with the
`NetServer.cpp` change in `../vaio-p-patches.diff`, which marks the joins
net_server starts by itself (auto join, its retries, joins from the interface
settings) with a bool `automatic` in the `kMsgWPAJoinNetwork` request.

## Why

When a join does not complete within 15 seconds, the stock supplicant leaves
the network (removing the interface) and reposts the request with
`forceDialog`, which opens "Failed to join network. (Incorrect password?)".
That dialog is modal and runs in the application thread, so until somebody
answers it the supplicant processes no further requests. net_server sends its
joins without waiting for a reply, so its retries kept logging
`auto join "...": No error` while none of them reached the driver. An
unattended machine whose link had dropped stayed offline until the dialog was
answered or the machine was rebooted (VAIO P, 2026-12-16).

With the patch, a timed-out join that carries `automatic` is only logged
(`wpa_supplicant: automatic join of "..." on ... not complete after 15 s,
still trying (no dialog)`): the network stays selected, the supplicant keeps
trying, and net_server keeps retrying. A join the user starts (Deskbar,
Network preferences, `ifconfig ... join`) carries no `automatic` field and
still gets the dialog. A stored password that has really gone wrong is now
asked for only when the user joins the network by hand.

## Building the package

The base is the HaikuPorts recipe `net-wireless/wpa_supplicant`
2.11.haiku.1 (`srcGitRev` bdf3144ad606b226aca6f8fae103e671e4655138 of
github.com/haiku/wpa_supplicant), with the recipe's patches applied in order
(`wpa_supplicant-2.11-security.patchset`, `wpa_supplicant-2.11-gcc2.patch`,
`wpa_supplicant-extend-scanresults.patch` -- the last one is the recipe's
revision 2; the installed 2.11.haiku.1-1 does not have it), then this patch.

Built natively on x86_gcc2 (gcc 2.95.3), with `haiku_devel` of the installed
system and `openssl3_devel` 3.5.7:

```sh
cd wpa_supplicant && make wpa_supplicant
```

Packaged from the installed `wpa_supplicant-2.11.haiku.1-1` package: the
binary replaced (attributes from the build's `mimeset -F`, copied with
`copyattr -d`), the catalogs and MIME entry unchanged, and in `.PackageInfo`
version and provides `2.11.haiku.1.renku1-1`, vendor `RENKU`, packager
`RENKU <renku@localhost>`. That version sorts above every 2.11.haiku.1-N, so
`pkgman install <file>` upgrades in place; a later upstream 2.11.haiku.2 or
2.12 would replace it and drop the change.

## In the image

The built package is kept here
(`wpa_supplicant-2.11.haiku.1.renku1-1-x86_gcc2.hpkg`, SHA-256
`92fd0a0aebc9f880e49036b9bce0cc98947a6d8a8350577cd275009588617bac`), and the
ISO carries it in place of HaikuPorts' `wpa_supplicant-2.11.haiku.1-1`:

- The image's HaikuPorts packages are named in `build/jam/DefaultBuildProfiles`
  (the `nightly-*` profile's `AddHaikuImageSystemPackages` list) and fetched
  from the versions listed in `build/jam/repositories/HaikuPorts/x86_gcc2`.
  The patch in `../vaio-p-patches.diff` names `wpa_supplicant` there only for
  `!gcc2` builds, and adds this file with `AddPackageFilesToHaikuImage`
  (`vaioPWpaSupplicantPackages`), the way the WebPositive video packages are
  added: the image's dependency resolution then sees it and adds no second
  copy.
- `build-vaio-p-iso.sh` copies it from this directory into `vaio-p-packages`
  beside the source tree (`LOCAL_PACKAGES`, pinned by SHA-256), and
  `docker-build-vaio-p-iso.sh` copies it into the container next to the
  script.

A rebuilt package needs a new file name or the same bytes: change the name and
hash in `LOCAL_PACKAGES`, in `vaioPWpaSupplicantPackages` and in the
wrapper's `docker cp` together.

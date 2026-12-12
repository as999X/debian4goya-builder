# debian4goya

Builds **Debian 13 (armhf)** for the Samsung Galaxy Tab 3 Lite (SM-T110, "goyawifi") from nothing: partitions, Debian,
the 4.19 kernel, GRUB/UEFI boot files and the **TouchWiz Next** desktop (a separate repository,
[as999X/touchwiz-next](https://github.com/as999X/touchwiz-next), downloaded automatically). Ready images are published in
[as999X/debian4goya-releases](https://github.com/as999X/debian4goya-releases).

Kernel changes: [as999X/android_kernel_samsung_goyawifi](https://github.com/as999X/android_kernel_samsung_goyawifi/tree/tabwiz-1.0-alpha5) · UEFI changes: [as999X/edk2-goyawifi](https://github.com/as999X/edk2-goyawifi/tree/tabwiz-1.0-alpha5)

## Use (Fedora)

    python3 debian4goya-builder.py                                  # a window
    sudo bash debian4goya.sh --card /dev/sdX  ~/Downloads/goya-android     # the whole card is erased
    sudo bash debian4goya.sh --image debian4goya.img ~/Downloads/goya-android

`goya-android` holds your own GT-P3110 firmware (`MOT-P3110XWBLH3-....zip` or its `.tar.md5`). No Samsung file is
distributed: pictures, sounds and fonts are taken from your copy at build time.

- A build that stops can be continued: run the same command and answer Y to "Continue from where it stopped?". The image does not grow.
- Everything temporary lives in `work/` next to the tool and is removed when the build ends well (`work/cache` stays; `sudo bash debian4goya.sh --clean` removes it).
- Own copy of the desktop sources: `TOUCHWIZ_NEXT_SRC=/path sudo -E bash debian4goya.sh ...`

Copyright (c) 2026 as999 (github.com/as999X), MIT License.

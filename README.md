# Abzu

> An elegant, powerful operating system for desktops, workstations and
> homelabs that honours and preserves the ancient traditions.

**Abzu** is a custom [BlueBuild](https://blue-build.org/) image built on top of
Universal Blue's `base-main` (Fedora Atomic / ostree-native container). It
ships a hand-crafted WindowMaker + GNUstep desktop experience, a deep-security
kernel configuration, retrocomputing and SDR tooling, a curated Flatpak
library, and first-class support for old Intel Macs — all delivered as an
immutable, signed, auto-updating OCI image.

[![bluebuild build badge](https://github.com/blue-build/template/actions/workflows/build.yml/badge.svg)](https://github.com/blue-build/template/actions/workflows/build.yml)

## Highlights

### Desktop & look-and-feel
- **WindowMaker** session (registered as an X session) with the **Gershwin**
  desktop environment built from source on a source-built **GNUstep** stack:
  Eau theme, Menu.app (global menu bar), Workspace.app (file manager, desktop
  & Dock) and a native X11 WindowManager.
- LightDM greeter, custom **Abzu Plymouth boot splash** ("a deep-water splash
  honouring Nammu, mother of the Abzu"), Abzu WindowMaker wallpaper set,
  Akkadian fonts, starship prompt and micro editor.
- **Cuneiform input method**: an IBus table for typing cuneiform signs
  (`just cuneiform-toggle` switches keyboards on the fly).

### Security & hardening
- Aggressive kernel arguments baked in via the recipe: `preempt=full`,
  `threadirqs`, forced IOMMU with strict translation, `lockdown=confidentiality`,
  `module.sig_enforce=1`, full Spectre/L1TF/SSBD mitigations, page-alloc
  shuffling, randomized kstack offsets and more.
- Kernel sysctl hardening drops, no-core-dump limits, module blacklists.
- **USBGuard** enabled by default (`just usbguard-list` / `just usbguard-policy`).
- **Chrony with NTS** for authenticated time sync.
- `just security-status` prints the active hardening state at a glance.

### Homelab & networking
- **Cockpit** (+ cockpit-podman) web console enabled at boot.
- **Sniffnet** network monitor, GQRX (Flatpak) and RTL-SDR udev rules.
- **Intel Speed Select** tooling, sched_ext (`scx-scheds`/`scx-tools` with
  `scx_loader` enabled).

### Retrocomputing & preservation
- **Apple2Pi**: a Raspberry Pi–style Apple II replica built from source, with
  FUSE 3 filesystem bridge (`fusea2pi`) and `a2pi.service` enabled; PC Cartridge
  System udev rules and launcher included.
- **Hotline** Navigator, **Snow** emulator (Classic Mac OS), **Triforce**
  (static recompiler of the Switch 2 OoT remake onto native x86-64/Vulkan),
  **Zaparoo** core for cartridge-style launching, and **Quiver Launcher** for
  community game catalogs.
- **b43 Wi-Fi firmware offline pack** and rEFInd/mactel-boot so 2006–2012
  Intel Macs (including 32-bit EFI models like the MacBook Pro 4,1) just work.

### Productivity & media
- Beets music tagger, Strawberry/Audacity, OBS, Krita, LyX, Stellarium
  (pre-configured), iCloud Linux tools, Fono, CunAI, Tether, LocalSend,
  SyncThing-y, Wine/Winetricks, R (plus the Sumera R package) and a large
  Flatpak selection (Waterfox, Tor Browser, VS Code, Discord, Steam +
  ProtonUp/ProtonTricks/SteamTinkerLaunch, Heroic, Lutris, OpenMW, …).

## Installation

> [!WARNING]
> [Ostree-native containers are still an experimental feature](https://www.fedoraproject.org/wiki/Changes/OstreeNativeContainerStable); try at your own discretion.

> **Intel Mac owners (MacBook Pro 4,1 and other 2006–2012 models):** if the
> Fedora installer fails at "Starting deployment" with *"An unknown error
> has occurred"*, that's a known 32-bit-EFI Anaconda bug — nothing is lost.
> Follow [`docs/MAC-INSTALL.md`](docs/MAC-INSTALL.md): install base
> Silverblue with a manually created 512 MiB FAT32 `/boot/efi` partition,
> run `fix-mac-efi.sh` once from the live USB, then rebase here as usual.
> The image ships rEFInd + mactel-boot and auto-detects ia32 vs x64 EFI.

To rebase an existing atomic Fedora installation to the latest build:

- First rebase to the unsigned image, to get the proper signing keys and
  policies installed:
  ```bash
  rpm-ostree rebase ostree-unverified-registry:ghcr.io/blue-build/template:latest
  ```
- Reboot to complete the rebase:
  ```bash
  systemctl reboot
  ```
- Then rebase to the signed image:
  ```bash
  rpm-ostree rebase ostree-image-signed:docker://ghcr.io/blue-build/template:latest
  ```
- Reboot again to complete the installation:
  ```bash
  systemctl reboot
  ```

The `latest` tag always points to the newest build. That build still uses the
Fedora version pinned in `recipes/recipe.yml`, so you won't accidentally be
updated to the next major version.

At the login screen, pick the **WindowMaker (Abzu)** session.

## Using the image: `just` recipes

Abzu extends uBlue's `just` command runner. Handy entry points:

| Command | What it does |
|---|---|
| `just about` | Show information about the Abzu image |
| `just install-refind` | Install the rEFInd boot manager (Intel Macs) |
| `just fix-mac-efi` | Repair the ESP/boot chain on 32/64-bit EFI Macs |
| `just mac-wifi-offline` | Install Broadcom b43 firmware from the on-image offline pack |
| `just install-cartridge` | Install PC Cartridge System components |
| `just cuneiform-toggle` | Toggle the cuneiform IBus input method |
| `just usbguard-list` / `just usbguard-policy` | Inspect USBGuard devices/rules |
| `just security-status` | Show active sysctl hardening & module blacklists |
| `just fono-setup` | Run Fono's setup wizard |
| `just icloud-tools-setup` | Install & authenticate icloud-cli-tools |

## Repository layout

```
├── recipes/recipe.yml        # BlueBuild recipe: base image, packages, kargs, files, systemd, flatpaks, signing
├── files/
│   ├── scripts/              # Build-time scripts (source builds: GNUstep/Gershwin, Hotline, Snow, Apple2Pi, Triforce, …)
│   ├── system/               # Layered filesystem tree (/etc, /usr, /var): themes, services, udev rules, bins
│   ├── etc/skel/             # Default user dotfiles (fono, beets, Zaparoo, WindowMaker, systemd user units)
│   ├── justfiles/            # Extra `just` recipes shipped in the image
│   ├── apple2pi/             # FUSE 3 replacements for the Apple2Pi build
│   └── mac-wifi-pkgs/        # Offline b43 firmware RPM pack for Intel Macs
├── docs/MAC-INSTALL.md       # Step-by-step Intel Mac installation guide
└── .github/workflows/        # Daily automated builds + ISO generation (BlueBuild)
```

## Building

Images are built automatically by GitHub Actions (daily at 06:00 UTC, plus on
pushes and manual dispatch) using [BlueBuild](https://blue-build.org/how-to/setup/).
To create your own variant, fork this template repository and follow the
BlueBuild setup docs, then update `recipes/recipe.yml`.

Local builds require the BlueBuild CLI:

```bash
bluebuild build recipe.yml -t abzu:local
```

## ISO

If you build on Fedora Atomic, you can generate an offline installer ISO with
the instructions available
[here](https://blue-build.org/how-to/generate-iso/#_top). Unfortunately these
ISOs cannot be distributed on GitHub for free due to their size, so public
projects need alternate hosting. The Abzu ISO additionally bundles the b43
offline Wi-Fi pack so old Intel Macs can rebase without Ethernet — see
[`docs/MAC-INSTALL.md`](docs/MAC-INSTALL.md).

## Verification

These images are signed with [Sigstore](https://www.sigstore.dev/)'s
[cosign](https://github.com/sigstore/cosign). Verify the signature by
downloading the `cosign.pub` file from this repo and running:

```bash
cosign verify --key cosign.pub ghcr.io/blue-build/template
```

## License

The Abzu project code is licensed under the terms of the [LICENSE](LICENSE)
file found in the repository root (Apache License 2.0). Third-party
components, artwork and desktop elements shipped in the image remain under
their respective licenses — see [LICENSES.md](LICENSES.md) for the full
credits, including artwork and desktop elements courtesy of Chaos Anomaly
and Liam / Z2r.

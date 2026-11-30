# Abzu — Licenses & Credits

Abzu is a composite operating-system image. The Abzu-specific code,
configuration and packaging in this repository are licensed under the
**Apache License 2.0** — see the [`LICENSE`](LICENSE) file in the repository
root. Everything else that ships inside the image (base OS, packages,
Flatpaks, third-party applications, artwork and fonts) remains under the
license of its respective upstream author. This file collects the important
notices and attributions.

---

## 1. Abzu project code

Copyright © the Abzu contributors.

Licensed under the Apache License, Version 2.0 (the "License"); you may not
use this file except in compliance with the License. You may obtain a copy of
the License at <http://www.apache.org/licenses/LICENSE-2.0>.

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS, WITHOUT
WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the
License for the specific language governing permissions and limitations under
the License.

## 2. Artwork, wallpapers & desktop elements

**Special thanks and credit: some artwork and desktop elements are courtesy
of Chaos Anomaly and Liam / Z2r.** Their work is featured in the Abzu
WindowMaker wallpaper set (`/usr/share/WindowMaker/Backgrounds/Abzu/`), the
Abzu Plymouth boot splash ("a deep-water splash honouring Nammu, mother of
the Abzu"), and assorted desktop iconography and theming elements.

These artistic works are **not** covered by the Apache 2.0 license above
unless explicitly stated otherwise by their authors; they are included here
by permission/attribution and may not be redistributed separately from the
Abzu image without the consent of their respective creators.

Additional artwork notes:

- **Fedora/GDM logo** (`usr/share/pixmaps/fedora-gdm-logo.png`): trademark
  and artwork of the Fedora Project (Red Hat, Inc.). Used per the Fedora
  trademark/artwork guidelines.
- **Gershwin / Eau theme assets**: part of the Gershwin desktop components
  (see §4).
- **Akkadian / cuneiform fonts**: subject to the licensing terms of their
  upstream font projects (typically SIL OFL — see the font package metadata
  inside the image).

## 3. Base image & build system

- **Universal Blue `base-main`** (<https://projectbluefin.io> /
  <https://github.com/ublue-os>) — Apache License 2.0.
- **BlueBuild** (<https://blue-build.org/>) — MIT License.
- **Fedora Atomic / ostree-native container base** — Fedora Project; each
  RPM package retains its own upstream license. The full machine-readable
  license list for the base image is available via
  `rpm -qa --qf '%{NAME} %{VENDOR} %{LICENSE}\n'` on a running system.
- **cosign / Sigstore** signatures — Apache License 2.0.

## 4. Third-party components built or installed from source

| Component | Upstream | License |
|---|---|---|
| GNUstep (make, libs-base, libobjc2) | <https://github.com/gnustep> | GPLv3+ / LGPLv3+ (per component) |
| Gershwin desktop (windowmanager, workspace, menu, eau-theme) | <https://github.com/gershwin-desktop> | As stated in each upstream repository |
| WindowMaker | <https://www.windowmaker.org/> | GPLv2+ |
| Apple2Pi | <https://github.com/dschmenk/apple2pi> | See upstream repository |
| Snow (Classic Mac OS emulator) | <https://github.com/twvd/snow> | See upstream repository |
| Triforce | (static recompiler, see `files/triforce`) | See upstream repository |
| Hotline Navigator | <https://github.com/fuzzywalrus/hotline> | See upstream repository |
| Zaparoo core | <https://github.com/ZaparooProject> | See upstream repository |
| Quiver Launcher | <https://github.com/LibreQuiver/quiver> | See upstream repository |
| libdispatch (swift-corelibs) | <https://github.com/apple/swift-corelibs-libdispatch> | Apache License 2.0 |
| Fono | <https://github.com/bogdanr/fono> | See upstream repository |
| icloud-linux | <https://github.com/IsmaeelAkram/icloud-linux> | See upstream repository |
| Tether | <https://github.com/zackb/tether> | See upstream repository |
| Intel Speed Select (sde) | Intel proprietary tool, redistributed via mirror | Proprietary — Intel license terms apply |

## 5. Flatpak applications

The following (and related) Flatpaks are pre-installed or offered; each
retains its own upstream license as listed on Flathub:

Waterfox, Tor Browser, VS Code, Discord, Steam, ProtonUp-Qt, ProtonTricks,
SteamTinkerLaunch, Heroic Games Launcher, Lutris, OpenMW, GQRX, OBS Studio,
Krita, LyX, Stellarium, Beets, Strawberry, Audacity, Dosage, Cuneo,
HedgeModManager, Flatseal, Bazaar, SyncThingy, and others as configured in
`recipes/recipe.yml`.

## 6. Firmware & kernel modules

- **b43 / Broadcom Wi-Fi firmware offline pack** (`files/mac-wifi-pkgs`):
  proprietary Broadcom firmware, redistributed under the terms of the
  Broadcom wireless license accepted by Fedora's `broadcom-wl`/`rpmspec`
  packaging.
- **RTL-SDR udev rules & tools**: GPL-2.0+ (Free Software).
- **Linux kernel & hardening drops**: GPL-2.0-only. Kernel source is
  available in the image's development container and from
  <https://cdn.kernel.org/pub/linux/kernel/>.

## 7. Other tools referenced

USBGuard (GPLv2+), Chrony (GPLv2+), LightDM (GPLv3+), micro (GPLv2+),
starship prompt (MIT), Wine/Winetricks (LGPLv2.1+ / GPLv3+), R & Sumera
package (GPLv2+), rEFInd (GPLv3+), mactel-boot (as per upstream).

---

## Disclaimer

Every external component mentioned above remains the property of its
respective copyright holders. Inclusion in the Abzu image does not imply
endorsement by any upstream project. If you believe an attribution is
missing or incorrect, please open an issue in this repository.

*Last updated: 2026-11-30*

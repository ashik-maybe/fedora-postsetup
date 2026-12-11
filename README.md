# Fedora Post-Install Scripts

Post-install scripts for Fedora 44+ and Ultramarine Linux. Scripts work on
GNOME and Wayland.

## Install

    git clone https://github.com/ashik-maybe/fedora-postsetup.git --depth=1
    cd fedora-postsetup

On stock Fedora, run:

    sudo ./fedora-postinstall.sh

On Ultramarine Linux, run:

    sudo ./ultramarine-postinstall.sh

`fedora-postinstall.sh` is for stock Fedora only. It enables RPM Fusion and
Flathub. It installs multimedia codecs. It optimizes DNF. Run it first.

`ultramarine-postinstall.sh` is for Ultramarine Linux only. Ultramarine
already includes RPM Fusion, Flathub, and multimedia codecs, so it only tunes
DNF, upgrades the system, and cleans up.

## Scripts

| Script | Purpose | Needs |
| --- | --- | --- |
| `fedora-postinstall.sh` | Baseline setup, codecs, RPM Fusion (stock Fedora) | root |
| `ultramarine-postinstall.sh` | Baseline DNF tune, update, cleanup (Ultramarine) | root |
| `setup-intel-drivers.sh` | Intel VA-API, OpenCL, Vulkan, thermald | root |
| `add_gnome-extensions.sh` | Install 3 GNOME Shell extensions | GNOME, `sudo` for dnf |
| `remove-gnome-packages.sh` | Remove unused GNOME packages (keeps Papers/Loupe/Showtime/Decibels). Destructive. | `sudo` |
| `remove-kde-packages.sh` | Remove unused KDE packages (keeps Okular/Gwenview/Dragon/Elisa). Destructive. | `sudo` |
| `remove-xfce-packages.sh` | Remove unused Xfce packages (keeps Atril/Ristretto/Parole/Mousepad/Galculator). Destructive. | `sudo` |
| `scripts/setup-virtualization.sh` | Install Virt-Manager and KVM. Use `--remove` to remove. | `sudo` |
| `scripts/setup-cloudflare-warp-wireguard.sh` | Install Cloudflare WARP. Use `--remove` to remove. | `sudo` |
| `scripts/setup-appimage-manager.sh` | Install Gear Lever and FUSE support | `sudo` for dnf |
| `scripts/setup-xfce-laptop.sh` | Xfce laptop display/power/touchpad setup (generic). Use `--dry-run`; `--profile`/`--power`/`--gestures` flags. | `sudo` only for power/gestures |
| `scripts/browsers/install-brave-browser.sh` | Install Brave Browser | `sudo` for dnf |
| `scripts/browsers/install-google-chrome.sh` | Install Google Chrome | `sudo` for dnf |
| `scripts/tools/setup-git-config.sh` | Install Git, SSH key, and commit signing | user (sudo only if git is missing) |
| `scripts/tools/install-vscodium.sh` | Install VSCodium. Validates repo first. | `sudo` for dnf |
| `scripts/tools/install-cursor.sh` | Install Cursor IDE from the official repo | `sudo` for dnf |
| `scripts/tools/install-obsidian.sh` | Install Obsidian from the kmf COPR | `sudo` for dnf, COPR |
| `scripts/tools/install-ghostty.sh` | Install Ghostty from the scottames COPR | `sudo` for dnf, COPR |
| `scripts/tools/setup-dev-tools.sh` | Install dev CLI tools in tiers. Use `--power`, `--build`, `--all` to add tiers. | `sudo` for dnf |

Each script accepts `--dry-run` (no changes). Scripts that gate changes
behind a confirmation accept `--yes` to skip it; `setup-git-config.sh` is
an interactive wizard and has no confirmation to skip.
Each script is independent. Run it alone. Safe to re-run.

## Download to ~/bin

No scripts install this tool. Download it by hand. Put it in `~/bin`.

- [FFmpeg Static Builds](https://johnvansickle.com/ffmpeg/) — FFmpeg without dnf

---
### fedora copr repos that might be helpful
- [Ghostty](https://copr.fedorainfracloud.org/coprs/scottames/ghostty/)
- [Helium for Linux](https://copr.fedorainfracloud.org/coprs/imput/helium)
- [Obsidian.md](https://copr.fedorainfracloud.org/coprs/kmf/Obsidian/)
---

## Notes

- Scripts target Fedora 44 and newer. `ultramarine-postinstall.sh` targets Ultramarine Linux.
- `remove-gnome-packages.sh` deletes packages. Run `--dry-run` first. Use `--purge-firefox-data` to also remove Firefox profile data (`~/.mozilla`, `~/.cache/mozilla`).
- `remove-kde-packages.sh` deletes packages. Run `--dry-run` first. Use `--purge-firefox-data` to also remove Firefox profile data (`~/.mozilla`, `~/.cache/mozilla`).
- `remove-xfce-packages.sh` deletes packages. Run `--dry-run` first. Use `--purge-firefox-data` to also remove Firefox profile data (`~/.mozilla`, `~/.cache/mozilla`).
- `add_gnome-extensions.sh` installs extensions. It does not enable them.
  Enable them in the Extensions app.

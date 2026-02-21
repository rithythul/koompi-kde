# KOOMPI KDE Desktop Branding

Reproducible setup script that transforms a fresh **Arch Linux + KDE Plasma** install into a fully branded **KOOMPI OS** desktop experience.

## What it does

| Component | Change |
|---|---|
| OS identity | `/etc/os-release`, `/etc/lsb-release`, `/etc/machine-info` — display name → KOOMPI OS |
| GRUB | Distributor label + `splash` kernel parameter |
| Plymouth | Minimalist boot splash (KOOMPI logo, dark background, dot spinner) |
| SDDM | Custom KOOMPI login theme (Qt6 QML, ColdRipple wallpaper, live clock) |
| Plymouth/SDDM handoff | Patched `sddm.service` so Plymouth stays visible through login |
| KDE ksplash | Disabled (Plymouth handles post-login transition instead) |
| Panel launcher icon | KOOMPI icon on kickerdash/kickoff launcher |
| KDE Look & Feel | BreezeDark base, candy-icons, ChromeOS-dark window decoration |
| Night Color | 5800 K constant warm white |
| Desktop wallpaper | ColdRipple (if installed) |

> **ID=arch is preserved** — all package management (pacman, AUR helpers, etc.) continues to work normally.

## Requirements

- Arch Linux (or Arch-based) with KDE Plasma installed
- `plymouth`, `sddm`, `grub`, `mkinitcpio`, `imagemagick` (auto-installed if missing via pacman)
- `ColdRipple` wallpaper: install with `sudo pacman -S plasma-wallpapers-next` (optional — script falls back to solid dark color)
- Root access via `sudo` (passwordless) or `pkexec` (GUI polkit prompt)

## Usage

```bash
git clone https://github.com/koompi/koompi-kde.git
cd koompi-kde
chmod +x install.sh
./install.sh
# Reboot when done
```

## Directory structure

```
koompi-kde/
├── install.sh                  # Main setup script
├── assets/
│   ├── koompi-icon-w.png       # KOOMPI logo (white, transparent bg)
│   ├── aurorae/
│   │   └── ChromeOS-dark/      # Window decoration (aurorae SVG theme)
│   └── icons/
│       └── candy-icons/        # Icon theme
├── plymouth/
│   └── koompi.plymouth         # Plymouth two-step theme descriptor
└── sddm/
    ├── Main.qml                # SDDM login screen (Qt6)
    ├── theme.conf              # SDDM theme config (wallpaper, logo path)
    └── metadata.desktop        # SDDM theme metadata
```

## What the script does NOT do

- Read, collect, or transmit any user data
- Change passwords, users, or sudo rules
- Modify personal files beyond KDE config files (panel icon, ksplash setting, wallpaper)
- Break pacman or AUR helpers (`ID=arch` is kept intact)

## Plymouth animation frames

Plymouth spinner frames (`animation-*.png`, `throbber-*.png`) are **not** bundled here — they are copied at install time from `/usr/share/plymouth/themes/spinner/` which ships with the `plymouth` package.

## License

MIT — see individual asset subdirectories for third-party licenses (candy-icons: GPL, ChromeOS-dark: GPL).

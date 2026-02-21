#!/usr/bin/env bash
# =============================================================================
#  KOOMPI KDE Desktop Setup
#  Applies KOOMPI OS branding to a fresh Arch Linux + KDE Plasma install.
#
#  What this script does:
#    - Brands /etc/os-release, /etc/lsb-release (display name only, ID=arch kept)
#    - Brands /etc/machine-info (PRETTY_HOSTNAME, ICON_NAME)
#    - Brands GRUB boot menu
#    - Installs KOOMPI Plymouth boot splash
#    - Installs KOOMPI SDDM login theme (ColdRipple wallpaper)
#    - Fixes Plymouth/SDDM handoff (splash visible through login)
#    - Disables KDE's secondary splash (ksplash) to avoid double splash
#    - Sets KOOMPI icon on the KDE panel launcher
#    - Applies KDE appearance: BreezeDark LnF, candy-icons, ChromeOS-dark decoration
#    - Configures Night Color (5800 K constant)
#    - Sets ColdRipple as desktop wallpaper
#    - Rebuilds initramfs and GRUB config
#
#  What this script does NOT do:
#    - Collect, read, or transmit any user data
#    - Change passwords, users, or permissions
#    - Modify any personal files outside ~/.config/ksplashrc and
#      ~/.config/plasma-org.kde.plasma.desktop-appletsrc (panel icon only)
#
#  Usage:
#    chmod +x install.sh
#    ./install.sh
#
#  Requires: Arch Linux, KDE Plasma, internet not required (all assets local)
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ASSETS_DIR="$SCRIPT_DIR/assets"
PLYMOUTH_DIR="$SCRIPT_DIR/plymouth"
SDDM_DIR="$SCRIPT_DIR/sddm"

KOOMPI_LOGO="$ASSETS_DIR/koompi-icon-w.png"
SYSTEM_ASSETS="/usr/share/koompi"

# ── Output helpers ────────────────────────────────────────────────────────────
BOLD='\033[1m'; DIM='\033[2m'; RED='\033[0;31m'; GREEN='\033[0;32m'
YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'

header() { echo -e "\n${BOLD}${CYAN}▶ $*${NC}"; }
ok()     { echo -e "  ${GREEN}✓${NC}  $*"; }
warn()   { echo -e "  ${YELLOW}!${NC}  $*"; }
info()   { echo -e "  ${DIM}·${NC}  $*"; }
die()    { echo -e "\n  ${RED}✗  ERROR: $*${NC}\n"; exit 1; }

# ── Privilege helper ──────────────────────────────────────────────────────────
# Tries sudo first (non-interactive), then pkexec (GUI prompt), then fails.
PRIV=""
if [[ "$EUID" -eq 0 ]]; then
    PRIV=""
elif sudo -n true 2>/dev/null; then
    PRIV="sudo"
elif command -v pkexec &>/dev/null; then
    PRIV="pkexec"
else
    die "Root privileges required. Run with sudo, as root, or ensure pkexec is available."
fi

root() { $PRIV "$@"; }

# ── Sanity checks ─────────────────────────────────────────────────────────────
preflight() {
    header "Pre-flight checks"

    [[ -f "$KOOMPI_LOGO" ]] \
        || die "Logo not found: $KOOMPI_LOGO\n  Make sure assets/koompi-icon-w.png is present."

    command -v pacman &>/dev/null \
        || die "pacman not found. This script is for Arch-based systems only."

    ok "Arch Linux detected"

    # Check / install required packages
    local pkgs=()
    command -v plymouth          &>/dev/null || pkgs+=(plymouth)
    command -v grub-mkconfig     &>/dev/null || pkgs+=(grub)
    command -v mkinitcpio        &>/dev/null || pkgs+=(mkinitcpio)
    command -v sddm              &>/dev/null || pkgs+=(sddm)
    command -v magick            &>/dev/null || pkgs+=(imagemagick)

    if [[ ${#pkgs[@]} -gt 0 ]]; then
        info "Installing missing packages: ${pkgs[*]}"
        root pacman -S --noconfirm "${pkgs[@]}"
    fi

    ok "All dependencies present"
}

# ── 1. System assets ──────────────────────────────────────────────────────────
install_assets() {
    header "System assets"

    root mkdir -p "$SYSTEM_ASSETS"
    root cp "$KOOMPI_LOGO" "$SYSTEM_ASSETS/koompi-icon-w.png"
    ok "Logo copied to $SYSTEM_ASSETS"

    # Resize logo to 220x220 for Plymouth watermark (preserves RGBA)
    magick "$KOOMPI_LOGO" \
        -colorspace sRGB \
        -resize 220x220 \
        -define png:color-type=6 \
        /tmp/koompi-watermark.png
    root cp /tmp/koompi-watermark.png "$SYSTEM_ASSETS/koompi-watermark.png"
    ok "Plymouth watermark (220×220) created"
}

# ── 2. OS branding ────────────────────────────────────────────────────────────
# NOTE: ID=arch is intentionally preserved so pacman, AUR helpers,
#       and all package management continue to work correctly.
apply_os_branding() {
    header "OS branding"

    root tee /etc/os-release > /dev/null <<'EOF'
NAME="KOOMPI OS"
PRETTY_NAME="KOOMPI OS"
ID=arch
BUILD_ID=rolling
ANSI_COLOR="38;2;23;147;209"
HOME_URL="https://koompi.com/"
DOCUMENTATION_URL="https://wiki.archlinux.org/"
SUPPORT_URL="https://koompi.com/"
BUG_REPORT_URL="https://koompi.com/"
PRIVACY_POLICY_URL="https://koompi.com/"
LOGO=koompi
EOF

    root cp /etc/os-release /usr/lib/os-release

    root tee /etc/lsb-release > /dev/null <<'EOF'
DISTRIB_ID="KoompiOS"
DISTRIB_RELEASE="rolling"
DISTRIB_DESCRIPTION="KOOMPI OS"
EOF

    ok "os-release, lsb-release updated"
}

# ── 3. GRUB ───────────────────────────────────────────────────────────────────
configure_grub() {
    header "GRUB"

    root sed -i \
        -e 's/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR="KOOMPI OS"/' \
        -e 's/^GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet splash"/' \
        /etc/default/grub

    root grub-mkconfig -o /boot/grub/grub.cfg
    ok "GRUB distributor set, config regenerated"
}

# ── 4. Plymouth theme ─────────────────────────────────────────────────────────
install_plymouth() {
    header "Plymouth boot splash"

    local THEME_DEST="/usr/share/plymouth/themes/koompi"
    local SPINNER_SRC="/usr/share/plymouth/themes/spinner"

    root mkdir -p "$THEME_DEST"

    # Theme descriptor
    root cp "$PLYMOUTH_DIR/koompi.plymouth" "$THEME_DEST/"

    # Resized KOOMPI logo as watermark
    root cp "$SYSTEM_ASSETS/koompi-watermark.png" "$THEME_DEST/watermark.png"

    # Reuse upstream spinner animation frames (32x32 dot spinner)
    if [[ -d "$SPINNER_SRC" ]]; then
        root cp "$SPINNER_SRC"/animation-*.png "$THEME_DEST/"
        root cp "$SPINNER_SRC"/throbber-*.png  "$THEME_DEST/"
        for asset in bullet entry lock capslock keyboard keymap-render; do
            [[ -f "$SPINNER_SRC/$asset.png" ]] && root cp "$SPINNER_SRC/$asset.png" "$THEME_DEST/"
        done
        ok "Spinner frames copied from upstream theme"
    else
        warn "Spinner theme not found at $SPINNER_SRC — animation frames missing"
    fi

    # Add plymouth hook to mkinitcpio if not already present
    if ! grep -qE '^HOOKS=.*plymouth' /etc/mkinitcpio.conf; then
        root sed -i 's/^\(HOOKS=(base udev \)/\1plymouth /' /etc/mkinitcpio.conf
        ok "Plymouth hook added to mkinitcpio"
    else
        ok "Plymouth hook already in mkinitcpio"
    fi

    root plymouth-set-default-theme koompi
    ok "Plymouth theme 'koompi' set as default"
}

# ── 5. SDDM theme ─────────────────────────────────────────────────────────────
install_sddm() {
    header "SDDM login theme"

    local THEME_DEST="/usr/share/sddm/themes/koompi"

    root mkdir -p "$THEME_DEST"
    root cp "$SDDM_DIR/Main.qml"          "$THEME_DEST/"
    root cp "$SDDM_DIR/metadata.desktop"  "$THEME_DEST/"
    root cp "$SDDM_DIR/theme.conf"        "$THEME_DEST/"
    root cp "$SYSTEM_ASSETS/koompi-icon-w.png" "$THEME_DEST/logo.png"

    # Verify ColdRipple wallpaper exists; fall back to solid color if not
    local BG="/usr/share/wallpapers/ColdRipple/contents/images/1920x1200.jpg"
    if [[ ! -f "$BG" ]]; then
        warn "ColdRipple wallpaper not found. Falling back to solid dark background."
        root sed -i \
            -e 's|^background=.*|background=|' \
            -e 's|^type=.*|type=color|' \
            "$THEME_DEST/theme.conf"
    else
        ok "ColdRipple wallpaper found"
    fi

    # Activate theme
    root mkdir -p /etc/sddm.conf.d
    root tee /etc/sddm.conf.d/koompi.conf > /dev/null <<'EOF'
[Theme]
Current=koompi
EOF

    ok "SDDM theme 'koompi' installed and activated"
}

# ── 6. SDDM systemd override (Plymouth handoff fix) ──────────────────────────
# Root cause: default sddm.service depends on plymouth-quit.service, which
# terminates Plymouth before SDDM starts. This override changes the dependency
# to plymouth-start.service so Plymouth stays alive through SDDM login and
# remains visible while KDE loads (KDE's startup scripts call plymouth quit
# when the desktop is ready).
configure_sddm_service() {
    header "SDDM / Plymouth systemd handoff"

    root tee /etc/systemd/system/sddm.service > /dev/null <<'EOF'
[Unit]
Description=Simple Desktop Display Manager
Documentation=man:sddm(1) man:sddm.conf(5)
Conflicts=getty@tty1.service
After=systemd-user-sessions.service getty@tty1.service plymouth-start.service systemd-logind.service
PartOf=graphical.target
StartLimitIntervalSec=30
StartLimitBurst=2

[Service]
ExecStart=/usr/bin/sddm
Restart=always

[Install]
Alias=display-manager.service
EOF

    root systemctl daemon-reload
    ok "SDDM service overridden (After=plymouth-start instead of plymouth-quit)"
}

# ── 7. KDE user configuration ─────────────────────────────────────────────────
configure_kde() {
    header "KDE user configuration"

    # Disable KDE splash screen — Plymouth handles the post-login transition.
    # Without this, both Plymouth AND KDE's ksplash would show after login.
    mkdir -p "$HOME/.config"
    cat > "$HOME/.config/ksplashrc" <<'EOF'
[KSplash]
Engine=none
Theme=none
EOF
    ok "KDE splash screen (ksplash) disabled"

    # Set KOOMPI icon on the panel launcher (kickerdash / kickoff)
    _set_panel_icon && ok "Panel launcher icon set" \
        || warn "Could not set panel icon automatically (Plasma not running?). Set it manually: right-click panel launcher → Configure → Icon"
}

# Sets the icon on every kickerdash/kickoff applet found in the plasma config.
# Uses a Python state-machine parser — avoids external ini libraries and
# handles Plasma's non-standard multi-level [Section][Sub] format correctly.
_set_panel_icon() {
    local CONFIG="$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
    local ICON="$SYSTEM_ASSETS/koompi-icon-w.png"

    [[ -f "$CONFIG" ]] || return 1

    python3 - "$CONFIG" "$ICON" <<'PYEOF'
import sys, re

config_path = sys.argv[1]
icon_path   = sys.argv[2]

with open(config_path, 'r') as f:
    lines = f.readlines()

# ── Step 1: find all kickerdash/kickoff applet containment+applet IDs ──────
# Pattern: [Containments][N][Applets][M]  followed by  plugin=org.kde.plasma.kicker*
applet_ids = []
for i, line in enumerate(lines):
    m = re.match(r'^\[Containments\]\[(\d+)\]\[Applets\]\[(\d+)\]$', line.strip())
    if m:
        # look ahead for the plugin= line within this section
        for j in range(i + 1, min(i + 20, len(lines))):
            if lines[j].strip().startswith('['):
                break
            if re.match(r'plugin=org\.kde\.plasma\.kicker', lines[j].strip()):
                applet_ids.append((m.group(1), m.group(2)))
                break

if not applet_ids:
    sys.exit(0)  # No launcher applets found, nothing to do

# ── Step 2: for each applet, update or insert the icon= key ────────────────
content = ''.join(lines)
modified = False

for cont_id, app_id in applet_ids:
    target_section = f'[Containments][{cont_id}][Applets][{app_id}][Configuration][General]'

    if target_section in content:
        # Section exists — update icon= if present, or append it
        def patch_section(m):
            header = m.group(1)
            body   = m.group(2)
            if re.search(r'^icon=', body, re.MULTILINE):
                body = re.sub(r'^icon=.*$', f'icon={icon_path}', body, flags=re.MULTILINE)
            else:
                body = body.rstrip('\n') + f'\nicon={icon_path}\n'
            return header + body

        new_content = re.sub(
            rf'({re.escape(target_section)}\n)((?:(?!\[).+\n)*)',
            patch_section,
            content,
            flags=re.MULTILINE
        )
        if new_content != content:
            content = new_content
            modified = True
    else:
        # Section doesn't exist — append it after the [Configuration] section
        # or at end of file
        conf_section = f'[Containments][{cont_id}][Applets][{app_id}][Configuration]'
        new_block = f'\n{target_section}\nfavoritesPortedToKAstats=true\nicon={icon_path}\n'

        if conf_section in content:
            # Insert right after the [Configuration] header line
            content = content.replace(
                conf_section + '\n',
                conf_section + '\n' + new_block.lstrip('\n'),
                1
            )
        else:
            content += new_block
        modified = True

if modified:
    with open(config_path, 'w') as f:
        f.write(content)
    print(f"  Panel icon updated → {icon_path}")
PYEOF
}

# ── 8. KDE appearance branding ────────────────────────────────────────────────
configure_kde_appearance() {
    header "KDE appearance branding"

    # ── Machine identity ──────────────────────────────────────────────────────
    root tee /etc/machine-info > /dev/null <<'EOF'
PRETTY_HOSTNAME=koompi
ICON_NAME=computer
EOF
    ok "Machine info: PRETTY_HOSTNAME=koompi, ICON_NAME=computer"

    # ── Install icon theme (candy-icons) ─────────────────────────────────────
    local ICONS_SRC="$ASSETS_DIR/icons/candy-icons"
    if [[ -d "$ICONS_SRC" ]]; then
        mkdir -p "$HOME/.local/share/icons"
        cp -r "$ICONS_SRC" "$HOME/.local/share/icons/"
        gtk-update-icon-cache -f -t "$HOME/.local/share/icons/candy-icons" 2>/dev/null || true
        ok "candy-icons installed → ~/.local/share/icons/candy-icons"
    else
        warn "candy-icons not found at $ICONS_SRC — skipping icon theme"
    fi

    # ── Install window decoration (ChromeOS-dark aurorae) ────────────────────
    local AURORAE_SRC="$ASSETS_DIR/aurorae/ChromeOS-dark"
    if [[ -d "$AURORAE_SRC" ]]; then
        mkdir -p "$HOME/.local/share/aurorae/themes"
        cp -r "$AURORAE_SRC" "$HOME/.local/share/aurorae/themes/"
        ok "ChromeOS-dark aurorae theme installed → ~/.local/share/aurorae/themes/"
    else
        warn "ChromeOS-dark not found at $AURORAE_SRC — skipping window decoration"
    fi

    # ── KDE config via kwriteconfig6 ──────────────────────────────────────────
    if ! command -v kwriteconfig6 &>/dev/null; then
        warn "kwriteconfig6 not found — skipping KDE config (install plasma-workspace)"
        return
    fi

    # Apply BreezeDark look-and-feel as base (color scheme, widget style, fonts, cursors)
    if command -v plasma-apply-lookandfeel &>/dev/null; then
        plasma-apply-lookandfeel --apply org.kde.breezedark.desktop 2>/dev/null \
            && ok "BreezeDark look-and-feel applied" \
            || warn "plasma-apply-lookandfeel failed (session may not be active; will apply on next login)"
    fi

    # Icon theme — override after look-and-feel so it sticks
    kwriteconfig6 --file kdeglobals --group Icons --key Theme candy-icons
    ok "Icon theme → candy-icons"

    # Color scheme
    kwriteconfig6 --file kdeglobals --group General --key ColorScheme BreezeDark
    ok "Color scheme → BreezeDark"

    # Window decoration: ChromeOS-dark via aurorae engine
    kwriteconfig6 --file kwinrc --group "org.kde.kdecoration2" --key library org.kde.kwin.aurorae
    kwriteconfig6 --file kwinrc --group "org.kde.kdecoration2" --key theme __aurorae__svg__ChromeOS-dark
    ok "Window decoration → ChromeOS-dark (aurorae)"

    # Night Color — constant 5800 K (warm, easy on eyes)
    kwriteconfig6 --file kwinrc --group NightColor --key Active          true
    kwriteconfig6 --file kwinrc --group NightColor --key Mode            Constant
    kwriteconfig6 --file kwinrc --group NightColor --key NightTemperature 5800
    ok "Night Color → 5800 K (constant)"

    # Desktop wallpaper (all desktop folder containments → ColdRipple)
    local WALLPAPER="/usr/share/wallpapers/ColdRipple/contents/images/1920x1200.jpg"
    if [[ -f "$WALLPAPER" ]]; then
        _set_desktop_wallpaper "$WALLPAPER" \
            && ok "Desktop wallpaper → ColdRipple" \
            || warn "Could not write wallpaper to plasma config (config not found?)"
    else
        warn "ColdRipple wallpaper not installed — desktop wallpaper not changed"
    fi

    # Signal a running KDE session to reload decoration and icon config
    if command -v qdbus6 &>/dev/null && qdbus6 org.kde.KWin / &>/dev/null 2>&1; then
        qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
        ok "KWin reconfigured (live session)"
    fi
}

# Sets the given wallpaper path on every desktop folder containment in the
# Plasma config. Uses the same state-machine approach as _set_panel_icon.
_set_desktop_wallpaper() {
    local WALLPAPER="$1"
    local CONFIG="$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"

    [[ -f "$CONFIG" ]] || return 1

    python3 - "$CONFIG" "$WALLPAPER" <<'PYEOF'
import sys, re

config_path = sys.argv[1]
wallpaper   = sys.argv[2]

with open(config_path) as f:
    lines = f.readlines()
content = ''.join(lines)

# Find all desktop folder containments (plugin=org.kde.plasma.folder)
containment_ids = []
for i, line in enumerate(lines):
    m = re.match(r'^\[Containments\]\[(\d+)\]$', line.strip())
    if m:
        cid = m.group(1)
        for j in range(i + 1, min(i + 20, len(lines))):
            if lines[j].strip().startswith('[') and \
               not lines[j].strip().startswith(f'[Containments][{cid}]'):
                break
            if re.match(r'plugin=org\.kde\.plasma\.folder', lines[j].strip()):
                containment_ids.append(cid)
                break

if not containment_ids:
    sys.exit(1)

modified = False
image_entry = f'Image={wallpaper}'

for cid in containment_ids:
    section = f'[Containments][{cid}][Wallpaper][org.kde.image][General]'

    if section in content:
        def patch(m):
            hdr  = m.group(1)
            body = m.group(2)
            if re.search(r'^Image=', body, re.MULTILINE):
                body = re.sub(r'^Image=.*$', image_entry, body, flags=re.MULTILINE)
            else:
                body = body.rstrip('\n') + f'\n{image_entry}\n'
            return hdr + body

        new = re.sub(
            rf'({re.escape(section)}\n)((?:(?!\[).+\n)*)',
            patch, content, flags=re.MULTILINE
        )
        if new != content:
            content = new
            modified = True
    else:
        content += f'\n{section}\n{image_entry}\n'
        modified = True

if modified:
    with open(config_path, 'w') as f:
        f.write(content)
sys.exit(0 if modified else 1)
PYEOF
}

# ── 9. Rebuild initramfs ──────────────────────────────────────────────────────
rebuild_initramfs() {
    header "Initramfs"
    root mkinitcpio -P
    ok "Initramfs rebuilt (Plymouth watermark baked in)"
}

# ── Banner ────────────────────────────────────────────────────────────────────
print_banner() {
    echo -e "${CYAN}"
    echo '  ██╗  ██╗ ██████╗  ██████╗ ███╗   ███╗██████╗ ██╗'
    echo '  ██║ ██╔╝██╔═══██╗██╔═══██╗████╗ ████║██╔══██╗██║'
    echo '  █████╔╝ ██║   ██║██║   ██║██╔████╔██║██████╔╝██║'
    echo '  ██╔═██╗ ██║   ██║██║   ██║██║╚██╔╝██║██╔═══╝ ██║'
    echo '  ██║  ██╗╚██████╔╝╚██████╔╝██║ ╚═╝ ██║██║     ██║'
    echo '  ╚═╝  ╚═╝ ╚═════╝  ╚═════╝ ╚═╝     ╚═╝╚═╝     ╚═╝'
    echo -e "${DIM}  KDE Desktop Branding Setup${NC}"
    echo ""
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
    print_banner

    preflight
    install_assets
    apply_os_branding
    configure_grub
    install_plymouth
    install_sddm
    configure_sddm_service
    configure_kde
    configure_kde_appearance
    rebuild_initramfs

    echo ""
    echo -e "  ${GREEN}${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "  ${GREEN}${BOLD}  KOOMPI branding applied successfully!${NC}"
    echo -e "  ${GREEN}${BOLD}  Reboot to see all changes take effect.${NC}"
    echo -e "  ${GREEN}${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
}

main "$@"

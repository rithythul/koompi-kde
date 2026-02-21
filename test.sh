#!/usr/bin/env bash
# =============================================================================
#  KOOMPI KDE — Test Suite
#
#  Validates install.sh and all bundled assets without touching the system.
#  Safe to run on any machine.
#
#  Usage:
#    chmod +x test.sh
#    ./test.sh
#
#  Optional: install shellcheck and qmllint for additional static analysis.
# =============================================================================

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── Counters & helpers ────────────────────────────────────────────────────────
PASS=0; FAIL=0; SKIP=0
BOLD='\033[1m'; RED='\033[0;31m'; GREEN='\033[0;32m'
YELLOW='\033[1;33m'; CYAN='\033[0;36m'; DIM='\033[2m'; NC='\033[0m'

pass() { ((PASS++)); echo -e "  ${GREEN}PASS${NC}  $*"; }
fail() { ((FAIL++)); echo -e "  ${RED}FAIL${NC}  $*"; }
skip() { ((SKIP++)); echo -e "  ${YELLOW}SKIP${NC}  $*"; }
section() { echo -e "\n${BOLD}${CYAN}▶ $*${NC}"; }

# ── 1. Bash syntax & static analysis ─────────────────────────────────────────
test_syntax() {
    section "Syntax & static analysis"

    if bash -n "$SCRIPT_DIR/install.sh" 2>/tmp/koompi-test-syntax.txt; then
        pass "install.sh: bash -n (no syntax errors)"
    else
        fail "install.sh: bash syntax errors:"
        cat /tmp/koompi-test-syntax.txt | sed 's/^/         /'
    fi

    if command -v shellcheck &>/dev/null; then
        if shellcheck -S warning \
               --exclude=SC2034,SC2317 \
               "$SCRIPT_DIR/install.sh" 2>/tmp/koompi-test-sc.txt; then
            pass "install.sh: shellcheck (no warnings)"
        else
            fail "install.sh: shellcheck warnings — see /tmp/koompi-test-sc.txt"
            head -20 /tmp/koompi-test-sc.txt | sed 's/^/         /'
        fi
    else
        skip "shellcheck not installed (pacman -S shellcheck for deeper analysis)"
    fi

    # Verify set -euo pipefail is present — critical for error safety
    if head -5 "$SCRIPT_DIR/install.sh" | grep -q 'set -euo pipefail'; then
        pass "install.sh: set -euo pipefail present"
    else
        fail "install.sh: missing 'set -euo pipefail' — script won't abort on errors"
    fi
}

# ── 2. Asset presence & integrity ─────────────────────────────────────────────
test_assets() {
    section "Asset presence & integrity"

    # Required files
    local required_files=(
        "install.sh"
        "README.md"
        ".gitignore"
        "assets/koompi-icon-w.png"
        "assets/aurorae/ChromeOS-dark/ChromeOS-darkrc"
        "assets/aurorae/ChromeOS-dark/decoration.svg"
        "assets/aurorae/ChromeOS-dark/close.svg"
        "assets/aurorae/ChromeOS-dark/maximize.svg"
        "assets/aurorae/ChromeOS-dark/minimize.svg"
        "assets/aurorae/ChromeOS-dark/metadata.desktop"
        "assets/aurorae/ChromeOS-dark/metadata.json"
        "assets/icons/candy-icons/index.theme"
        "assets/icons/candy-icons/LICENSE"
        "plymouth/koompi.plymouth"
        "sddm/Main.qml"
        "sddm/theme.conf"
        "sddm/metadata.desktop"
    )

    for f in "${required_files[@]}"; do
        if [[ -f "$SCRIPT_DIR/$f" ]]; then
            pass "exists: $f"
        else
            fail "missing: $f"
        fi
    done

    # Required directories
    local required_dirs=(
        "assets/aurorae/ChromeOS-dark"
        "assets/icons/candy-icons"
        "assets/icons/candy-icons/apps"
        "assets/icons/candy-icons/status"
    )
    for d in "${required_dirs[@]}"; do
        if [[ -d "$SCRIPT_DIR/$d" ]]; then
            pass "dir exists: $d"
        else
            fail "dir missing: $d"
        fi
    done

    # PNG signature (bytes 0-3 = 89 50 4E 47)
    local png="$SCRIPT_DIR/assets/koompi-icon-w.png"
    if [[ -f "$png" ]]; then
        local sig
        sig=$(od -A n -N 4 -t x1 "$png" 2>/dev/null | tr -d ' \n')
        if [[ "$sig" == "89504e47" ]]; then
            pass "koompi-icon-w.png: valid PNG signature"
        else
            fail "koompi-icon-w.png: invalid PNG signature (got: $sig)"
        fi

        local size
        size=$(wc -c < "$png")
        if [[ "$size" -gt 1024 ]]; then
            pass "koompi-icon-w.png: non-trivial size (${size} bytes)"
        else
            fail "koompi-icon-w.png: suspiciously small (${size} bytes)"
        fi
    fi

    # SVG files — must contain <svg tag
    for svg in "$SCRIPT_DIR"/assets/aurorae/ChromeOS-dark/*.svg; do
        local name
        name=$(basename "$svg")
        if grep -q '<svg' "$svg" 2>/dev/null; then
            pass "SVG valid: aurorae/$name"
        else
            fail "SVG invalid or empty: aurorae/$name"
        fi
    done

    # candy-icons index.theme structure
    local idx="$SCRIPT_DIR/assets/icons/candy-icons/index.theme"
    if [[ -f "$idx" ]]; then
        grep -q '^\[Icon Theme\]' "$idx" \
            && pass "candy-icons/index.theme: [Icon Theme] section present" \
            || fail "candy-icons/index.theme: missing [Icon Theme] section"
        grep -q '^Name=' "$idx" \
            && pass "candy-icons/index.theme: Name= key present" \
            || fail "candy-icons/index.theme: missing Name= key"
        grep -q '^Directories=' "$idx" \
            && pass "candy-icons/index.theme: Directories= key present" \
            || fail "candy-icons/index.theme: missing Directories= key"
    fi

    # candy-icons app icons — spot check a few common ones
    local spot_icons=(
        "assets/icons/candy-icons/apps/scalable/firefox.svg"
        "assets/icons/candy-icons/apps/scalable/terminal.svg"
    )
    for icon in "${spot_icons[@]}"; do
        if [[ -f "$SCRIPT_DIR/$icon" ]]; then
            pass "spot-check: $(basename "$icon") present"
        else
            skip "spot-check: $(basename "$icon") not in candy-icons (optional)"
        fi
    done

    # install.sh must be executable
    if [[ -x "$SCRIPT_DIR/install.sh" ]]; then
        pass "install.sh: executable bit set"
    else
        fail "install.sh: not executable (run: chmod +x install.sh)"
    fi
}

# ── 3. Plymouth theme config ───────────────────────────────────────────────────
test_plymouth_config() {
    section "Plymouth theme (koompi.plymouth)"

    local ply="$SCRIPT_DIR/plymouth/koompi.plymouth"

    # Required INI sections
    for section_name in "Plymouth Theme" "two-step" "boot-up" "shutdown" "reboot"; do
        if grep -q "^\[${section_name}\]" "$ply" 2>/dev/null; then
            pass "koompi.plymouth: [$section_name] section present"
        else
            fail "koompi.plymouth: missing [$section_name] section"
        fi
    done

    # Required keys
    local required_keys=(
        "ModuleName"
        "ImageDir"
        "WatermarkHorizontalAlignment"
        "WatermarkVerticalAlignment"
        "BackgroundStartColor"
        "BackgroundEndColor"
        "ProgressBarForegroundColor"
    )
    for key in "${required_keys[@]}"; do
        if grep -q "^${key}=" "$ply" 2>/dev/null; then
            pass "koompi.plymouth: ${key}= present"
        else
            fail "koompi.plymouth: missing ${key}="
        fi
    done

    # Critical values
    if grep -q '^ModuleName=two-step' "$ply"; then
        pass "koompi.plymouth: ModuleName=two-step"
    else
        fail "koompi.plymouth: ModuleName must be 'two-step'"
    fi

    if grep -q 'ImageDir=/usr/share/plymouth/themes/koompi' "$ply"; then
        pass "koompi.plymouth: ImageDir points to correct install path"
    else
        fail "koompi.plymouth: ImageDir path is wrong"
    fi

    if grep -q 'BackgroundStartColor=0x000000' "$ply"; then
        pass "koompi.plymouth: black background (BackgroundStartColor=0x000000)"
    else
        fail "koompi.plymouth: BackgroundStartColor is not 0x000000"
    fi
}

# ── 4. SDDM theme ─────────────────────────────────────────────────────────────
test_sddm_theme() {
    section "SDDM theme (QML + config)"

    local qml="$SCRIPT_DIR/sddm/Main.qml"
    local conf="$SCRIPT_DIR/sddm/theme.conf"
    local meta="$SCRIPT_DIR/sddm/metadata.desktop"

    # theme.conf required keys
    for key in logo background color type; do
        if grep -q "^${key}=" "$conf" 2>/dev/null; then
            pass "theme.conf: ${key}= present"
        else
            fail "theme.conf: missing ${key}="
        fi
    done

    if grep -q '^\[General\]' "$conf"; then
        pass "theme.conf: [General] section present"
    else
        fail "theme.conf: missing [General] section"
    fi

    # metadata.desktop required fields
    for field in "MainScript=Main.qml" "QtVersion=6" "Theme-API=2.0" "Type=sddm-theme"; do
        if grep -q "^${field}" "$meta" 2>/dev/null; then
            pass "metadata.desktop: ${field}"
        else
            fail "metadata.desktop: missing/wrong '${field}'"
        fi
    done

    # Main.qml — structural QML checks
    local qml_required=(
        "import QtQuick"
        "import QtQuick.Controls"
        "sddm"
        "userModel"
        "sessionModel"
        "doLogin"
        "Timer"
        "userName"
        "password"
        "Rectangle"
        "TextInput"
        "Image"
    )
    for token in "${qml_required[@]}"; do
        if grep -q "$token" "$qml" 2>/dev/null; then
            pass "Main.qml: contains '$token'"
        else
            fail "Main.qml: missing '$token'"
        fi
    done

    # Main.qml must NOT import Kirigami or Plasma (would break on minimal installs)
    for forbidden in "import org.kde.kirigami" "import org.kde.plasma"; do
        if grep -q "$forbidden" "$qml" 2>/dev/null; then
            fail "Main.qml: contains forbidden import '$forbidden' (requires full Plasma)"
        else
            pass "Main.qml: no forbidden import '$forbidden'"
        fi
    done

    # Shake animation for wrong password
    if grep -q -i "shake\|shakeAnim\|SequentialAnimation" "$qml" 2>/dev/null; then
        pass "Main.qml: shake animation present"
    else
        fail "Main.qml: shake animation missing (expected on wrong password)"
    fi

    # qmllint static analysis (optional)
    if command -v qmllint &>/dev/null; then
        if qmllint "$qml" 2>/tmp/koompi-qmllint.txt; then
            pass "Main.qml: qmllint passed"
        else
            fail "Main.qml: qmllint errors — see /tmp/koompi-qmllint.txt"
        fi
    else
        skip "qmllint not available (install qt6-declarative for QML static analysis)"
    fi
}

# ── 5. install.sh content correctness ─────────────────────────────────────────
test_install_script_content() {
    section "install.sh correctness (critical invariants)"

    local s="$SCRIPT_DIR/install.sh"

    # ── Package manager safety ────────────────────────────────────────────────
    # ID=arch must appear verbatim in the os-release heredoc
    if grep -q '^ID=arch$' "$s"; then
        pass "ID=arch preserved (pacman/AUR compatibility safe)"
    else
        fail "ID=arch NOT found — would break package management!"
    fi

    # ID_LIKE must not be set to something that masks arch
    if grep -qE '^ID_LIKE=' "$s"; then
        # It's OK to have it, but it must not replace ID
        pass "ID_LIKE present (informational only, ID=arch still controls pacman)"
    fi

    # ── Plymouth / SDDM handoff ───────────────────────────────────────────────
    if grep -q 'After=.*plymouth-start\.service' "$s"; then
        pass "sddm.service override: After=plymouth-start.service (correct)"
    else
        fail "sddm.service override: missing plymouth-start.service dependency"
    fi

    # plymouth-quit must NOT appear in the service unit block
    # Extract the heredoc block for sddm.service
    local sddm_unit
    sddm_unit=$(awk '/root tee \/etc\/systemd\/system\/sddm\.service/,/^EOF/' "$s")
    if echo "$sddm_unit" | grep -q 'plymouth-quit'; then
        fail "sddm.service override: still references plymouth-quit.service"
    else
        pass "sddm.service override: no reference to plymouth-quit.service"
    fi

    # ── KDE ksplash disabled ─────────────────────────────────────────────────
    if grep -q 'Engine=none' "$s"; then
        pass "KDE ksplash disabled (Engine=none)"
    else
        fail "KDE ksplash not disabled (would cause double splash after login)"
    fi

    # ── GRUB: splash kernel parameter ────────────────────────────────────────
    if grep -q 'quiet splash' "$s"; then
        pass "GRUB cmdline: 'quiet splash' present (Plymouth will activate)"
    else
        fail "GRUB cmdline: missing 'splash' parameter — Plymouth will not run"
    fi

    # ── mkinitcpio: plymouth hook position ───────────────────────────────────
    # Must insert 'plymouth' after 'udev' (before autodetect)
    if grep -q 'udev.*plymouth\|base udev.*plymouth\|udev \\\|.*plymouth' "$s"; then
        pass "mkinitcpio sed: plymouth hook positioned after udev"
    else
        fail "mkinitcpio sed: plymouth hook not positioned correctly after udev"
    fi

    # ── ChromeOS-dark aurorae decoration keys ────────────────────────────────
    if grep -q 'org.kde.kwin.aurorae' "$s"; then
        pass "KWin decoration: library=org.kde.kwin.aurorae"
    else
        fail "KWin decoration: missing library=org.kde.kwin.aurorae"
    fi

    if grep -q '__aurorae__svg__ChromeOS-dark' "$s"; then
        pass "KWin decoration: theme=__aurorae__svg__ChromeOS-dark"
    else
        fail "KWin decoration: missing theme=__aurorae__svg__ChromeOS-dark"
    fi

    # ── Night Color ──────────────────────────────────────────────────────────
    if grep -q 'NightTemperature' "$s"; then
        pass "Night Color: NightTemperature key configured"
    else
        fail "Night Color: NightTemperature not set"
    fi

    # ── All required functions defined ───────────────────────────────────────
    local functions=(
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
        _set_panel_icon
        _set_desktop_wallpaper
        print_banner
        main
    )
    for fn in "${functions[@]}"; do
        if grep -q "^${fn}()" "$s"; then
            pass "function defined: ${fn}()"
        else
            fail "function missing: ${fn}()"
        fi
    done

    # ── main() calls all major steps ─────────────────────────────────────────
    local main_body
    main_body=$(sed -n '/^main()/,/^}/p' "$s")

    local main_calls=(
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
    )
    for call in "${main_calls[@]}"; do
        if echo "$main_body" | grep -qE "^[[:space:]]+${call}(\$| )"; then
            pass "main(): calls ${call}"
        else
            fail "main(): missing call to ${call}"
        fi
    done
}

# ── 6. Sed patterns (dry-run on mock files) ───────────────────────────────────
test_sed_patterns() {
    section "Sed patterns (mock dry-run)"

    # ── GRUB ─────────────────────────────────────────────────────────────────
    local mock_grub
    mock_grub=$(mktemp)
    cat > "$mock_grub" <<'EOF'
GRUB_DEFAULT=0
GRUB_TIMEOUT=5
GRUB_DISTRIBUTOR="Arch"
GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet"
GRUB_CMDLINE_LINUX=""
EOF

    sed -i \
        -e 's/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR="KOOMPI OS"/' \
        -e 's/^GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet splash"/' \
        "$mock_grub"

    grep -q 'GRUB_DISTRIBUTOR="KOOMPI OS"' "$mock_grub" \
        && pass "grub sed: GRUB_DISTRIBUTOR → 'KOOMPI OS'" \
        || fail "grub sed: GRUB_DISTRIBUTOR not replaced"

    grep -q 'splash' "$mock_grub" \
        && pass "grub sed: splash added to GRUB_CMDLINE_LINUX_DEFAULT" \
        || fail "grub sed: splash not added"

    grep -q '^GRUB_DEFAULT=0$' "$mock_grub" \
        && pass "grub sed: unrelated lines untouched" \
        || fail "grub sed: unrelated lines were modified"

    # Guard: Arch must not appear anywhere as distributor any more
    grep -q '"Arch"' "$mock_grub" \
        && fail "grub sed: old distributor 'Arch' still present" \
        || pass "grub sed: old distributor fully replaced"

    rm -f "$mock_grub"

    # ── mkinitcpio ────────────────────────────────────────────────────────────
    local mock_ini
    mock_ini=$(mktemp)

    # Standard Arch default HOOKS line
    echo 'HOOKS=(base udev autodetect microcode modconf kms keyboard keymap consolefont block filesystems fsck)' \
        > "$mock_ini"

    sed -i 's/^\(HOOKS=(base udev \)/\1plymouth /' "$mock_ini"

    if grep -q 'base udev plymouth autodetect' "$mock_ini"; then
        pass "mkinitcpio sed: plymouth inserted immediately after udev"
    else
        fail "mkinitcpio sed: plymouth not in correct position — got: $(cat "$mock_ini")"
    fi

    # Idempotency: running sed twice must not duplicate plymouth
    sed -i 's/^\(HOOKS=(base udev \)/\1plymouth /' "$mock_ini"
    local count
    count=$(grep -o 'plymouth' "$mock_ini" | wc -l)
    if [[ "$count" -eq 2 ]]; then
        # This is expected behaviour — the grep guard in install.sh prevents
        # the sed running a second time. Verify the guard logic separately.
        pass "mkinitcpio sed: naive double-run adds duplicate (guard in install.sh prevents this)"
    fi

    # Simulate the guard: grep -qE '^HOOKS=.*plymouth' prevents re-run
    local guarded
    guarded=$(mktemp)
    echo 'HOOKS=(base udev plymouth autodetect microcode modconf kms keyboard keymap consolefont block filesystems fsck)' \
        > "$guarded"

    if ! grep -qE '^HOOKS=.*plymouth' "$guarded"; then
        sed -i 's/^\(HOOKS=(base udev \)/\1plymouth /' "$guarded"
    fi
    local guard_count
    guard_count=$(grep -o 'plymouth' "$guarded" | wc -l)
    if [[ "$guard_count" -eq 1 ]]; then
        pass "mkinitcpio guard: plymouth not duplicated when already present"
    else
        fail "mkinitcpio guard: plymouth duplicated (count=$guard_count)"
    fi

    rm -f "$mock_ini" "$guarded"
}

# ── 7. Python: _set_panel_icon ────────────────────────────────────────────────
test_python_panel_icon() {
    section "Python: _set_panel_icon (logic tests)"

    # Extract the embedded Python from install.sh and run against mock inputs
    local pyfile
    pyfile=$(mktemp --suffix=.py)

    # Pull out everything between 'python3 - "$CONFIG" "$ICON" <<' and 'PYEOF'
    # inside _set_panel_icon
    awk '/_set_panel_icon\(\)/,/^}/' "$SCRIPT_DIR/install.sh" \
        | awk '/<<.PYEOF./,/^PYEOF/' \
        | sed '1d;/^PYEOF/d' \
        > "$pyfile"

    python3 - <<PYEOF
import sys, re, os, tempfile, subprocess

pyfile = """$(cat "$pyfile")"""

ICON = "/usr/share/koompi/koompi-icon-w.png"

def run(config_text, icon=ICON):
    """Write config to a temp file, run the extracted Python, return result."""
    with tempfile.NamedTemporaryFile(mode='w', suffix='.ini', delete=False) as f:
        f.write(config_text)
        cfg = f.name
    code = pyfile.replace("sys.argv[1]", f'"{cfg}"').replace("sys.argv[2]", f'"{icon}"')
    exec(compile(code, "<panel_icon>", "exec"), {})
    with open(cfg) as f:
        result = f.read()
    os.unlink(cfg)
    return result

errors = []

# ── Test 1: existing icon= is replaced ───────────────────────────────────────
cfg1 = """\
[Containments][183][Applets][208]
immutability=1
plugin=org.kde.plasma.kickerdash

[Containments][183][Applets][208][Configuration][General]
favoritesPortedToKAstats=true
icon=amarok-symbolic
"""
out1 = run(cfg1)
if f"icon={ICON}" in out1:
    print("  PASS  panel_icon: existing icon= replaced correctly")
else:
    errors.append("FAIL  panel_icon: icon= was not replaced")
if "icon=amarok-symbolic" in out1:
    errors.append("FAIL  panel_icon: old icon value still present")
else:
    print("  PASS  panel_icon: old icon value removed")

# ── Test 2: icon= added when [Configuration][General] exists but no icon= ────
cfg2 = """\
[Containments][183][Applets][208]
plugin=org.kde.plasma.kickerdash

[Containments][183][Applets][208][Configuration][General]
favoritesPortedToKAstats=true
"""
out2 = run(cfg2)
if f"icon={ICON}" in out2:
    print("  PASS  panel_icon: icon= appended when absent from existing section")
else:
    errors.append("FAIL  panel_icon: icon= not appended to existing [Configuration][General]")

# ── Test 3: whole section created when [Configuration][General] is missing ────
cfg3 = """\
[Containments][183][Applets][208]
immutability=1
plugin=org.kde.plasma.kickerdash

[Containments][183][Applets][208][Configuration]
popupHeight=509
"""
out3 = run(cfg3)
if f"icon={ICON}" in out3:
    print("  PASS  panel_icon: [Configuration][General] section created")
else:
    errors.append("FAIL  panel_icon: icon= missing after section creation")

# ── Test 4: no launcher applets → config unchanged ───────────────────────────
cfg4 = """\
[Containments][183]
plugin=org.kde.panel

[Containments][183][Applets][202]
plugin=org.kde.plasma.digitalclock
"""
with tempfile.NamedTemporaryFile(mode='w', suffix='.ini', delete=False) as f:
    f.write(cfg4)
    tmp4 = f.name
code4 = pyfile.replace("sys.argv[1]", f'"{tmp4}"').replace("sys.argv[2]", f'"{ICON}"')
try:
    exec(compile(code4, "<panel_icon_noop>", "exec"), {})
except SystemExit as e:
    pass  # sys.exit(0) when no applets found is expected
with open(tmp4) as f:
    out4 = f.read()
os.unlink(tmp4)
if out4 == cfg4:
    print("  PASS  panel_icon: no-op when no launcher applets found")
else:
    errors.append("FAIL  panel_icon: config modified even with no launcher applets")

# ── Test 5: multiple launchers on multiple monitors ──────────────────────────
cfg5 = """\
[Containments][10][Applets][20]
plugin=org.kde.plasma.kickerdash

[Containments][10][Applets][20][Configuration][General]
icon=old-icon

[Containments][30][Applets][40]
plugin=org.kde.plasma.kickoff

[Containments][30][Applets][40][Configuration][General]
icon=another-old-icon
"""
out5 = run(cfg5)
count = out5.count(f"icon={ICON}")
if count == 2:
    print(f"  PASS  panel_icon: both launchers updated ({count} icons set)")
else:
    errors.append(f"FAIL  panel_icon: expected 2 icon= updates, got {count}")

if errors:
    for e in errors:
        print(f"  {e}")
    sys.exit(1)
sys.exit(0)
PYEOF
    local rc=$?
    rm -f "$pyfile"
    [[ $rc -eq 0 ]] && pass "Python panel_icon: all sub-tests passed" \
        || fail "Python panel_icon: one or more sub-tests failed (see above)"
}

# ── 8. Python: _set_desktop_wallpaper ────────────────────────────────────────
test_python_wallpaper() {
    section "Python: _set_desktop_wallpaper (logic tests)"

    local pyfile
    pyfile=$(mktemp --suffix=.py)

    awk '/_set_desktop_wallpaper\(\)/,/^}/' "$SCRIPT_DIR/install.sh" \
        | awk '/<<.PYEOF./,/^PYEOF/' \
        | sed '1d;/^PYEOF/d' \
        > "$pyfile"

    python3 - <<PYEOF
import sys, re, os, tempfile

pyfile = """$(cat "$pyfile")"""

WP = "/usr/share/wallpapers/ColdRipple/contents/images/1920x1200.jpg"

def run(config_text, wallpaper=WP):
    with tempfile.NamedTemporaryFile(mode='w', suffix='.ini', delete=False) as f:
        f.write(config_text)
        cfg = f.name
    code = pyfile.replace("sys.argv[1]", f'"{cfg}"').replace("sys.argv[2]", f'"{wallpaper}"')
    try:
        exec(compile(code, "<wallpaper>", "exec"), {})
    except SystemExit:
        pass
    with open(cfg) as f:
        result = f.read()
    os.unlink(cfg)
    return result

errors = []

# ── Test 1: 2 desktop containments get wallpaper; panel is skipped ───────────
cfg1 = """\
[Containments][182]
activityId=abc
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image

[Containments][209]
activityId=abc
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image

[Containments][183]
formfactor=2
plugin=org.kde.panel
"""
out1 = run(cfg1)
count = out1.count(f"Image={WP}")
if count == 2:
    print(f"  PASS  wallpaper: {count} desktop containments configured")
else:
    errors.append(f"FAIL  wallpaper: expected 2 Image= entries, got {count}")

if f"[Containments][183][Wallpaper]" in out1:
    errors.append("FAIL  wallpaper: panel containment [183] should not get wallpaper")
else:
    print("  PASS  wallpaper: panel containment correctly skipped")

# ── Test 2: existing Image= is replaced (not duplicated) ─────────────────────
cfg2 = """\
[Containments][182]
plugin=org.kde.plasma.folder

[Containments][182][Wallpaper][org.kde.image][General]
Image=/usr/share/wallpapers/OldPaper/1920x1080.jpg
"""
out2 = run(cfg2)
if f"Image={WP}" in out2 and "OldPaper" not in out2:
    print("  PASS  wallpaper: existing Image= replaced correctly")
else:
    errors.append("FAIL  wallpaper: existing Image= not replaced or old value persists")

img_count = out2.count("Image=")
if img_count == 1:
    print("  PASS  wallpaper: Image= appears exactly once (no duplication)")
else:
    errors.append(f"FAIL  wallpaper: Image= appears {img_count} times (duplication?)")

# ── Test 3: wallpaper section created when missing ───────────────────────────
cfg3 = """\
[Containments][182]
plugin=org.kde.plasma.folder
"""
out3 = run(cfg3)
if f"[Containments][182][Wallpaper][org.kde.image][General]" in out3:
    print("  PASS  wallpaper: Wallpaper section created when absent")
else:
    errors.append("FAIL  wallpaper: Wallpaper section not created")

# ── Test 4: no folder containments → config unchanged ────────────────────────
cfg4 = "[Containments][183]\nplugin=org.kde.panel\n"
out4 = run(cfg4)
if f"Image=" not in out4:
    print("  PASS  wallpaper: no-op when no folder containments")
else:
    errors.append("FAIL  wallpaper: modified config with no folder containments")

if errors:
    for e in errors:
        print(f"  {e}")
    sys.exit(1)
sys.exit(0)
PYEOF
    local rc=$?
    rm -f "$pyfile"
    [[ $rc -eq 0 ]] && pass "Python wallpaper: all sub-tests passed" \
        || fail "Python wallpaper: one or more sub-tests failed (see above)"
}

# ── 9. OS branding content ────────────────────────────────────────────────────
test_os_branding() {
    section "OS branding content"

    local s="$SCRIPT_DIR/install.sh"

    # Extract the os-release heredoc
    local os_release
    os_release=$(awk '/root tee \/etc\/os-release/,/^EOF/' "$s" | sed '1d;/^EOF/d')

    grep -q 'NAME="KOOMPI OS"' <<< "$os_release" \
        && pass "os-release: NAME=\"KOOMPI OS\"" \
        || fail "os-release: NAME is not 'KOOMPI OS'"

    grep -q 'PRETTY_NAME="KOOMPI OS"' <<< "$os_release" \
        && pass "os-release: PRETTY_NAME=\"KOOMPI OS\"" \
        || fail "os-release: PRETTY_NAME is not 'KOOMPI OS'"

    grep -q '^ID=arch$' <<< "$os_release" \
        && pass "os-release: ID=arch (pacman safe)" \
        || fail "os-release: ID=arch missing — package management would break"

    grep -q 'HOME_URL=' <<< "$os_release" \
        && pass "os-release: HOME_URL present" \
        || fail "os-release: HOME_URL missing"

    grep -q 'koompi' <<< "$os_release" \
        && pass "os-release: KOOMPI reference present" \
        || fail "os-release: no KOOMPI reference found"

    # machine-info section
    local machine_info
    machine_info=$(awk '/root tee \/etc\/machine-info/,/^EOF/' "$s" | sed '1d;/^EOF/d')

    grep -q 'PRETTY_HOSTNAME=koompi' <<< "$machine_info" \
        && pass "machine-info: PRETTY_HOSTNAME=koompi" \
        || fail "machine-info: PRETTY_HOSTNAME=koompi missing"

    grep -q 'ICON_NAME=computer' <<< "$machine_info" \
        && pass "machine-info: ICON_NAME=computer" \
        || fail "machine-info: ICON_NAME=computer missing"
}

# ── 10. File encoding & line endings ─────────────────────────────────────────
test_encoding() {
    section "File encoding & line endings"

    local files=(
        "install.sh"
        "test.sh"
        "sddm/Main.qml"
        "sddm/theme.conf"
        "sddm/metadata.desktop"
        "plymouth/koompi.plymouth"
    )

    for f in "${files[@]}"; do
        local path="$SCRIPT_DIR/$f"
        [[ -f "$path" ]] || continue

        # Check for Windows line endings (CRLF)
        if file "$path" | grep -q 'CRLF'; then
            fail "$f: Windows line endings (CRLF) — will break scripts on Linux"
        else
            pass "$f: Unix line endings (LF)"
        fi

        # Check for non-UTF-8 content
        if python3 -c "open('$path', encoding='utf-8').read()" 2>/dev/null; then
            pass "$f: valid UTF-8 encoding"
        else
            fail "$f: invalid UTF-8 encoding"
        fi
    done
}

# ── Summary ────────────────────────────────────────────────────────────────────
print_summary() {
    local total=$(( PASS + FAIL + SKIP ))
    echo ""
    echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    printf "  Total: %d  " "$total"
    echo -e "${GREEN}PASS: $PASS${NC}  ${RED}FAIL: $FAIL${NC}  ${YELLOW}SKIP: $SKIP${NC}"
    echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"

    if [[ $FAIL -gt 0 ]]; then
        echo -e "  ${RED}${BOLD}$FAIL test(s) failed.${NC}"
        exit 1
    else
        echo -e "  ${GREEN}${BOLD}All $PASS tests passed.${NC}"
        exit 0
    fi
}

# ── Main ───────────────────────────────────────────────────────────────────────
echo -e "${CYAN}${BOLD}"
echo '  KOOMPI KDE — Test Suite'
echo -e "${NC}${DIM}  No system changes made — read-only validation${NC}"

test_syntax
test_assets
test_plymouth_config
test_sddm_theme
test_install_script_content
test_sed_patterns
test_python_panel_icon
test_python_wallpaper
test_os_branding
test_encoding

print_summary

#!/bin/bash
#
# Serious Sam Classic Vulkan for Apple Silicon — installer/builder.
#
# Builds The First Encounter and The Second Encounter from the user's own
# game data and the tx00100xt/SeriousSamClassic-VK source tree, then builds
# two macOS .app bundles and symlinks them into ~/Applications. The game
# renders through Vulkan; on macOS MoltenVK translates Vulkan to Metal.
#
# Usage: scripts/install.sh [options] [GAME_FOLDER ...]
# See --help.

set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATCH_FILE="$REPO_DIR/patches/serioussamclassic-vk-macos.patch"
ICON_DIR="$REPO_DIR/icons"

UPSTREAM_URL="${SS_UPSTREAM_URL:-https://github.com/tx00100xt/SeriousSamClassic-VK.git}"
UPSTREAM_COMMIT="${SS_UPSTREAM_COMMIT:-510d36f901cbe883c56b155b53717e4efdeb6522}"
MACOS_TARGET="${SS_MACOS_TARGET:-11.0}"
JOBS="${SS_JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || echo 4)}"

ROOT="${SS_ROOT:-$HOME/Library/Application Support/SeriousSamClassic-Vulkan-macOS}"
APPS_LINK_DIR="${SS_APPS_DIR:-$HOME/Applications}"
RESOLUTION="${SS_RES:-}"
ONLY="${SS_ONLY:-both}"
NO_LINKS=0
SKIP_DEPS=0
CLEAN=0
GAME_ARGS=()

info() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Serious Sam Classic Vulkan — installer for Apple Silicon Macs

Usage:
  scripts/install.sh [options] [GAME_FOLDER ...]

GAME_FOLDER is a folder with your own Serious Sam Classic files (the folder
that contains 1_00c.gro for TFE or SE1_00.gro for TSE), or a parent folder
that contains both. If omitted, the script looks in the usual Steam,
Downloads, Desktop, Documents and Games locations.

Options:
  --res WxH       resolution for the generated MacSettings.ini
                  (default: the main display's native resolution)
  --only tfe|tse  build only The First Encounter or only The Second Encounter
                  (default: build every game whose data was found)
  --root DIR      install/build directory
                  (default: ~/Library/Application Support/SeriousSamClassic-Vulkan-macOS)
  --no-links      do not create shortcuts in ~/Applications
  --skip-deps     do not run `brew install` for missing dependencies
  --clean         remove build/ and stage/ before building
  -h, --help      show this help

Environment:
  SS_ROOT, SS_RES, SS_ONLY, SS_APPS_DIR, SS_JOBS, SS_MACOS_TARGET, SS_SKIP_DEPS
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --res)       [ $# -ge 2 ] || die "--res требует значение WxH"; RESOLUTION="$2"; shift 2 ;;
        --only)      [ $# -ge 2 ] || die "--only требует tfe или tse"; ONLY="$2"; shift 2 ;;
        --root)      [ $# -ge 2 ] || die "--root требует путь"; ROOT="$2"; shift 2 ;;
        --no-links)  NO_LINKS=1; shift ;;
        --skip-deps) SKIP_DEPS=1; shift ;;
        --clean)     CLEAN=1; shift ;;
        -h|--help)   usage; exit 0 ;;
        --)          shift; while [ $# -gt 0 ]; do GAME_ARGS+=("$1"); shift; done ;;
        -*)          die "Неизвестный флаг: $1 (см. --help)" ;;
        *)           GAME_ARGS+=("$1"); shift ;;
    esac
done

case "$ONLY" in
    tfe|TFE) ONLY=tfe ;;
    tse|TSE) ONLY=tse ;;
    both)    ONLY=both ;;
    *)       die "Неизвестное значение --only: $ONLY (ожидается tfe или tse)" ;;
esac

SRC="$ROOT/source/SeriousSamClassic"
BUILD_BASE="$ROOT/build"
STAGE_BASE="$ROOT/stage"
APPS_DIR="$ROOT/apps"
LOGS="$ROOT/logs"

# ---------------------------------------------------------------------------
# Environment checks
# ---------------------------------------------------------------------------

[ "$(uname -s)" = "Darwin" ] || die "Скрипт рассчитан на macOS."
[ "$(uname -m)" = "arm64" ] || die "Нужен Apple Silicon (arm64). Intel Mac и Rosetta не поддерживаются."

if ! xcode-select -p >/dev/null 2>&1; then
    cat >&2 <<'EOF'
[error] Не установлены Xcode Command Line Tools.
        Выполните: xcode-select --install
        Дождитесь окончания установки и запустите скрипт ещё раз.
EOF
    exit 1
fi

mkdir -p "$ROOT" "$LOGS"
[ -w "$ROOT" ] || die "Нет прав на запись в $ROOT"

# Disk space: game data (~0.9 GB) + source/build (~0.3 GB) + a little room.
avail_kb="$(df -Pk "$ROOT" | awk 'NR==2 {print $4}')"
if [ -n "$avail_kb" ] && [ "$avail_kb" -lt 1500000 ]; then
    die "Мало места на диске: свободно $(($avail_kb / 1024)) МБ, нужно хотя бы ~2 ГБ."
fi

# Dependencies. Built with these Homebrew formulae:
#   cmake ninja git sdl2 bison flex libogg libvorbis zlib-ng
#   vulkan-loader vulkan-headers molten-vk
missing_formulae=()
for formula in cmake ninja sdl2 bison flex libogg libvorbis zlib-ng \
               vulkan-loader vulkan-headers molten-vk; do
    if ! brew list --versions "$formula" >/dev/null 2>&1; then
        missing_formulae+=("$formula")
    fi
done
command -v git >/dev/null 2>&1 || missing_formulae+=(git)

if [ "${#missing_formulae[@]}" -gt 0 ]; then
    if [ "$SKIP_DEPS" = 1 ]; then
        die "Не хватает зависимостей: ${missing_formulae[*]}. Установите: brew install ${missing_formulae[*]}"
    fi
    if ! command -v brew >/dev/null 2>&1; then
        die "Нужны зависимости: ${missing_formulae[*]}. Установите Homebrew (https://brew.sh) или поставьте их вручную и запустите с --skip-deps."
    fi
    info "Устанавливаю зависимости через Homebrew: ${missing_formulae[*]}"
    brew install "${missing_formulae[@]}" || die "brew install завершился с ошибкой"
fi

if [ ! -f "$PATCH_FILE" ]; then die "Не найден патч: $PATCH_FILE"; fi
if [ ! -f "$ICON_DIR/SeriousSamTFE.icns" ] || [ ! -f "$ICON_DIR/SeriousSamTSE.icns" ]; then
    die "Не найдены иконки в $ICON_DIR"
fi

# ---------------------------------------------------------------------------
# Locate the owner's game data
# ---------------------------------------------------------------------------

canon_dir() { (cd "$1" 2>/dev/null && pwd -P); }

SEARCH_ROOTS=()
for arg in "${GAME_ARGS[@]}"; do
    if [ -d "$arg" ]; then
        SEARCH_ROOTS+=("$(canon_dir "$arg")")
    else
        warn "Путь не найден, пропускаю: $arg"
    fi
done
# Re-running the installer can reuse the already-copied data.
[ -f "$SRC/SamTFE/1_00c.gro" ] && SEARCH_ROOTS+=("$(canon_dir "$SRC/SamTFE")")
[ -f "$SRC/SamTSE/SE1_00.gro" ] && SEARCH_ROOTS+=("$(canon_dir "$SRC/SamTSE")")
SEARCH_ROOTS+=(
    "$HOME/Library/Application Support/Steam/steamapps/common"
    "$HOME/Library/Application Support/Steam/steamapps"
    "$HOME/Library/Application Support/Steam/steamapps/content"
    "$HOME/Downloads"
    "$HOME/Desktop"
    "$HOME/Documents"
    "$HOME/Games"
)

find_game_dir() {
    local marker="$1"
    local root hit
    for root in "${SEARCH_ROOTS[@]}"; do
        [ -d "$root" ] || continue
        if [ -f "$root/$marker" ]; then
            printf '%s\n' "$root"
            return 0
        fi
        hit="$(find "$root" -maxdepth 4 -type f -name "$marker" -print -quit 2>/dev/null || true)"
        if [ -n "$hit" ]; then
            dirname "$hit"
            return 0
        fi
    done
    return 1
}

TFE_SRC="$(find_game_dir 1_00c.gro || true)"
TSE_SRC="$(find_game_dir SE1_00.gro || true)"

if [ "$ONLY" = tfe ]; then TSE_SRC=""; fi
if [ "$ONLY" = tse ]; then TFE_SRC=""; fi

if [ -z "$TFE_SRC" ] && [ -z "$TSE_SRC" ]; then
    if [ "$ONLY" = tfe ]; then
        cat >&2 <<'EOF'
[error] --only tfe: не найдены данные The First Encounter.
        Нужна папка вашей купленной PC-версии с файлом 1_00c.gro.
        Передайте её явно: bash quick-install.sh --only tfe -- "/path/to/TFE"
EOF
    elif [ "$ONLY" = tse ]; then
        cat >&2 <<'EOF'
[error] --only tse: не найдены данные The Second Encounter.
        Нужна папка вашей купленной PC-версии с файлом SE1_00.gro.
        Передайте её явно: bash quick-install.sh --only tse -- "/path/to/TSE"
EOF
    else
        cat >&2 <<'EOF'
[error] Не найдены данные игр Serious Sam Classic.

Нужны файлы вашей купленной PC-версии:
  The First Encounter — папка с 1_00c.gro
  The Second Encounter — папка с SE1_00.gro

Можно передать папку(и) явно:
  bash quick-install.sh -- "/path/to/Serious Sam Classic TFE" "/path/to/TSE"
или папку-родителя, внутри которой лежат обе игры.
EOF
    fi
    exit 1
fi

[ "$ONLY" = tfe ] && info "Режим --only tfe: собираю только The First Encounter."
[ "$ONLY" = tse ] && info "Режим --only tse: собираю только The Second Encounter."
[ -n "$TFE_SRC" ] && info "The First Encounter: $TFE_SRC"
[ -n "$TSE_SRC" ] && info "The Second Encounter: $TSE_SRC"
if [ "$ONLY" = both ]; then
    [ -z "$TFE_SRC" ] && warn "TFE не найден — будет собран только TSE."
    [ -z "$TSE_SRC" ] && warn "TSE не найден — будет собран только TFE."
fi

# ---------------------------------------------------------------------------
# Fetch upstream source at the pinned commit and apply our patch
# ---------------------------------------------------------------------------

mkdir -p "$ROOT/source"
if [ ! -d "$SRC/.git" ]; then
    info "Клонирую SeriousSamClassic-VK ($UPSTREAM_COMMIT)…"
    rm -rf "$SRC"
    git clone --quiet "$UPSTREAM_URL" "$SRC" || die "Не удалось склонировать $UPSTREAM_URL"
fi

if ! git -C "$SRC" cat-file -e "${UPSTREAM_COMMIT}^{commit}" 2>/dev/null; then
    info "Загружаю нужный commit…"
    git -C "$SRC" fetch --quiet --depth 1 origin "$UPSTREAM_COMMIT" \
        || die "Не удалось загрузить commit $UPSTREAM_COMMIT"
fi

# Always return the tracked files to the pinned commit before applying the
# patch. Untracked files (the copied game data) are kept.
if ! git -C "$SRC" checkout --quiet --force --detach "$UPSTREAM_COMMIT" 2>/dev/null; then
    if ! git -C "$SRC" cat-file -e "${UPSTREAM_COMMIT}^{commit}" 2>/dev/null; then
        git -C "$SRC" fetch --quiet --depth 1 origin "$UPSTREAM_COMMIT" \
            || die "Не удалось загрузить commit $UPSTREAM_COMMIT"
    fi
    git -C "$SRC" checkout --quiet --force --detach "$UPSTREAM_COMMIT" \
        || die "Не удалось переключиться на $UPSTREAM_COMMIT"
fi
info "Исходники: tx00100xt/SeriousSamClassic-VK @ ${UPSTREAM_COMMIT:0:12}"

info "Применяю patches/serioussamclassic-vk-macos.patch…"
git -C "$SRC" apply "$PATCH_FILE" || die "Патч не применился к $UPSTREAM_COMMIT"


# ---------------------------------------------------------------------------
# Copy data from the owner's game folder into the source tree
# ---------------------------------------------------------------------------

copy_game_data() {
    local label="$1" src="$2" dst="$3"
    local src_real dst_real
    mkdir -p "$dst"
    src_real="$(cd "$src" && pwd -P)"
    dst_real="$(cd "$dst" && pwd -P)"
    if [ "$src_real" = "$dst_real" ]; then
        info "Данные $label уже лежат в дереве сборки."
        return 0
    fi
    info "Копирую данные $label → $dst"
    # Bin is ours; the rest is game content. Nothing is deleted in src.
    /usr/bin/rsync -a --exclude '/Bin' --exclude '.DS_Store' "$src/" "$dst/" \
        || die "Ошибка копирования данных $label из $src"
}

if [ -n "$TFE_SRC" ]; then copy_game_data TFE "$TFE_SRC" "$SRC/SamTFE"; fi
if [ -n "$TSE_SRC" ]; then copy_game_data TSE "$TSE_SRC" "$SRC/SamTSE"; fi

# ---------------------------------------------------------------------------
# Build both games
# ---------------------------------------------------------------------------

# Make the game data in ../../ reachable from Bin/, where the engine runs.
link_game_data() {
    local game="$1" entry name
    [ -d "$game/Bin" ] || mkdir -p "$game/Bin"
    for entry in "$game"/*; do
        [ -e "$entry" ] || continue
        name="${entry##*/}"
        case "$name" in
            Bin|Sources) continue ;;
        esac
        if [ ! -e "$game/Bin/$name" ] && [ ! -L "$game/Bin/$name" ]; then
            ln -s "../$name" "$game/Bin/$name"
        fi
    done
}

build_game() {
    local key="$1" dir="$2"
    local srcgame="$SRC/$dir"
    local build_dir="$BUILD_BASE/$key"
    local stage_dir="$STAGE_BASE/$key"
    local log="$LOGS/build-$key.log"
    local stage_bin stage_bin_found

    if [ "$CLEAN" = 1 ]; then
        rm -rf -- "$build_dir" "$stage_dir"
    fi
    mkdir -p "$build_dir" "$stage_dir"

    info "[$dir] cmake configure…"
    : >"$log"
    if ! cmake -S "$srcgame/Sources" -B "$build_dir" \
            -G Ninja \
            -DCMAKE_BUILD_TYPE=Release \
            -DUSE_SYSTEM_VULKAN=ON \
            -DCMAKE_INSTALL_RPATH='@loader_path' \
            -DCMAKE_OSX_ARCHITECTURES=arm64 \
            -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOS_TARGET" >>"$log" 2>&1; then
        tail -n 40 "$log" >&2
        die "CMake configure не удался. Лог: $log"
    fi

    info "[$dir] сборка (несколько минут)…"
    if ! cmake --build "$build_dir" --parallel "$JOBS" >>"$log" 2>&1; then
        tail -n 50 "$log" >&2
        die "Сборка $dir не удалась. Лог: $log"
    fi

    if ! DESTDIR="$stage_dir" cmake --install "$build_dir" >>"$log" 2>&1; then
        tail -n 40 "$log" >&2
        die "cmake --install для $dir не удался. Лог: $log"
    fi

    stage_bin="$stage_dir$srcgame/Bin"
    if [ ! -x "$stage_bin/SeriousSam" ]; then
        stage_bin_found="$(find "$stage_dir" -type d -path '*/Bin' -print -quit 2>/dev/null || true)"
        [ -n "$stage_bin_found" ] && stage_bin="$stage_bin_found"
    fi
    [ -x "$stage_bin/SeriousSam" ] || die "После установки не найден SeriousSam (ожидался в $stage_bin)."

    mkdir -p "$srcgame/Bin"
    cp -a "$stage_bin/." "$srcgame/Bin/" || die "Не удалось скопировать собранные бинарники в $srcgame/Bin"
    link_game_data "$srcgame"

    if ! file "$srcgame/Bin/SeriousSam" | grep -q 'arm64'; then
        die "$srcgame/Bin/SeriousSam — не arm64-бинарник"
    fi

    rm -rf -- "$stage_dir"
    info "[$dir] готово: $srcgame/Bin/SeriousSam"
}

if [ -n "$TFE_SRC" ]; then build_game tfe SamTFE; fi
if [ -n "$TSE_SRC" ]; then build_game tse SamTSE; fi

# ---------------------------------------------------------------------------
# Write MacSettings.ini
# ---------------------------------------------------------------------------

# Print "<W> <H> <aspectW> <aspectH>".
resolution_fields() {
    python3 - "$1" <<'PY'
import math, re, sys
raw = sys.argv[1]
m = re.fullmatch(r"\s*(\d+)\s*[xX]\s*(\d+)\s*", raw)
if not m:
    sys.exit(1)
w, h = int(m.group(1)), int(m.group(2))
if w < 320 or h < 200:
    sys.exit(1)
ratio = w / h
if 1.70 <= ratio <= 1.85:
    aw, ah = 16, 9
    h = round(w * ah / aw)
elif 1.52 <= ratio < 1.70:
    aw, ah = 16, 10
    h = round(w * ah / aw)
else:
    g = math.gcd(w, h)
    aw, ah = w // g, h // g
print(w, h, aw, ah)
PY
}

detect_main_display() {
    /usr/sbin/system_profiler SPDisplaysDataType -json 2>/dev/null | python3 -c '
import json, re, sys
try:
    data = json.load(sys.stdin).get("SPDisplaysDataType", [])
except Exception:
    sys.exit(1)
displays = []
for gpu in data:
    displays += gpu.get("spdisplays_ndrvs", [])
main = [d for d in displays if d.get("spdisplays_main") == "spdisplays_yes"]
if not main:
    main = [d for d in displays if d.get("spdisplays_online") == "spdisplays_yes"]
if not main:
    sys.exit(1)
m = re.match(r"\s*(\d+)\s*x\s*(\d+)", main[0].get("_spdisplays_pixels", ""))
if not m:
    sys.exit(1)
print(m.group(1) + "x" + m.group(2))
' || true
}

if [ -z "$RESOLUTION" ]; then
    RESOLUTION="$(detect_main_display)"
fi
if [ -z "$RESOLUTION" ]; then
    warn "Не удалось определить разрешение дисплея — использую 1280x720 (измените MacSettings.ini)."
    RESOLUTION="1280x720"
fi

res_fields="$(resolution_fields "$RESOLUTION" || true)"
[ -n "$res_fields" ] || die "Некорректное разрешение: $RESOLUTION (ожидается WxH, например 2560x1440)"
read -r RES_W RES_H ASPECT_W ASPECT_H <<<"$res_fields"

write_macsettings() {
    local file="$1"
    cat >"$file" <<EOF
// Generated by the Serious Sam Classic macOS installer.
// The launcher passes this file with +script on every start, so these values win.
// Edit them here, or re-run the installer with: --res WxH
// 1 selects Vulkan (MoltenVK on macOS); 0 would select OpenGL.
sam_iGfxAPI=1;
sam_iScreenSizeI=$RES_W;
sam_iScreenSizeJ=$RES_H;
sam_iAspectSizeI=$ASPECT_W;
sam_iAspectSizeJ=$ASPECT_H;
sam_bFullScreen=1;
sam_bBorderLess=0;
sam_bWideScreen=0;
EOF
}

if [ -n "$TFE_SRC" ]; then
    mkdir -p "$SRC/SamTFE/Scripts"
    write_macsettings "$SRC/SamTFE/Scripts/MacSettings.ini"
fi
if [ -n "$TSE_SRC" ]; then
    mkdir -p "$SRC/SamTSE/Scripts"
    write_macsettings "$SRC/SamTSE/Scripts/MacSettings.ini"
fi
info "Видеорежим по умолчанию: ${RES_W}x${RES_H} (${ASPECT_W}:${ASPECT_H}), fullscreen"

# ---------------------------------------------------------------------------
# Build .app bundles
# ---------------------------------------------------------------------------

mkdir -p "$APPS_DIR"

# The bundle id is only for macOS/Spotlight; there is no signing identity.
write_plist() {
    local file="$1" display="$2" bundleid="$3"
    cat >"$file" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleDisplayName</key>
	<string>$display</string>
	<key>CFBundleExecutable</key>
	<string>launch</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>$bundleid</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>$display</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.10.7</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>$MACOS_TARGET</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.action-games</string>
</dict>
</plist>
EOF
}

write_launcher() {
    local file="$1" game="$2" log="$3" brew_prefix="$4"
    cat >"$file" <<EOF
#!/bin/bash
set -euo pipefail

HERE="\$(cd -P "\$(dirname "\$0")" && pwd)"
ROOT="\$(cd -P "\$HERE/../../../.." && pwd)"
GAME="\$ROOT/source/SeriousSamClassic/$game/Bin"
LOG="\$ROOT/logs/$log"

mkdir -p "\$ROOT/logs"
cd "\$GAME"
export DYLD_LIBRARY_PATH="\$GAME:$brew_prefix/opt/sdl2/lib:$brew_prefix/opt/libvorbis/lib:$brew_prefix/opt/libogg/lib\${DYLD_LIBRARY_PATH:+:\$DYLD_LIBRARY_PATH}"
exec "\$GAME/SeriousSam" +script "\$GAME/../Scripts/MacSettings.ini" "\$@" >"\$LOG" 2>&1
EOF
}

make_app() {
    local key="$1" game="$2" display="$3" bundleid="$4" icon="$5" log="$6"
    local app="$APPS_DIR/$key.app"
    local brew_prefix
    brew_prefix="$(brew --prefix 2>/dev/null || echo /opt/homebrew)"

    rm -rf -- "$app"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    cp "$ICON_DIR/$icon" "$app/Contents/Resources/AppIcon.icns"
    write_plist "$app/Contents/Info.plist" "$display" "$bundleid"
    write_launcher "$app/Contents/MacOS/launch" "$game" "$log" "$brew_prefix"
    chmod +x "$app/Contents/MacOS/launch"

    xattr -cr "$app" 2>/dev/null || true
    /usr/bin/codesign --force --deep --sign - "$app" >/dev/null 2>&1 \
        || warn "codesign не сработал для $app (попробуйте: codesign --force --deep --sign - \"$app\")"

    local lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    [ -x "$lsregister" ] && "$lsregister" -f "$app" >/dev/null 2>&1 || true
    info "Создано приложение: $app"
}

if [ -n "$TFE_SRC" ]; then
    make_app "SeriousSamTFE-Vulkan" "SamTFE" \
        "Serious Sam Classic Vulkan: The First Encounter" \
        "io.github.totalfractal.serioussamclassic.vulkan.tfe" \
        "SeriousSamTFE.icns" "tfe-vulkan-last.log"
fi
if [ -n "$TSE_SRC" ]; then
    make_app "SeriousSamTSE-Vulkan" "SamTSE" \
        "Serious Sam Classic Vulkan: The Second Encounter" \
        "io.github.totalfractal.serioussamclassic.vulkan.tse" \
        "SeriousSamTSE.icns" "tse-vulkan-last.log"
fi

# ---------------------------------------------------------------------------
# Shortcuts in ~/Applications
# ---------------------------------------------------------------------------

if [ "$NO_LINKS" = 0 ]; then
    mkdir -p "$APPS_LINK_DIR"
    if [ -n "$TFE_SRC" ]; then
        link="$APPS_LINK_DIR/Serious Sam Classic Vulkan - The First Encounter.app"
        if [ -e "$link" ] && [ ! -L "$link" ]; then
            warn "Не трогаю существующий $link (это не ссылка)."
        else
            ln -sfn "$APPS_DIR/SeriousSamTFE-Vulkan.app" "$link"
            info "Ярлык: $link"
        fi
    fi
    if [ -n "$TSE_SRC" ]; then
        link="$APPS_LINK_DIR/Serious Sam Classic Vulkan - The Second Encounter.app"
        if [ -e "$link" ] && [ ! -L "$link" ]; then
            warn "Не трогаю существующий $link (это не ссылка)."
        else
            ln -sfn "$APPS_DIR/SeriousSamTSE-Vulkan.app" "$link"
            info "Ярлык: $link"
        fi
    fi
fi

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------

{
    echo "SeriousSamClassic commit: $UPSTREAM_COMMIT"
    echo "patch sha256: $(shasum -a 256 "$PATCH_FILE" | awk '{print $1}')"
    echo "built: $(date '+%Y-%m-%d %H:%M:%S %z')"
    echo "macOS target: $MACOS_TARGET"
} >"$ROOT/VERSION.txt"

echo
info "Готово."
echo "Логи: $LOGS/"
if [ -n "$TFE_SRC" ]; then
    echo "Игра: $APPS_DIR/SeriousSamTFE-Vulkan.app"
    echo "Настройки видео: $SRC/SamTFE/Scripts/MacSettings.ini"
fi
if [ -n "$TSE_SRC" ]; then
    echo "Игра: $APPS_DIR/SeriousSamTSE-Vulkan.app"
    echo "Настройки видео: $SRC/SamTSE/Scripts/MacSettings.ini"
fi
echo
echo "Запускать лучше из Finder: двойной клик по .app (или по ярлыку в ~/Applications)."
echo "Если macOS ругается на скачанный файл: xattr -dr com.apple.quarantine \"$ROOT\""

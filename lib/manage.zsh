#!/bin/zsh -f
# One local install per macOS account. Never write into a save or settings file.
set -eu
setopt pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077
lib=${0:A:h}
source "$lib/steam.zsh"
action=$1
shift
fail() { print -ru2 -- "$*"; exit 1; }
fingerprint() { shasum -a 256 < "$1" | cut -d ' ' -f 1; }
verify() {
    [[ -f $1 && ! -L $1 && $(fingerprint "$1") == "$2" ]] ||
        fail "Файл отсутствует или отличается от проверенной версии. Проверьте $1"
}
idle() {
    if pgrep -x 'ck2|ck2-launch' >/dev/null; then fail 'Закройте CK2 и её лаунчер, затем повторите.'; fi
}
[[ $action == install || $action == uninstall ]] || fail 'Используйте Install.command или Uninstall.command.'
idle
app=$(find_ck2_app "$@") || exit 1
release=4.6.2
graphics_release=4.1
print -r -- "CK2 for Mac  ·  $app"

base="$HOME/Library/Application Support/CK2 Launch Fix"
state="$base/CK2 for Mac $release"
records=("$state" "$base/CK2 for Mac 4.6.1" "$base/CK2 for Mac 4.6" "$base/CK2 for Mac 4.5" "$base/CK2 for Mac 4.4" "$base/CK2 for Mac 4.3" "$base/CK2 for Mac 4.1" "$base/CK2 for Mac 4.0")
bundle="Preview-$release"
preview="$base/$bundle"
mods="$HOME/Documents/Paradox Interactive/Crusader Kings II/mod"
id=ck2_cleartext_2x
gfx="$mods/$id"
desc="$gfx.mod"
plist="$app/Contents/Info.plist"
wrapper="$app/Contents/MacOS/ck2-launch"
version=SDL2-2.32.10
runtime="$base/$version"
dylib=SDL2.framework/Versions/A/SDL2
original=d8719b0b8ba31371e4ad4389e5cc01d73d60b067df9260b1e1f2da41347df670
fixed=82072a5634b778e93353b76828e2fa6d2f28e166617fb301f35a99245ccc7852
previous=a302f8caccad983d91c7675eb5b4f99fad62a06add8aeeb636af190ae2afdd0a
current=e97f062d4f172c5ec212541f56c46a34d10d86ff2a1f5003df031330fc381b59
legacy_launch_hash=dbe33df7fce1952ed7a77b212525cc08c3f826bcefa9a6462c4a746c22da6ac7
preview43_launch_hash=4717796665b2947db6861f8c40e09fa533a79f9036d6d2132fc89ec182197932
preview44_launch_hash=cdd3dee435395e79cbb583dffdff4acf9531314ef8f40da1b78c8973e1f777c2
preview45_launch_hash=ac07837a8147aafc50da22ff08126a8b0868b8fc0c08484c91e38ab1bf550ce4
preview46_launch_hash=b16dbec23dae128d3f69f9697b1357079105e07484bb77f0f9d31759a36942cf
preview461_launch_hash=1fa568942b96ebdaa4d20e5e7996042071392e8c6850ba20d33e4df67bb20749
withdrawn_launch_hash=af4c52c2d1602dd17db9d02c8479235d21b0029aa97f79961fb251edffe56eb1
sdl_hash=bc96277325b2e1dc75a13cf70f5ddcf63005d29e93f54a8b7adc7f5c3c017b91

# Never take a rollback snapshot over 4.2, even after Steam removed its wrapper.
remove_42_first() {
    fail "Обнаружена CK2 for Mac 4.2. Сначала запустите Uninstall.command из комплекта 4.2, затем повторите установку."
}
if [[ $action == install && ( -e "$base/CK2 for Mac 4.2" || -L "$base/CK2 for Mac 4.2" ) ]]; then
    remove_42_first
fi

# Only touch the known Steam build. A same-name foreign file is not an upgrade.
for item in "${records[@]}" "$base" "$preview" "$plist" "$wrapper" "$runtime" "$desc" "$gfx" "$app/Contents" "$app/Contents/MacOS"; do
    [[ ! -L $item ]] || fail "Вместо файла или папки обнаружена ссылка. Проверьте $item"
done
for record in "${records[@]}"; do
    [[ -e $record ]] || continue
    [[ -d $record && -f $record/app && ! -L $record/app && "$(<"$record/app")" == "$app" ]] ||
        fail "Предыдущая установка относится к другой копии игры. Проверьте $record"
done
if [[ ! -e $state && $action == uninstall ]]; then
    print "CK2 for Mac уже не установлен."
    exit 0
fi
if [[ $action == install ]]; then
    verify "$app/Contents/MacOS/ck2" d7674207d5698dae32c7e1d545192124f1aff33ca3d79d9384e940331039386f
    verify "${app:h}/gfx/FX/defines.fxh" a9d552e73b384895e9901caeea6f06254033f26f8f9b52a0873c36232cb060a5
fi
validate_plist() {
    [[ -f $1 && ! -L $1 ]] || fail "Отсутствует $1"
    case $(fingerprint "$1") in
        "$original"|"$fixed") ;;
        *) fail "Незнакомый Info.plist. Проверьте версию игры или сторонние изменения в $1" ;;
    esac
}
validate_desc() {
    [[ -f $1 && ! -L $1 ]] || fail "Неожиданный тип файла $1"
    case $(fingerprint "$1") in
        "$previous"|"$current") ;;
        *) fail "Файл мода изменён. Сохраните его отдельно перед продолжением. $1" ;;
    esac
}
# Check exactly the two preview payloads, regardless of manifest line order.
for item in "$lib/preview.sha256" "$lib/ck2-launch" "$lib/Preview.tar.gz"; do
    [[ -f $item && ! -L $item ]] || fail "Отсутствует файл комплекта. Проверьте $item"
done
expected=$(LC_ALL=C sort "$lib/preview.sha256")
actual=$(cd "$lib" && shasum -a 256 ck2-launch "Preview.tar.gz" | LC_ALL=C sort)
[[ $expected == "$actual" ]] || fail 'Файлы предпросмотра повреждены. Распакуйте ZIP заново.'
launch_hash=$(fingerprint "$lib/ck2-launch")
[[ $launch_hash != "$withdrawn_launch_hash" ]] || fail "В комплекте файл запуска версии 4.2. Распакуйте ZIP заново."
validate_wrapper() {
    [[ -f $1 && ! -L $1 ]] || fail "Неожиданный тип файла $1"
    case $(fingerprint "$1") in
        "$withdrawn_launch_hash")
            [[ $1 == "$wrapper" ]] || fail "В резервной копии файл запуска отозванной версии 4.2. Откат остановлен. Проверьте $1"
            remove_42_first ;;
        "$legacy_launch_hash"|"$preview43_launch_hash"|"$preview44_launch_hash"|"$preview45_launch_hash"|"$preview46_launch_hash"|"$preview461_launch_hash"|"$launch_hash") ;;
        *) fail "Изменён файл запуска. Сохраните его отдельно перед продолжением. $1" ;;
    esac
}
# The rollback record distinguishes a missing backup from an originally absent
# launcher, descriptor, or runtime. Graphics are checked separately below.
snapshot_info() (
    cd "$1" || exit 1
    # Keep the same filename order if the user's language changes.
    local entry LC_ALL=C
    for entry in *(ND); do
        [[ $entry != .DS_Store && $entry != contents ]] || continue
        if [[ $entry == "$id" && -d $entry && ! -L $entry ]]; then continue; fi
        [[ -f $entry && ! -L $entry ]] || exit 1
        shasum -a 256 -- "$entry" || exit 1
    done
)
validate_plist "$plist"
if [[ -e $desc ]]; then validate_desc "$desc"; fi
if [[ -e $wrapper ]]; then validate_wrapper "$wrapper"; fi
if [[ -e $state ]]; then
    contents=$(snapshot_info "$state") || fail "Проверьте папку отката $state"
    [[ -f $state/contents && ! -L $state/contents && "$(<"$state/contents")" == "$contents" ]] ||
        fail "Изменены данные для отката. Проверьте $state"
    validate_plist "$state/Info.plist"
    if [[ -e $state/descriptor ]]; then validate_desc "$state/descriptor"; fi
    if [[ -e $state/ck2-launch ]]; then validate_wrapper "$state/ck2-launch"; fi
fi
[[ -x $lib/ck2-launch ]] || fail 'Распакуйте ZIP в Finder на Mac, чтобы сохранить права на запуск файлов.'
verify "$lib/../mod/$id.mod" "$current"
verify "$lib/mod.sha256" d3c422e23e8e263d988494814b1d82201979e430197c798c181774c19c340a48
verify "$lib/mod-legacy.sha256" 7608517ec0c9fea0c76a33576709f4e45efac9cd6bdf7508a99115ab3d3850d1
verify "$lib/$version.tar.gz" e2caffadb054f21ca6b4bea84c2b667ac3a5712cba25bd347a48adb46fb0e175

# Stage on the destination volume so each rename works for external Steam disks.
# Retain the replaced files until all destinations have been verified.
typeset -a destinations stages
committed=0
work=$(mktemp -d "${TMPDIR:-/tmp}/ck2mac.XXXXXXXX")
cleanup() {
    local rc=$? n tmp dst
    trap - EXIT INT TERM HUP
    set +e
    for (( n=${#stages}; n>=1; n-- )); do
        tmp=$stages[n]
        dst=$destinations[n]
        if (( ! committed )); then
            if [[ -f "$tmp/ready" && ! -e "$tmp/new" && -e $dst ]]; then
                mv "$dst" "$tmp/new" || { print -ru2 -- "Проверьте $tmp"; continue; }
            fi
            if [[ -e "$tmp/old" ]]; then
                mv "$tmp/old" "$dst" || { print -ru2 -- "Резервная копия осталась в $tmp"; continue; }
            fi
        fi
        rm -r "$tmp"
    done
    rm -r "$work"
    if (( rc != 0 )); then print -ru2 -- 'Операция прервана.'; fi
    exit $rc
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
replace() {
    local dst=$1 src=${2-} tmp
    if [[ -z $src && ! -e $dst ]]; then return 0; fi
    if [[ -f $dst && -f $src ]] && cmp -s "$dst" "$src" && [[ -x $dst || ! -x $src ]]; then return 0; fi
    # zsh may skip a script's EXIT trap on implicit errexit inside a function.
    # Use explicit exits for every failure that can occur after the first move.
    tmp=$(mktemp -d "${dst:h}/.ck2mac.XXXXXXXX") || fail "Нет доступа для записи в ${dst:h}"
    destinations+=("$dst")
    stages+=("$tmp")
    if [[ -n $src ]]; then
        cp -Rp "$src" "$tmp/new" || fail "Не удалось скопировать $src"
        touch "$tmp/ready" || fail "Не удалось подготовить $dst"
    fi
    if [[ -e $dst ]]; then mv "$dst" "$tmp/old" || fail "Не удалось сохранить $dst"; fi
    if [[ -n $src ]]; then mv "$tmp/new" "$dst" || fail "Не удалось установить $dst"; fi
}

# 3.0 and 4.0 have identical graphics. Accept only a complete known set,
# never a mixture of files from different releases.
graphics_version() {
    local folder=$1/$id
    local -a entries
    if [[ ! -e $folder && ! -L $folder ]]; then print none; return; fi
    entries=("$folder"/**/*(ND^/))
    entries=("${(@)entries:#*/.DS_Store}")
    if [[ -d $folder && ! -L $folder && -z $(find "$folder" ! -type d ! -type f -print -quit) ]]; then
        if [[ ${#entries} == 16 ]] && (cd "$1" && shasum -a 256 -c "$lib/mod.sha256" >/dev/null 2>&1); then
            print "$graphics_release"
            return
        elif [[ ${#entries} == 15 ]] && (cd "$1" && shasum -a 256 -c "$lib/mod-legacy.sha256" >/dev/null 2>&1); then
            print 4.0
            return
        fi
    fi
    fail "Файлы ClearText отличаются от известных версий. Сохраните папку отдельно. $folder"
}
check_graphics() {
    local actual
    actual=$(graphics_version "$1") || exit 1
    [[ $actual == "$2" ]] || fail "Не удалось подтвердить версию графики в $1"
}
installed=$(graphics_version "$mods") || exit 1
if [[ -d $state ]]; then
    [[ -f $state/graphics && ! -L $state/graphics ]] || fail "Отсутствуют данные для отката. Проверьте $state"
    saved=$(<"$state/graphics")
    check_graphics "$state" "$saved"
fi
tar -xzf "$lib/$version.tar.gz" -C "$work"
verify "$work/$version/$dylib" "$sdl_hash"
if [[ -e $runtime ]]; then
    verify "$runtime/$dylib" "$sdl_hash"
    diff -qr --no-dereference -x .DS_Store "$work/$version" "$runtime" >/dev/null ||
        fail "Папка SDL2 отличается от поставляемой версии. Проверьте $runtime"
fi
tar -xzf "$lib/Preview.tar.gz" -C "$work"
payload="$work/$bundle"
[[ -f $payload/Apply && -x $payload/Apply && -f $payload/Preview.dylib &&
   -d $payload/fonts && -d $payload/Samples &&
   -z $(find "$payload" ! -type d ! -type f -print -quit) ]] ||
    fail 'Неполный комплект предпросмотра. Распакуйте ZIP заново.'
check_preview() {
    [[ -d $preview && ! -L $preview && -x $preview/Apply &&
       -z $(find "$preview" ! -type d ! -type f -print -quit) ]] &&
        diff -qr --no-dereference -x .DS_Store "$payload" "$preview" >/dev/null ||
        fail "Файлы предпросмотра изменены. Сохраните их отдельно. $preview"
}
if [[ -e $preview ]]; then check_preview; fi

if [[ $action == install ]]; then
    # Keep CK2's own shader local. The distribution contains only our prefix.
    cp -Rp "$lib/../mod/$id" "$work/$id"
    [[ -z $(find "$work/$id" -type l -print -quit) ]] || fail 'В графических файлах ZIP обнаружена ссылка.'
    cat "$lib/defines.prefix" "${app:h}/gfx/FX/defines.fxh" > "$work/$id/gfx/FX/defines.fxh"
    # CK2 binds a different effect at 1x. Keep the two palette decoders in sync.
    sed 's/^local filter = "Linear"$/local filter = "Point"/' \
        "$work/$id/gfx/FX/buttonstate_linear.lua" > "$work/$id/gfx/FX/buttonstate.lua"
    check_graphics "$work" "$graphics_release"
    cp -p "$plist" "$work/Info.plist"
    sed 's@<string>ck2</string>@<string>ck2-launch</string>@' "$plist" > "$work/Info.plist"
    verify "$work/Info.plist" "$fixed"
    plutil -lint "$work/Info.plist" >/dev/null
    mkdir -p "$base" "$mods"
    idle
    if [[ ! -d $state ]]; then
        mkdir "$work/before"
        print -r -- "$app" > "$work/before/app"
        cp -p "$plist" "$work/before/Info.plist"
        if [[ -f $wrapper ]]; then cp -p "$wrapper" "$work/before/ck2-launch"; fi
        if [[ -f $desc ]]; then cp -p "$desc" "$work/before/descriptor"; fi
        # Keep each older version's snapshot for its own uninstaller.
        print -r -- "$installed" > "$work/before/graphics"
        if [[ -d $gfx ]]; then cp -Rp "$gfx" "$work/before/$id"; fi
        if [[ -d $runtime ]]; then touch "$work/before/has-sdl"; fi
        if [[ -d $preview ]]; then touch "$work/before/has-preview"; fi
        snapshot_info "$work/before" > "$work/before/contents"
        replace "$state" "$work/before"
        check_graphics "$state" "$installed"
    fi
    if [[ ! -d $runtime ]]; then replace "$runtime" "$work/$version"; fi
    if [[ ! -d $preview ]]; then replace "$preview" "$payload"; fi
    if [[ $installed != $graphics_release ]]; then replace "$gfx" "$work/$id"; fi
    replace "$desc" "$lib/../mod/$id.mod"
    replace "$wrapper" "$lib/ck2-launch"
    replace "$plist" "$work/Info.plist"
    verify "$wrapper" "$launch_hash"
    verify "$plist" "$fixed"
    verify "$runtime/$dylib" "$sdl_hash"
    check_preview
    verify "$desc" "$current"
    [[ -x $wrapper ]] || fail 'Проверьте права на запуск ck2-launch в библиотеке Steam.'
    check_graphics "$mods" "$graphics_release"
else
    idle
    replace "$plist" "$state/Info.plist"
    if [[ -f $state/ck2-launch ]]; then replace "$wrapper" "$state/ck2-launch"; else replace "$wrapper"; fi
    if [[ -f $state/descriptor ]]; then replace "$desc" "$state/descriptor"; else replace "$desc"; fi
    if [[ $saved == none ]]; then replace "$gfx"; else replace "$gfx" "$state/$id"; fi
    check_graphics "$mods" "$saved"
    if [[ ! -e $state/has-sdl ]]; then replace "$runtime"; fi
    if [[ ! -e $state/has-preview ]]; then replace "$preview"; fi
    cmp -s "$plist" "$state/Info.plist"
    replace "$state"
fi
touch "$app"
committed=1
if [[ $action == install ]]; then
    print 'Готово. Запускайте Crusader Kings II через Steam.'
    print 'Для чёткого английского интерфейса включите «CK2 for Mac - ClearText 2x (EN)» на вкладке Mods.'
    print 'Кнопка «UI Preview» и сочетание ⌥P открывают предпросмотр только в лаунчере до нажатия Play.'
    print 'Для показа на всём дисплее нажмите «Fullscreen». Пробел показывает и скрывает панель, Esc возвращает к настройкам.'
    print 'Исправление запуска работает независимо от галочки. Доступ к мониторингу ввода не требуется.'
else
    print "CK2 for Mac удалён. Исходные моды и настройки сохранены."
fi

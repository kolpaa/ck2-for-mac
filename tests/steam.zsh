#!/bin/zsh -f
set -eu
source "${0:A:h:h}/lib/steam.zsh"
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/ck2-steam.XXXXXXXX")
trap '/bin/rm -r -- "$sandbox"' EXIT
export HOME="${sandbox:A}/Игрок 1"
library="$HOME/Library/Application Support/Steam"
external="$HOME/Диск с играми [2]"
target='steamapps/common/Crusader Kings II/ck2.app'
vdf="$library/steamapps/libraryfolders.vdf"
mkdir -p "$library"/{steamapps,config}

make_game() {
    mkdir -p "$1/Contents/MacOS"
    touch "$1/Contents/Info.plist" "$1/Contents/MacOS/ck2"
}
expect_app() {
    local expected="$1" actual
    shift
    actual=$(find_ck2_app "$@")
    [[ $actual == "$expected" ]] || { print -ru2 -- "Получен $actual вместо $expected"; exit 1; }
}
expect_error() {
    if find_ck2_app "$@" > "$sandbox/out" 2> "$sandbox/err"; then
        print -ru2 -- "Недопустимый путь принят $*"
        exit 1
    fi
    [[ ! -s "$sandbox/out" ]]
    grep -q 'Terminal.*ck2.app' "$sandbox/err"
}

expect_error
mkdir -p "$library/$target/Contents/MacOS"
touch "$library/$target/Contents/MacOS/ck2"
expect_error
make_game "$external/$target"
printf '"1"\t"%s"\r\n' "$external" > "$library/config/libraryfolders.vdf"
expect_app "$external/$target"
mv "$library/config/libraryfolders.vdf" "$sandbox/old.vdf"
ln -s "$external" "$HOME/Дубликат"
printf '\t\t"path"\t\t"%s"\r\n' "$external" "$HOME/Дубликат" "$HOME/Нет диска" > "$vdf"
expect_app "$external/$target"
make_game "$library/$target"
expect_error
grep -q 'несколько копий' "$sandbox/err"
expect_error ''
expect_error 'неверный путь'
expect_error "$library" "$external"
for arg in "$external/" "$external/steamapps" "$external/${target:h}" "$external/$target"; do
    expect_app "$external/$target" "$arg"
done
(cd "$library" && expect_app "$library/$target" "$target")
mv "$vdf" "$sandbox/current.vdf"
expect_app "$library/$target"
export HOME="${sandbox:A}/Игрок 2"
mkdir -p "$HOME/Library/Application Support/Steam/steamapps"
make_game "$HOME/"'Диск "A"\B'"/$target"
printf '"path" "%s/%s"' "$HOME" 'Диск \"A\"\\B' > "$HOME/Library/Application Support/Steam/steamapps/libraryfolders.vdf"
expect_app "$HOME/"'Диск "A"\B'"/$target"
print 'OK — поиск CK2 в библиотеках Steam и выбор вручную.'

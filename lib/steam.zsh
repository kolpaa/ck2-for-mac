# Вывести один абсолютный путь к установленной игре, без поиска по всему диску.
find_ck2_app() {
    emulate -L zsh
    local steam="$HOME/Library/Application Support/Steam"
    local game="common/Crusader Kings II/ck2.app"
    local hint='В Terminal перетащите нужный файл Install.command или Uninstall.command, введите пробел, перетащите ck2.app и нажмите Return.'
    local file line root app found MATCH MBEGIN MEND
    local -a candidates apps match mbegin mend

    if (( $# > 1 )) || [[ $# == 1 && -z $1 ]]; then
        print -ru2 -- "Нужен один путь к игре. $hint"
        return 1
    elif (( $# == 1 )); then
        root=${1:a}
        candidates=("$root" "$root/ck2.app" "$root/$game" "$root/steamapps/$game")
    else
        candidates=("$steam/steamapps/$game")
        # Новые VDF используют "path", старые хранят путь под номером библиотеки.
        local entry='^[[:space:]]*"(path|[0-9]+)"[[:space:]]+"(/([^"\\]|\\.)*)"'
        for file in "$steam"/{steamapps,config}/libraryfolders.vdf; do
            [[ -f $file && -r $file ]] || continue
            while IFS= read -r line || [[ -n $line ]]; do
                [[ $line =~ $entry ]] || continue
                root=$match[2]
                root=${root//\\\"/\"}
                root=${root//\\\\/\\}
                candidates+=("$root/steamapps/$game")
            done < "$file"
        done
    fi

    for app in "${candidates[@]}"; do
        [[ $app != *$'\n'* && ${app:t} == ck2.app ]] || continue
        [[ -f $app/Contents/Info.plist && -f $app/Contents/MacOS/ck2 ]] || continue
        for found in "${apps[@]}"; do
            [[ $app -ef $found ]] && continue 2
        done
        apps+=("${app:A}")
    done
    case ${#apps} in
        1) print -r -- "$apps[1]"; return 0 ;;
        0) print -ru2 -- 'Не удалось найти Crusader Kings II. Проверьте установку игры и подключение диска.' ;;
        *) print -ru2 -- 'Найдено несколько копий Crusader Kings II. Выберите одну.'
           print -rlu2 -- "${apps[@]}" ;;
    esac
    print -ru2 -- "$hint"
    return 1
}

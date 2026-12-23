#!/bin/bash
# The local servers that listen on this Mac. A click opens the page; it calls nothing by itself.
# Stop shows them again, and a click then asks that one to quit. Only your own programs can be stopped.
SHOW=${NESOS_OPTION_SHOW:-dev}

export LC_ALL=en_US.UTF-8
case $NESOS_LANGUAGE in
    fr) words='{"open":"ports ouverts","one":"port ouvert","none":"Aucun serveur","stop":"Arrêter…","pick":"Clique sur celui à arrêter","cancel":"Annuler","still":"Toujours actif : port"}' ;;
    es) words='{"open":"puertos abiertos","one":"puerto abierto","none":"Ningún servidor","stop":"Parar…","pick":"Haz clic en el que quieras parar","cancel":"Cancelar","still":"Sigue activo: puerto"}' ;;
    *)  words='{"open":"open ports","one":"open port","none":"No server","stop":"Stop…","pick":"Click the one to stop","cancel":"Cancel","still":"Still running: port"}' ;;
esac

# One line for each program and port: "4242 3000".
listening() {
    lsof -nP -a -u "$(id -u)" -iTCP -sTCP:LISTEN -Fpn 2>/dev/null |
        awk '/^p/ { pid = substr($0, 2) } /^n/ { sub(/.*:/, ""); print pid, $0 }' | sort -un -k2,2 -k1,1
}

still=""
if [[ $1 =~ ^stop:([0-9]+):([0-9]+)$ ]]; then
    target="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
    # The page can be old: the program must still be the one behind that port.
    if listening | grep -qx "$target"; then
        kill "${target% *}"
        still=${target#* }
        for _ in 1 2 3 4 5 6; do
            sleep 0.3
            listening | grep -qx "$target" || { still=""; break; }
        done
    fi
fi

ports=$(listening)
pids=$(cut -d ' ' -f 1 <<< "$ports" | sort -u | paste -sd , -)
names="" folders=""
if [[ -n $pids ]]; then
    names=$(ps -o pid=,comm= -p "$pids")
    folders=$(lsof -a -p "$pids" -d cwd -Fpn 2>/dev/null)
fi

jq -n --argjson w "$words" --arg show "$SHOW" --arg mode "$1" --arg still "$still" \
    --arg ports "$ports" --arg names "$names" --arg folders "$folders" '
def lines: split("\n") | map(select(. != ""));
($names | lines | map(capture("^ *(?<key>[0-9]+) +(?<value>.*)$")) | from_entries) as $path
| (reduce ($folders | lines[]) as $l ({}; if $l[:1] == "p" then .pid = $l[1:] elif $l[:1] == "n" then .at[.pid] = $l[1:] else . end) | .at // {}) as $at
| [$ports | lines[] | split(" ") | { pid: .[0], port: (.[1] | tonumber), path: ($path[.[0]] // "?") }
    | .name = (.path | sub(".*/"; "")) | .folder = ($at[.pid] // "" | sub(".*/"; ""))
    | .docker = (.path | test("docker|orbstack|colima|limactl"; "i"))
    | .database = (.name | test("postgres|mysqld|mariadbd|redis|mongod"; "i"))
    # Python and others that come with Xcode or an installer.
    | .tool = (.path | test("^/Applications/Xcode[^/]*[.]app/Contents/Developer/|^/Library/(Developer|Frameworks|Java)/"))
    # Servers, not the ports that apps and macOS open for themselves.
    | select($show == "all" or .docker or .database or .tool
        or (.port < 49152 and (.path | test("^/(System|Applications|usr/libexec|Library)/|^/Users/[^/]+/(Applications|Library)/") | not)))]
| [group_by(.port)[] | min_by(.pid | tonumber)] as $all
| ($mode == "choose") as $choosing
| ($all | if $choosing then map(select(.docker | not)) else . end) as $list
| {
    title: "Ports", icon: "point.3.connected.trianglepath.dotted", color: (if $choosing then "red" else "teal" end),
    value: ($all | length),
    caption: (if $choosing then $w.pick elif $still != "" then "\($w.still) \($still)"
        elif $all == [] then $w.none elif ($all | length) == 1 then $w.one else $w.open end),
    rows: [$list[:20][]
        | { label: "\(.port)  \(if .folder != "" and (.database or .docker | not) then .folder else .name end)"[:60], value: .name[:24] }
        + (if $choosing then { icon: "xmark.circle.fill", color: "red", action: "stop:\(.pid):\(.port)" }
            elif .database then { icon: "cylinder.fill", color: "blue" }
            else { icon: "circle.fill", color: "green", url: "http://localhost:\(.port)" } end)],
    buttons: (if $choosing then [{ title: $w.cancel, action: "list" }]
        elif any($all[]; .docker | not) then [{ title: $w.stop, action: "choose" }] else [] end),
    refresh: 15
}'

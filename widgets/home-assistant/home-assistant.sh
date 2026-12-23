#!/bin/bash
# Your lights, switches and sensors, from your own Home Assistant, at the address below.
# It sends your token to that address, and to nothing else. Use https if you reach it from outside your home.
# A click turns on or off what is in SWITCHES. Locks, covers and alarms are only shown.
ADDRESS=${NESOS_OPTION_ADDRESS:-http://homeassistant.local:8123}
TOKEN=${NESOS_OPTION_TOKEN:-}
ENTITIES=${NESOS_OPTION_ENTITIES:-}
SWITCHES='^(light|switch|input_boolean|fan)[.]'

export LC_ALL=en_US.UTF-8
case $NESOS_LANGUAGE in
    fr) setup="Ajoute un jeton Home Assistant dans les options du widget" wrong="L'adresse doit ressembler à http://homeassistant.local:8123"
        refused="Home Assistant refuse ce jeton" busy="Home Assistant ne répond pas à cette adresse"
        words='{"lit":"allumés","one":"allumé","on":"Allumé","off":"Éteint","open":"Ouvert","closed":"Fermé",
            "locked":"Verrouillé","unlocked":"Déverrouillé","unavailable":"Indisponible","unknown":"Inconnu","missing":"Introuvable","home":"À la maison","not_home":"Absent","yes":"Détecté","no":"Rien"}' ;;
    es) setup="Añade un token de Home Assistant en las opciones del widget" wrong="La dirección debe ser como http://homeassistant.local:8123"
        refused="Home Assistant rechaza este token" busy="Home Assistant no responde en esta dirección"
        words='{"lit":"encendidos","one":"encendido","on":"Encendido","off":"Apagado","open":"Abierto","closed":"Cerrado",
            "locked":"Bloqueado","unlocked":"Desbloqueado","unavailable":"No disponible","unknown":"Desconocido","missing":"No encontrado","home":"En casa","not_home":"Fuera","yes":"Detectado","no":"Nada"}' ;;
    *)  setup="Add a Home Assistant token in the options of the widget" wrong="The address must look like http://homeassistant.local:8123"
        refused="Home Assistant refused this token" busy="Home Assistant does not answer at this address"
        words='{"lit":"turned on","one":"turned on","on":"On","off":"Off","open":"Open","closed":"Closed",
            "locked":"Locked","unlocked":"Unlocked","unavailable":"Unavailable","unknown":"Unknown","missing":"Not found","home":"Home","not_home":"Away","yes":"Detected","no":"Clear"}' ;;
esac

fail() { echo "$1" >&2; exit 1; }

ADDRESS=${ADDRESS// /}
[[ $ADDRESS == http*://* ]] || ADDRESS="http://$ADDRESS"
ADDRESS=${ADDRESS%/}
[[ $ADDRESS =~ ^https?://[A-Za-z0-9.-]+(:[0-9]{1,5})?$ ]] || fail "$wrong"
[[ -n $TOKEN ]] || fail "$setup"
[[ $TOKEN =~ ^[A-Za-z0-9._-]+$ ]] || fail "$refused"

# The token goes through the standard input, out of sight of other programs. Redirections are not followed.
ask() {
    printf 'header = "Authorization: Bearer %s"' "$TOKEN" |
        curl -s -K - -H "Content-Type: application/json" -w '\n%{http_code}' "$@"
}

if [[ $1 == toggle:* && ${1#toggle:} =~ $SWITCHES && ${1#toggle:} =~ ^[a-z_]+[.][a-z0-9_]+$ ]]; then
    ask --max-time 4 -o /dev/null -d "{\"entity_id\":\"${1#toggle:}\"}" "$ADDRESS/api/services/homeassistant/toggle" > /dev/null
    sleep 0.4
fi

data=$(ask --max-time 5 "$ADDRESS/api/states") || fail "$busy"
case ${data##*$'\n'} in
    200) ;;
    401 | 403) fail "$refused" ;;
    *) fail "$busy" ;;
esac

jq --argjson w "$words" --arg wanted "$ENTITIES" --arg switches "$SWITCHES" --arg address "$ADDRESS" '
def domain: .entity_id | split(".")[0];
def switchable: .entity_id | test($switches);
def shown:
    .attributes.device_class as $class
    | if .state == "unavailable" or .state == "unknown" then $w[.state]
      elif domain == "climate" and .attributes.current_temperature then "\(.attributes.current_temperature)°"
      elif domain == "binary_sensor" and (.state == "on" or .state == "off") then
          (if $class | IN("door", "window", "garage_door", "opening") then (if .state == "on" then $w.open else $w.closed end)
          else (if .state == "on" then $w.yes else $w.no end) end)
      elif .attributes.unit_of_measurement then
          "\(.state | (tonumber? | . * 10 | round / 10) // .) \(.attributes.unit_of_measurement)"
      else $w[.state] // .state end;
def symbol:
    .attributes.device_class as $class
    | if $class == "temperature" or domain == "climate" then "thermometer.medium"
      elif $class == "humidity" then "humidity.fill"
      elif $class == "battery" then "battery.75percent"
      elif $class | IN("power", "energy") then "bolt.fill"
      elif $class | IN("door", "window", "garage_door", "opening") then "door.left.hand.closed"
      else { light: "lightbulb.fill", switch: "powerplug.fill", input_boolean: "switch.2", fan: "fanblades.fill", lock: "lock.fill",
          cover: "blinds.vertical.closed", person: "person.fill" }[domain] // "sensor.fill" end;
. as $all
| ($wanted | split("\n") | map(gsub("\\s"; "")) | map(select(. != ""))) as $ids
# Without a list, all the lights.
| (if $ids == [] then $all | map(select(domain == "light"))
    else $ids | map(. as $id | first($all[] | select(.entity_id == $id)) // { entity_id: $id, missing: true }) end) as $list
| ($list | map(select(switchable and .state == "on")) | length) as $on
| (any($list[]; switchable and (.missing | not))) as $lights
| {
    title: "Home Assistant", icon: "house.fill", color: "cyan",
    value: (if $lights then $on elif $list == [] or $list[0].missing then "–" else ($list[0] | shown) end),
    caption: (if $lights then (if $on == 1 then $w.one else $w.lit end) else ($list[0].attributes.friendly_name // "") end),
    rows: [$list[:20][] | if .missing then { label: .entity_id, icon: "questionmark.circle", color: "orange", value: $w.missing }
        else { label: (.attributes.friendly_name // .entity_id), icon: symbol, value: shown,
            color: (if switchable and .state == "on" then "yellow" else "white" end) }
            + (if switchable and .state != "unavailable" then { action: "toggle:\(.entity_id)" } else {} end) end],
    buttons: [{ title: "Home Assistant", url: $address }],
    refresh: 30
}' <<< "${data%$'\n'*}"

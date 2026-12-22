#!/bin/bash
# Who is online, and in voice, on a Discord server, from https://discord.com.
# It sends Discord the number of the server, and nothing else: no account, no key.
# The server must have its widget on, in its Server Settings.
SERVER=${NESOS_OPTION_SERVER:-81384788765712384}
SHOW=${NESOS_OPTION_SHOW:-all}

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) wrong="Colle l'identifiant ou un lien du serveur dans les options du widget"
        off="Ce serveur n'a pas activé son widget. Un administrateur peut le faire dans Paramètres du serveur"
        unknown="Aucun serveur avec cet identifiant" busy="Discord ne répond pas pour le moment"
        words='{"online":"en ligne","voice":"en vocal","open":"Ouvrir","join":"Inviter"}' ;;
    es) wrong="Pega el identificador o un enlace del servidor en las opciones del widget"
        off="Este servidor no tiene su widget activado. Un administrador puede hacerlo en Ajustes del servidor"
        unknown="Ningún servidor con este identificador" busy="Discord no responde por ahora"
        words='{"online":"en línea","voice":"en voz","open":"Abrir","join":"Invitar"}' ;;
    *)  wrong="Paste the ID of the server, or a link to it, in the options of the widget"
        off="This server has not turned its widget on. An administrator can, in Server Settings"
        unknown="No server with this ID" busy="Discord does not answer for now"
        words='{"online":"online","voice":"in voice","open":"Open","join":"Invite"}' ;;
esac

fail() { echo "$1" >&2; exit 1; }

# The first long number: a link holds the server, then the channel.
[[ $SERVER =~ [0-9]{17,20} ]] || fail "$wrong"
SERVER=${BASH_REMATCH[0]}

data=$(curl -s --max-time 8 -w '\n%{http_code}' "https://discord.com/api/v10/guilds/$SERVER/widget.json") || fail "$busy"
case ${data##*$'\n'} in
    200) data=${data%$'\n'*} ;;
    403) fail "$off" ;;
    404) fail "$unknown" ;;
    *) fail "$busy" ;;
esac

jq --argjson w "$words" --arg show "$SHOW" '
def tint: { online: "green", idle: "yellow", dnd: "red" }[.status] // "white";
.id as $id | .members as $members
| [$members[] | select(.channel_id != null)] as $talking
| {
    title: .name, icon: "gamecontroller.fill", color: "indigo",
    value: .presence_count,
    caption: ($w.online + (if ($talking | length) > 0 then " · \($talking | length) \($w.voice)" else "" end)),
    rows: ([
        (.channels | sort_by(.position)[] | . as $channel
            | [$talking[] | select(.channel_id == $channel.id).username] | select(length > 0)
            | { label: $channel.name, icon: "speaker.wave.2.fill", color: "green", value: join(", "),
                url: "https://discord.com/channels/\($id)/\($channel.id)" }),
        # Those doing something first.
        (if $show == "voice" then empty else
            $members | map(select(.channel_id == null)) | sort_by(.activity == null)[]
            | { label: .username, icon: "circle.fill", color: tint } + (if .activity then { value: .activity.name } else {} end)
        end)
    ] | .[:20]),
    buttons: ([{ title: $w.open, url: "https://discord.com/channels/\($id)" }]
        + (if .instant_invite then [{ title: $w.join, url: .instant_invite }] else [] end)),
    refresh: 300
}' <<< "$data"

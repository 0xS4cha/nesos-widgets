#!/bin/bash
# How much of your Claude Code and Codex limits is used. It contacts nothing and reads no key.
# Codex writes its limits in the files of its sessions, in ~/.codex/sessions.
# Claude Code only gives them to its status line. "Connect" makes this script that status line, in
# ~/.claude/settings.json: it then keeps the limits, and only them, in ~/.claude/nesos-limits.json.
export LC_ALL=en_US.UTF-8
alert=${NESOS_OPTION_ALERT:-90}
claude=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
codex=${CODEX_HOME:-$HOME/.codex}
settings=$claude/settings.json
limits=$claude/nesos-limits.json

# Claude Code runs this, with what it knows of the session as JSON. It shows the line printed here.
if [ "$1" = "statusline" ]; then
    input=$(cat)
    kept=$(jq -ce '.rate_limits | select(. != null) | {five_hour, seven_day}' <<< "$input" 2>/dev/null) &&
        printf '%s\n' "$kept" > "$limits.$$" && mv "$limits.$$" "$limits"
    jq -r '[.model.display_name, (.rate_limits.five_hour.used_percentage // empty | "5 h: \(round)%"),
        (.rate_limits.seven_day.used_percentage // empty | "7 d: \(round)%")] | map(select(. != null)) | join(" · ")' <<< "$input" 2>/dev/null
    exit 0
fi

script="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
# Without this file, once the widget is removed, the status line is empty.
line="[ ! -x '$script' ] || '$script' statusline"
current=$(jq -r '.statusLine.command // empty' "$settings" 2>/dev/null)
case $current in
    "") state=free ;;
    *"ai-limits.sh' statusline") state=connected ;;
    *) state=taken ;;
esac

# Writes in the file rather than replacing it, as it can be a link.
change() {
    local new
    [ -s "$settings" ] || echo '{}' > "$settings"
    new=$(jq "${@}" "$settings") || { echo "~/.claude/settings.json is not valid JSON" >&2; exit 1; }
    cp "$settings" "$settings.nesos-limits-backup" && printf '%s\n' "$new" > "$settings"
}
if [ "$1" = "connect" ] && [ $state = free ] && [ -d "$claude" ]; then
    change --arg line "$line" '.statusLine = {type: "command", command: $line}' && state=connected
elif [ "$1" = "disconnect" ] && [ $state = connected ]; then
    change 'del(.statusLine)' && rm -f "$limits" && state=free
fi
[ -d "$claude" ] || state=none

# The last limits Codex noted, in one of its five latest sessions.
seen=null
while IFS= read -r file; do
    found=$(tail -c 2000000 "$file" | grep '"token_count"' | jq -Rc 'fromjson? | .payload.rate_limits | select(.primary != null or .secondary != null)' 2>/dev/null | tail -1)
    [ -n "$found" ] && seen=$found && break
done < <(find "$codex/sessions" -name '*.jsonl' -mtime -8 -print0 2>/dev/null | xargs -0 ls -t 2>/dev/null | head -5)
mine=null
[ $state = none ] || mine=$(jq -c . "$limits" 2>/dev/null) || mine=null

jq -n --argjson claude "${mine:-null}" --argjson codex "$seen" --arg state $state --arg language "$NESOS_LANGUAGE" --arg alert "$alert" '
({
  fr: {title: "Limites IA", left: "retour à zéro", at: "à", days: ["dim.", "lun.", "mar.", "mer.", "jeu.", "ven.", "sam."], h: "h", d: "j", percent: " %",
    connect: "Relier Claude Code", disconnect: "Délier Claude Code", used: "utilisés",
    none: "Ni Claude Code ni Codex sur ce Mac.", wait: "Rien pour le moment. Envoie un message dans Claude Code ou Codex.",
    free: "Relie Claude Code pour voir ses limites : ce widget devient sa ligne d’état.",
    taken: "Claude Code a déjà une ligne d’état. Ce widget ne la remplace pas."},
  es: {title: "Límites de IA", left: "se reinicia", at: "a las", days: ["dom", "lun", "mar", "mié", "jue", "vie", "sáb"], h: "h", d: "d", percent: " %",
    connect: "Conectar Claude Code", disconnect: "Desconectar Claude Code", used: "usado",
    none: "Ni Claude Code ni Codex en este Mac.", wait: "Nada por ahora. Envía un mensaje en Claude Code o Codex.",
    free: "Conecta Claude Code para ver sus límites: este widget será su línea de estado.",
    taken: "Claude Code ya tiene una línea de estado. Este widget no la cambia."}
}[$language] // {title: "AI limits", left: "resets", at: "at", days: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], h: "h", d: "d", percent: "%",
    connect: "Connect Claude Code", disconnect: "Disconnect Claude Code", used: "used",
    none: "No Claude Code or Codex on this Mac.", wait: "Nothing yet. Send a message in Claude Code or Codex.",
    free: "Connect Claude Code to see its limits: this widget becomes its status line.",
    taken: "Claude Code already has a status line. This widget leaves it alone."}) as $t
| def span: if . == null then "" elif . >= 1440 then " · \(. / 1440 | round) \($t.d)" else " · \(. / 60 | round) \($t.h)" end;
  def moment: if . == null then "" else localtime as $day
    | (if . - now > 72000 then "\($t.days[$day | strftime("%w") | tonumber]) " else "" end) + "\($t.at) \($day | strftime("%H:%M"))" end;
  def tint: if . >= 90 then "red" elif . >= 70 then "orange" else "green" end;
  # A window that ended starts again from zero.
  def window($name; $id; $used; $minutes; $end): if $used == null then empty else
    ($end != null and $end <= now) as $over
    | {label: "\($name)\($minutes | span)", id: "\($id):\($end)", used: (if $over then 0 else $used end), end: (if $over then null else $end end)} end;
  [window("Claude Code"; "claude-5h"; $claude.five_hour.used_percentage; 300; $claude.five_hour.resets_at),
   window("Claude Code"; "claude-7d"; $claude.seven_day.used_percentage; 10080; $claude.seven_day.resets_at),
   window("Codex"; "codex-1"; $codex.primary.used_percent; $codex.primary.window_minutes; $codex.primary.resets_at),
   window("Codex"; "codex-2"; $codex.secondary.used_percent; $codex.secondary.window_minutes; $codex.secondary.resets_at)] as $all
| ($all | max_by(.used)) as $top
| (if $state == "free" and $claude == null then $t.free elif $state == "taken" and $claude == null then $t.taken
   elif $all != [] then null elif $state == "none" and $codex == null then $t.none else $t.wait end) as $text
| {title: $t.title, icon: "gauge.with.dots.needle.67percent", color: ($top.used // 0 | tint), refresh: 60,
   alerts: [($alert | tonumber? // 101) as $limit | $all[] | select(.used >= $limit)
     | {id, title: "\(.label): \(.used | round)\($t.percent)", text: "\($t.left) \(.end | moment)", color: "red"}]}
+ (if $top then {value: "\($top.used | round)\($t.percent)", compact: "\($top.used | round)%", progress: ([$top.used / 100, 1] | min),
     caption: ($top.label + (if $top.end then ", \($t.left) \($top.end | moment)" else "" end)),
     rows: ($all | map({label, icon: (if .label | startswith("Codex") then "chevron.left.forwardslash.chevron.right" else "sparkle" end),
       color: (.used | tint), progress: ([.used / 100, 1] | min), value: "\(.used | round)\($t.percent)"}))} else {} end)
+ (if $text then {text: $text} else {} end)
+ (if $state == "free" then {buttons: [{title: $t.connect, action: "connect"}]}
   elif $state == "connected" then {buttons: [{title: $t.disconnect, action: "disconnect"}]} else {} end)'

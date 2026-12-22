#!/bin/bash
# Weather from https://open-meteo.com, free and without an account.
# It receives the name of the city below, then its coordinates, and nothing else.
CITY=${NESOS_OPTION_CITY:-Paris}
UNIT=${NESOS_OPTION_UNIT:-celsius}

case $NESOS_LANGUAGE in
    fr) missing="Ville introuvable" words='["Dégagé","Peu nuageux","Nuageux","Brouillard","Pluie","Neige","Orage","Max","Min","Pluie","Vent"]' ;;
    es) missing="No se encontró la ciudad" words='["Despejado","Poco nuboso","Nublado","Niebla","Lluvia","Nieve","Tormenta","Máx.","Mín.","Lluvia","Viento"]' ;;
    *) missing="City not found" words='["Clear","Partly cloudy","Cloudy","Fog","Rain","Snow","Storm","High","Low","Rain","Wind"]' ;;
esac

export LC_ALL=C
place=$(curl -fsS --max-time 4 --get "https://geocoding-api.open-meteo.com/v1/search" --data "count=1" \
    --data-urlencode "language=${NESOS_LANGUAGE:-en}" --data-urlencode "name=$CITY") || exit 1
read -r latitude longitude city < <(echo "$place" | jq -r '.results[0] // empty | "\(.latitude) \(.longitude) \(.name)"')
if [ -z "$latitude" ]; then
    echo "$missing: $CITY" >&2
    exit 1
fi

url="https://api.open-meteo.com/v1/forecast?latitude=$latitude&longitude=$longitude&temperature_unit=$UNIT"
url="$url&current=temperature_2m,wind_speed_10m,weather_code&hourly=temperature_2m,precipitation_probability"
url="$url&forecast_hours=24&timezone=auto"
data=$(curl -fsS --max-time 5 "$url") || exit 1

echo "$data" | jq --arg city "$city" --argjson words "$words" '
def sky: if . == 0 then [$words[0], "sun.max.fill"]
  elif . <= 2 then [$words[1], "cloud.sun.fill"]
  elif . == 3 then [$words[2], "cloud.fill"]
  elif . <= 48 then [$words[3], "cloud.fog.fill"]
  elif . <= 67 or (. >= 80 and . <= 82) then [$words[4], "cloud.rain.fill"]
  elif . <= 86 then [$words[5], "cloud.snow.fill"]
  else [$words[6], "cloud.bolt.rain.fill"] end;
(.current.weather_code | sky) as $sky | {
  title: $city, icon: $sky[1], color: "cyan",
  value: "\(.current.temperature_2m | round)°", caption: $sky[0],
  chart: .hourly.temperature_2m,
  rows: [
    { icon: "thermometer.high", label: $words[7], value: "\(.hourly.temperature_2m | max | round)°" },
    { icon: "thermometer.low", label: $words[8], value: "\(.hourly.temperature_2m | min | round)°" },
    { icon: "umbrella.fill", label: $words[9], value: "\(.hourly.precipitation_probability | max)%" },
    { icon: "wind", label: $words[10], value: "\(.current.wind_speed_10m | round) km/h" }
  ],
  refresh: 1800
}'

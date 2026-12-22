#!/bin/bash
# Prices from https://www.coingecko.com. The ids are in the address of each coin's page.
COINS="bitcoin,ethereum,solana"
CURRENCY="usd"

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) period="7 derniers jours" ;;
    es) period="últimos 7 días" ;;
    *) period="last 7 days" ;;
esac

data=$(curl -fsS --max-time 8 "https://api.coingecko.com/api/v3/coins/markets?vs_currency=$CURRENCY&ids=$COINS&sparkline=true") || exit 1

echo "$data" | jq --arg period "$period" '
def price: if . >= 100 then round else (. * 100 | round / 100) end;
def change: (.price_change_percentage_24h // 0) * 10 | round / 10;
{
  title: "Crypto", icon: "bitcoinsign.circle.fill", color: "orange",
  value: (.[0].current_price | price), caption: "\(.[0].name), \($period)",
  chart: .[0].sparkline_in_7d.price,
  rows: map({
    label: .name, value: "\(.current_price | price)  \(if change > 0 then "+" else "" end)\(change)%",
    color: (if change < 0 then "red" else "green" end),
    url: "https://www.coingecko.com/en/coins/\(.id)"
  }),
  refresh: 300
}'

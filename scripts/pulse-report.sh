#!/usr/bin/env bash

set -euo pipefail

# 1. List the URLs to report on
# 2. Work out "24 hours ago" in the same format as check_at
# 3. Print the report header
# 4. Start a flag: assume all sites are up
# 5. For each URL:
#    5a. Ask DynamoDB for this URL's checks since 24h ago, save the answer
#    5b. Count how many checks there were
#    5c. If there were none: say "no data", lower the flag, skip to the next URL
#    5d. Count how many had status 200
#    5e. Work out the uptime %
#    5f. Work out the average latency
#    5g. Print this URL's lines
#    5h. If uptime is below 100: lower the flag
# 6. Exit 0 if the flag is still up, otherwise exit 1


# 1. List the URLs to report on
urls=(
  "https://main.dcp0uytmjyiut.amplifyapp.com"
  "https://www.google.com"
)

# 2. Work out "24 hours ago" in the same format as check_at
since=$(date -u -d '24 hours ago' +%Y-%m-%dT%H:%M:%S)       # B1

# 3. Print the report header
echo "📊 Pulse report: last 24 hours"
echo ""

# 4. Start a flag: assume all sites are up
all_up=1                                                     # B2

# 5. For each URL:
for url in "${urls[@]}"; do                                             # B3

  # 5a. Ask DynamoDB for this URL's checks since 24h ago, save the answer
  values=$(jq -n --arg url "$url" --arg since "$since" \
    '{":url": {S: $url}, ":since": {S: $since}}')
  result=$(aws dynamodb query \
    --table-name pulse-check \
    --key-condition-expression "#u = :url AND check_at > :since" \
    --expression-attribute-names '{"#u": "url"}' \
    --expression-attribute-values "$values")

  # 5b. Count how many checks there were
  total=$(echo "$result" | jq '.Items | length')                           # B4

  # 5c. If there were none: say "no data", lower the flag, skip to the next URL
  if [[ "$total" -eq  0 ]]; then                                # B5
    echo "$url"
    echo "  no data in the last 24 hours"
    echo ""
    all_up=0                                                 # B6
    continue                                                        # B7
  fi

  # 5d. Count how many had status 200
  up=$(echo "$result" | jq '[.Items[] | select(.status.N == "200")] | length')   # B8

  # 5e. Work out the uptime %
  uptime=$(( up * 100 / total ))                                            # B9

  # 5f. Work out the average latency
  avg=$(echo "$result" | jq '[.Items[].latency_ms.N | tonumber] | add / length | floor')

  # 5g. Print this URL's lines
  echo "$url"
  echo "  checks: $total   up: $up   uptime: ${uptime}%   avg latency: ${avg}ms"
  echo ""

  # 5h. If uptime is below 100: lower the flag
  if [[ "$uptime" -lt  100 ]]; then all_up=0; fi                # B10

done

# 6. Exit 0 if the flag is still up, otherwise exit 1
if [[ "$all_up" -eq 1 ]]; then
  echo "✅ All sites fully up"
  exit 0                                                     # B11
else
  echo "❌ At least one site had problems"
  exit 1
fi

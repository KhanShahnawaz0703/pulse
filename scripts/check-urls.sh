#!/usr/bin/env bash

set -euo pipefail

down=()

while IFS= read -r line;
do code=$(curl -s -o /dev/null -w "%{http_code}" "$line" || true); echo "$code $line";
if [[ "$code" != "200" ]]; then down+=("$line"); fi
done < ../urls.txt

if [[ "${#down[@]}" -gt 0 ]]; then
echo "${#down[@]} sites are down"
for summary in "${down[@]}"; do echo "These sites are down: $summary"; done; exit 1 ; else echo "All sites are up!"; exit 0; fi

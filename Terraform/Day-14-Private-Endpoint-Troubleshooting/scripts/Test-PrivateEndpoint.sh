#!/usr/bin/env bash
set -Eeuo pipefail
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" || $# -lt 1 || $# -gt 3 ]]; then
 echo "Usage: $0 <fqdn> [expected-private-ip] [port]"
 echo "Optional Azure check: set AZURE_RESOURCE_GROUP and AZURE_PRIVATE_ENDPOINT_NAME"
 [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && exit 0
 exit 2
fi
FQDN="$1"; EXPECTED="${2:-}"; PORT="${3:-443}"; FAILED=0
is_private() {
 local ip="$1" a b
 IFS='.' read -r a b _ <<< "$ip"
 [[ "$a" == "10" ]] || [[ "$a" == "172" && "$b" -ge 16 && "$b" -le 31 ]] || [[ "$a" == "192" && "$b" == "168" ]]
}
command -v getent >/dev/null || { echo 'getent is required' >&2; exit 1; }
mapfile -t IPS < <(getent ahostsv4 "$FQDN" | awk '{print $1}' | sort -u)
(("${#IPS[@]}" > 0)) || { echo 'DNS returned no IPv4 addresses' >&2; FAILED=1; }
PRIVATE=()
for ip in "${IPS[@]}"; do is_private "$ip" && PRIVATE+=("$ip"); done
if (("${#PRIVATE[@]}" == 0)); then echo "No RFC1918 private IP found: ${IPS[*]:-none}" >&2; FAILED=1; else echo "Private IP result: ${PRIVATE[*]}"; fi
if [[ -n "$EXPECTED" ]] && [[ ! " ${PRIVATE[*]} " =~ " $EXPECTED " ]]; then echo "Expected IP $EXPECTED not returned" >&2; FAILED=1; fi
TARGETS=("${PRIVATE[@]}")
(("${#TARGETS[@]}" > 0)) || TARGETS=("${IPS[@]}")
if ! command -v nc >/dev/null; then echo 'nc is required for TCP test' >&2; FAILED=1
else
 for ip in "${TARGETS[@]}"; do
  if nc -z -w 5 "$ip" "$PORT"; then echo "TCP $ip:$PORT succeeded"; else echo "TCP $ip:$PORT failed" >&2; FAILED=1; fi
 done
fi
if [[ -n "${AZURE_RESOURCE_GROUP:-}" || -n "${AZURE_PRIVATE_ENDPOINT_NAME:-}" ]]; then
 if [[ -z "${AZURE_RESOURCE_GROUP:-}" || -z "${AZURE_PRIVATE_ENDPOINT_NAME:-}" ]]; then echo 'Set both Azure environment variables' >&2; FAILED=1
 elif ! command -v az >/dev/null || ! command -v jq >/dev/null; then echo 'Azure CLI and jq are required for Azure state check' >&2; FAILED=1
 elif ! JSON=$(az network private-endpoint show --name "$AZURE_PRIVATE_ENDPOINT_NAME" --resource-group "$AZURE_RESOURCE_GROUP" --query "{provisioningState:provisioningState,connections:privateLinkServiceConnections[].privateLinkServiceConnectionState.status,manualConnections:manualPrivateLinkServiceConnections[].privateLinkServiceConnectionState.status}" --output json); then echo 'Azure CLI query failed; check login, subscription and Reader access' >&2; FAILED=1
 else
  STATE=$(jq -r '.provisioningState // "unknown"' <<< "$JSON")
  mapfile -t CONNECTIONS < <(jq -r '(.connections[]?, .manualConnections[]?) | select(. != null and . != "")' <<< "$JSON")
  echo "Provisioning: $STATE; connection state(s): ${CONNECTIONS[*]:-none}"
  if [[ "$STATE" != 'Succeeded' ]] || (("${#CONNECTIONS[@]}" == 0)); then FAILED=1
  else for state in "${CONNECTIONS[@]}"; do [[ "$state" == 'Approved' ]] || FAILED=1; done; fi
 fi
else echo 'Azure CLI check skipped; set both optional Azure environment variables to enable it'; fi
((FAILED == 0)) || { echo 'Private Endpoint validation found failures' >&2; exit 1; }
echo 'Private Endpoint checks completed successfully'

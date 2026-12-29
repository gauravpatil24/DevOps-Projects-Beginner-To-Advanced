# Day 14: Azure Private Endpoint troubleshooting and validation

## Why this lab?

Days 06–08 built an Azure Storage Blob Private Endpoint and private DNS integration. Day 09 applied the pattern to Key Vault. This lab focuses on diagnosing why a workload cannot reach a service even though a Private Endpoint exists.

The scripts do not deploy or modify Azure resources. They perform read-only DNS, TCP and optional Azure CLI checks from the machine where they run.

## Checks included

1. Resolve the normal service hostname and identify RFC1918 private IPv4 results.
2. Optionally compare the DNS answer with the expected endpoint IP.
3. Test TCP connectivity on port 443 (or a supplied port).
4. Optionally query the Azure control plane for endpoint provisioning and connection approval state.

DNS, network reachability and Azure connection state are separate checks. The scripts do not test application authentication, TLS certificate validation, or data-plane RBAC.

## Files

~~~text
Day-14-Private-Endpoint-Troubleshooting/
|-- README.md
|-- scripts/
|   |-- Test-PrivateEndpoint.ps1
|   |-- Test-PrivateEndpoint.sh
|-- examples/
|   |-- expected-dns-output.md
~~~

## Prerequisites

- Run from the VM, self-hosted agent, or connected host whose access path you want to diagnose.
- PowerShell 7 for the PowerShell script.
- Linux with getent and nc for the Bash script.
- Optional Azure CLI login to the correct subscription with Reader access to the endpoint.
- Optional jq for the Bash Azure CLI check.

Use the normal service FQDN, not the privatelink hostname. Examples: mystorage.blob.core.windows.net or myvault.vault.azure.net.

## Run PowerShell

~~~powershell
./scripts/Test-PrivateEndpoint.ps1 -Fqdn "mystorage.blob.core.windows.net"
./scripts/Test-PrivateEndpoint.ps1 -Fqdn "myvault.vault.azure.net" -ExpectedPrivateIp "10.20.3.4" -Port 443
~~~

The IP above is illustrative. Use the address assigned to your endpoint.

To enable the optional Azure control-plane check:

~~~powershell
$env:AZURE_RESOURCE_GROUP = "rg-example"
$env:AZURE_PRIVATE_ENDPOINT_NAME = "pe-example"
./scripts/Test-PrivateEndpoint.ps1 -Fqdn "myvault.vault.azure.net"
~~~

## Run Bash

~~~bash
chmod +x scripts/Test-PrivateEndpoint.sh
./scripts/Test-PrivateEndpoint.sh mystorage.blob.core.windows.net
./scripts/Test-PrivateEndpoint.sh myvault.vault.azure.net 10.20.3.4 443
~~~

Optional Azure CLI check:

~~~bash
export AZURE_RESOURCE_GROUP="rg-example"
export AZURE_PRIVATE_ENDPOINT_NAME="pe-example"
./scripts/Test-PrivateEndpoint.sh myvault.vault.azure.net
~~~

The scripts never create, approve, delete, or change Private Endpoint resources.

## Interpret the results

### DNS returns a public IP

Check the Private DNS zone group, the zone's A record, VNet link, client resolver and custom DNS forwarding. A VNet link alone does not configure custom DNS servers to forward queries to Azure Private DNS. Use an appropriate forwarding path, such as Azure DNS Private Resolver.

### DNS returns a private IP but TCP fails

Check route tables, VNet peering, VPN or ExpressRoute connectivity, NSGs, firewalls, network virtual appliances and endpoint subnet/IP configuration. Run the test from the actual workload network.

### TCP works but the application still fails

The scripts have not proven TLS, service health, identity or authorization. Check certificate validation, service health, Entra ID token acquisition and the required service data-plane role. Private connectivity does not grant data access.

### Azure connection is not Approved

Inspect the Private Endpoint connection on the target Azure resource. Pending or rejected requests may require approval by the resource owner. These scripts only report state; they do not approve connections.

## Troubleshooting flow

~~~mermaid
flowchart TD
 A["Run from workload host"] --> B["Resolve normal service FQDN"]
 B --> C{"Final address private?"}
 C -->|No| D["Check private DNS, zone group, VNet link and forwarding"]
 C -->|Yes| E["Test TCP 443"]
 E --> F{"TCP reachable?"}
 F -->|No| G["Check route, peering, NSG, firewall and NVA"]
 F -->|Yes| H["Check endpoint provisioning and approval"]
 H --> I{"Approved and Succeeded?"}
 I -->|No| J["Investigate target resource connection state"]
 I -->|Yes| K["Test TLS, service health, identity and RBAC"]
~~~

## Limits

- A private DNS answer does not prove network reachability.
- A TCP handshake does not prove the service accepted the request.
- An Approved connection does not grant data-plane permissions.
- A successful test from one client does not prove every client uses the same DNS resolver and route.
- RFC1918 classification only identifies a private address range; compare the result with the endpoint's actual IP.

## Clean-up

No Azure resources are created, so there is nothing to destroy. Optional Azure CLI calls are read-only.

## Official references

- https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-overview
- https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-dns
- https://learn.microsoft.com/en-us/azure/private-link/troubleshoot-private-endpoint-connectivity
- https://learn.microsoft.com/en-us/cli/azure/network/private-endpoint
- https://learn.microsoft.com/en-us/azure/dns/dns-private-resolver-overview

# Day 15–16: Azure SQL private connectivity with Terraform

## Goal

Build an Azure SQL logical server and database, then connect the SQL server to an existing Azure Virtual Network through a Private Endpoint.

The work is split into two stages:

- **Day 15 — SQL foundation:** create the SQL logical server and database with public network access disabled.
- **Day 16 — Private connectivity:** create the SQL Private Endpoint, Private DNS zone and VNet link, then validate DNS and TCP connectivity.

## Architecture

```mermaid
flowchart LR
  subgraph VNET["Existing VNet: vnet-dev"]
    SUBNET["snet-private-endpoints"]
    PE["SQL Private Endpoint<br/>Private IP"]
    SUBNET --> PE
    CLIENT["Workload / VM"] --> DNS["Private DNS resolution"]
    DNS --> PE
  end
  SQL["Azure SQL logical server<br/>Public network access: Disabled"] --> PE
  PE -. "Private Link subresource: sqlServer" .-> SQL
  ZONE["privatelink.database.windows.net"] -. "VNet link + zone group" .-> DNS
  SQL --> DB["Azure SQL database"]
```

The endpoint is created in the existing dedicated Private Endpoint subnet. The SQL Private DNS zone is linked to the existing VNet. The DNS zone group associates the zone with the endpoint and lets Azure manage the endpoint's DNS record.

## Prerequisites

- Terraform 1.11 or later.
- AzureRM provider version allowed by `versions.tf` (5.14.x).
- Azure CLI installed and authenticated.
- An Azure subscription with the `Microsoft.Sql` resource provider registered.
- Permissions to create SQL resources, Private Endpoints, Private DNS zones and VNet links in the target Resource Group.
- Existing Resource Group `rg-terraform-modules-dev`.
- Existing VNet `vnet-dev`.
- Existing subnet `snet-private-endpoints` (created in the earlier Storage Private Endpoint project).
- A globally unique SQL logical server name.

The subnet must be dedicated for Private Endpoints and have Private Endpoint network policies disabled. The earlier Day 06 project configures this subnet with `private_endpoint_network_policies = "Disabled"`.

Sign in and confirm the subscription:

```bash
az login
az account show --output table
```

If required, select the correct subscription:

```bash
az account set --subscription "<subscription-id>"
```

## Files

| File | Purpose |
|---|---|
| `versions.tf` | Terraform and AzureRM provider version constraints |
| `providers.tf` | AzureRM provider configuration |
| `variables.tf` | SQL, VNet and subnet inputs |
| `main.tf` | Existing Resource Group lookup, SQL server and database |
| `private-endpoint.tf` | Reads the existing VNet/subnet and creates the SQL Private Endpoint |
| `private-dns.tf` | SQL Private DNS zone and VNet link |
| `outputs.tf` | SQL resource, endpoint, private IP and connection status |
| `terraform.tfvars.example` | Non-secret example values |

## Day 15 — Create the SQL foundation

If you have not completed the SQL foundation yet, configure the example values:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Update `sql_server_name` to a globally unique name. Keep credentials out of the file.

Set the SQL administrator password through the ephemeral environment variable.

PowerShell:

```powershell
$securePassword = Read-Host "Enter SQL administrator password" -AsSecureString
$env:TF_VAR_sql_admin_password = [System.Net.NetworkCredential]::new("", $securePassword).Password
Remove-Variable securePassword
```

Bash:

```bash
read -s -p "Enter SQL administrator password: " TF_VAR_sql_admin_password
export TF_VAR_sql_admin_password
echo
```

The SQL password variable is ephemeral and is passed to AzureRM's write-only password argument. Terraform 1.11 or later is required so the password is not persisted in state or saved plan files. State files can still contain other sensitive infrastructure metadata and must be protected.

## Day 16 — Create the Private Endpoint and DNS integration

### 1. Confirm the existing network

The Terraform configuration reads, but does not recreate or modify, the existing VNet and subnet:

- VNet: `vnet-dev`
- Private Endpoint subnet: `snet-private-endpoints`

If your names differ, update `virtual_network_name` and `private_endpoint_subnet_name` in `terraform.tfvars`. The default values match the earlier network lab.

### 2. Understand the Private Endpoint configuration

The key part of `private-endpoint.tf` is:

```hcl
private_service_connection {
  name                           = "psc-${var.sql_server_name}"
  private_connection_resource_id = azurerm_mssql_server.sql.id
  subresource_names              = ["sqlServer"]
  is_manual_connection           = false
}
```

The Private Endpoint targets the **SQL logical server resource ID**, not the individual database ID. The `sqlServer` subresource is the SQL Private Link group ID.

### 3. Understand the private DNS configuration

The private DNS zone is:

```text
privatelink.database.windows.net
```

The VNet link makes the private zone resolvable through the VNet's Azure DNS resolution path. The Private DNS zone group on the endpoint associates the zone and lets Azure maintain the relevant record.

Do not create a duplicate manual A record for the same endpoint when using the zone group.

### 4. Review and apply the Terraform plan

**Important:** Run Terraform from this Day 15 project directory, using the same Terraform state and backend used to create the SQL server. Do not start a new state in a different folder for Day 16. The endpoint references the SQL server resource in this configuration, and the network is read using data sources.

Run:

```bash
terraform fmt -recursive
terraform init
terraform validate
terraform plan -out=tfplan
```

Review the plan carefully. If the Day 15 SQL resources already exist in this state, the plan should add:

- One data lookup for the existing VNet and subnet (read-only).
- One SQL Private Endpoint.
- One SQL Private DNS zone.
- One Private DNS VNet link.
- One Private DNS zone group associated with the endpoint.
- The additional outputs.

It should **not** recreate the SQL server, SQL database, VNet or subnet.

Apply only after reviewing the plan:

```bash
terraform apply tfplan
```

### 5. Verify Terraform outputs

```bash
terraform output sql_server_fqdn
terraform output sql_private_endpoint_ip
terraform output sql_private_endpoint_connection_status
terraform output sql_private_endpoint_id
terraform output sql_private_dns_zone_id
terraform output sql_private_dns_vnet_link_id
```

The connection status should be `Approved`. The endpoint must also be provisioned successfully.

### 6. Verify from Azure CLI

Inspect the endpoint and its connection status:

```bash
az network private-endpoint show \
  --name "pe-<sql-server-name>" \
  --resource-group "rg-terraform-modules-dev" \
  --query "{name:name, subnet:subnet.id, provisioningState:provisioningState, connectionState:privateLinkServiceConnections[0].privateLinkServiceConnectionState.status}" \
  --output json
```

List the DNS records:

```bash
az network private-dns record-set a list \
  --resource-group "rg-terraform-modules-dev" \
  --zone-name "privatelink.database.windows.net" \
  --output table
```

Inspect the VNet link:

```bash
az network private-dns link vnet show \
  --resource-group "rg-terraform-modules-dev" \
  --zone-name "privatelink.database.windows.net" \
  --name "link-vnet-sql-private-dns" \
  --output json
```

## Validate DNS and connectivity from the VNet

Run these tests from a VM or workload connected to the linked VNet. A test from an unrelated home or office network does not prove the VNet's private DNS path is working.

### DNS lookup

Use the normal SQL server FQDN:

```powershell
nslookup <sql-server-name>.database.windows.net
```

The DNS response should follow the Azure SQL private-link CNAME path and ultimately return the Private Endpoint's private IP address. Compare the returned IP with:

```bash
terraform output sql_private_endpoint_ip
```

Do not configure applications to connect using the raw private IP or the `privatelink` hostname. Keep using the normal SQL FQDN so the SQL service's expected hostname and TLS behavior are preserved.

### TCP test

PowerShell:

```powershell
Test-NetConnection -ComputerName "<sql-server-name>.database.windows.net" -Port 1433
```

Linux:

```bash
nc -vz <sql-server-name>.database.windows.net 1433
```

A successful TCP test confirms that a TCP connection can be established to port 1433 from that test host. It does not prove SQL authentication, database permissions or query execution. Use a SQL client from the same VNet workload to test authentication and a simple query.

## Troubleshooting

| Symptom | What to investigate |
|---|---|
| Terraform cannot find the subnet | Confirm the VNet, Resource Group and subnet names; ensure the Day 06 network project was applied |
| Private Endpoint creation fails | Check subnet address capacity, network policies, permissions and target SQL server ID |
| Connection remains Pending | Inspect the Private Endpoint connection on the SQL server and confirm the target owner has approved it |
| DNS returns a public IP or no private IP | Check the DNS zone group, VNet link, client DNS resolver and any custom DNS forwarding |
| DNS returns the private IP but TCP 1433 fails | Check routes, VNet peering, VPN/ExpressRoute, NSGs, firewalls and network virtual appliances |
| TCP works but SQL login fails | Check SQL authentication, credentials, server firewall/network settings and database permissions |
| VM resolves DNS differently from another client | Confirm both clients use the intended VNet DNS path and resolver configuration |

**Custom DNS note:** A VNet link alone does not configure custom DNS servers to forward Azure private DNS queries. If the VNet uses custom DNS, configure an appropriate forwarding path, such as Azure DNS Private Resolver, for the relevant private namespace.

## Security and cost notes

- Public network access remains disabled on the SQL logical server.
- Do not enable public access as a shortcut for troubleshooting.
- Private connectivity does not grant database access; SQL authentication and database permissions still apply.
- The SQL database and Private Endpoint incur Azure charges. Check regional pricing and remove lab resources when finished.
- Do not commit `terraform.tfvars`, state files, saved plans, passwords or credentials.

## Clean up

Review the destroy plan carefully. This configuration manages the SQL server, database, Private Endpoint and SQL private DNS resources in the same Terraform state:

```bash
terraform plan -destroy
terraform destroy
```

The existing Resource Group, VNet and Private Endpoint subnet are data sources and are not deleted by this configuration. The SQL server and database created by Day 15 **will** be deleted by this destroy operation.

Remove the password from the current shell when finished:

PowerShell:

```powershell
Remove-Item Env:TF_VAR_sql_admin_password
```

Bash:

```bash
unset TF_VAR_sql_admin_password
```

## Official references

- [Microsoft — Create a Private Endpoint using Terraform](https://learn.microsoft.com/en-us/azure/private-link/create-private-endpoint-terraform)
- [Microsoft — Azure SQL Private Link](https://learn.microsoft.com/en-us/azure/azure-sql/database/private-endpoint-overview)
- [Microsoft — Private Endpoint DNS configuration](https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-dns)
- [HashiCorp — AzureRM Private Endpoint resource](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint)
- [HashiCorp — AzureRM Private DNS zone resource](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_dns_zone)

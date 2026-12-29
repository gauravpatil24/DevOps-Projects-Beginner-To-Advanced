# Day 17: Azure Private Endpoint manual approval with Terraform

## Goal

Create a Blob Private Endpoint request to an **existing** Storage Account and require the Storage Account owner to approve it separately.

This models a common enterprise arrangement:

- The consumer team can deploy networking resources and submit a connection request.
- The resource-owning team reviews the request and decides whether to approve or reject it.
- The consumer team verifies the connection after the owner responds.

This project reuses the Resource Group, Storage Account, VNet and dedicated Private Endpoint subnet from the earlier labs. It does not recreate those resources.

## Architecture

```mermaid
flowchart LR
  subgraph Consumer["Consumer team / Terraform"]
    VNet["Existing VNet + PE subnet"]
    PE["Blob Private Endpoint"]
    DNS["Private DNS zone + VNet link"]
    PE --> DNS
  end
  SA["Existing Storage Account"] -->|"Connection request: Pending"| PE
  Owner["Storage Account owner"] -->|"Approve or Reject"| SA
  Workload["Workload in linked VNet"] --> DNS
  DNS --> PE
  PE -->|"Traffic only after approval"| SA
```

## What this lab teaches

- Automatic versus manual Private Endpoint approval.
- The Terraform `is_manual_connection` and `request_message` arguments.
- How a resource owner reviews, approves or rejects a request.
- Why a private IP or DNS record does not prove that the connection is approved.
- How to validate DNS and TCP connectivity after approval.

## Prerequisites

- Terraform 1.11 or later.
- AzureRM provider version allowed by `versions.tf` (5.14.x).
- Azure CLI installed and authenticated.
- Permission to read the existing Storage Account, VNet and subnet, and create Private Endpoints and Private DNS resources.
- A Storage Account from the earlier Day 06 Blob Private Endpoint lab.
- Existing Resource Group: `rg-terraform-modules-dev`.
- Existing VNet: `vnet-dev`.
- Existing subnet: `snet-private-endpoints`.

The subnet must have Private Endpoint network policies disabled. The Storage Account must support the Blob subresource.

Sign in and check the subscription:

```bash
az login
az account show --output table
```

## Configure the lab

Copy the example file and update the Storage Account name to match the existing account:

PowerShell:

```powershell
Copy-Item terraform.tfvars.example terraform.tfvars
```

Bash:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Do not commit `terraform.tfvars`, state files or saved plans.

## Create the manual connection request

Run from this project directory:

```bash
terraform fmt -recursive
terraform init
terraform validate
terraform plan -out=tfplan
```

Review the plan. It should read the existing Storage Account, Resource Group, VNet and subnet, and create:

- One Blob Private Endpoint configured for manual approval.
- One Blob Private DNS zone.
- One VNet link.
- One DNS zone group.

It should **not** recreate the Storage Account, Resource Group, VNet or subnet.

Apply only after reviewing the plan:

```bash
terraform apply tfplan
```

The key configuration is:

```hcl
private_service_connection {
  name                           = "psc-${var.storage_account_name}-blob-manual"
  private_connection_resource_id = data.azurerm_storage_account.target.id
  subresource_names              = ["blob"]
  is_manual_connection           = true
  request_message                = var.request_message
}
```

With manual mode enabled, Azure submits a request for the target resource owner to review. The request normally remains `Pending` until the owner takes action.

## Resource owner: review and approve

The following commands are run by an identity with permission to manage Private Endpoint connections on the Storage Account.

Set the account name and Resource Group:

PowerShell:

```powershell
$storageAccount = "<storage-account-name>"
$resourceGroup = "rg-terraform-modules-dev"
```

Bash:

```bash
storageAccount="<storage-account-name>"
resourceGroup="rg-terraform-modules-dev"
```

List the connection requests:

```bash
az network private-endpoint-connection list --name "$storageAccount" --resource-group "$resourceGroup" --type Microsoft.Storage/storageAccounts --output table
```

Copy the resource ID of the request created by this lab. Confirm that it belongs to the expected endpoint before approving it.

Approve:

```bash
az network private-endpoint-connection approve --id "<private-endpoint-connection-resource-id>" --description "Approved after reviewing the application and network request."
```

If the request is not acceptable, the owner can reject it instead:

```bash
az network private-endpoint-connection reject --id "<private-endpoint-connection-resource-id>" --description "Rejected: request details need review."
```

Do not approve an unknown request just to make the lab succeed. The owner should validate the requesting endpoint and business purpose first.

## Consumer team: verify the result

List the connection again:

```bash
az network private-endpoint-connection list --name "$storageAccount" --resource-group "$resourceGroup" --type Microsoft.Storage/storageAccounts --output table
```

The expected state after approval is `Approved`. If it is `Pending`, wait for the resource owner. If it is `Rejected`, review the reason with the owner before creating a new request.

Inspect the endpoint:

```bash
az network private-endpoint show --name "pe-<storage-account-name>-blob-manual" --resource-group "$resourceGroup" --query "{name:name, provisioningState:provisioningState, subnet:subnet.id}" --output json
```

## Validate DNS and connectivity

Run these checks from a VM or workload that uses the linked VNet DNS path.

DNS lookup (use the normal Storage hostname):

```powershell
nslookup <storage-account-name>.blob.core.windows.net
```

The final answer should resolve to the Private Endpoint's private IP through the private DNS zone:

```text
privatelink.blob.core.windows.net
```

Do not configure applications to use the raw IP address or the `privatelink` hostname. Use the normal service FQDN.

Test TCP 443:

PowerShell:

```powershell
Test-NetConnection -ComputerName "<storage-account-name>.blob.core.windows.net" -Port 443
```

Linux:

```bash
nc -vz <storage-account-name>.blob.core.windows.net 443
```

A successful TCP test proves basic network reachability from that test host. It does not prove that the workload has Storage data-plane permissions. Test Blob access separately with the intended identity and least-privilege role.

## Troubleshooting

| Symptom | What to check |
|---|---|
| Terraform cannot find the Storage Account | Confirm the name, Resource Group and subscription |
| Endpoint request stays Pending | The resource owner has not approved or rejected it yet |
| Request is Rejected | Read the owner's response and confirm the correct target and business purpose |
| DNS returns a public IP | Check the DNS zone group, VNet link and custom DNS forwarding |
| DNS returns private IP but TCP 443 fails | Check routes, peering, NSGs, firewalls, VPN/ExpressRoute and network appliances |
| TCP works but Blob access fails | Check Entra ID identity, Storage Blob data role and application authentication |

**Important distinctions:**

- A Private Endpoint can have a private IP while its connection is still Pending or Rejected.
- A DNS record does not mean the owner has approved the request.
- An Approved connection does not automatically grant Blob data access.
- A successful TCP test does not prove authorization to read or write blobs.

If the VNet uses custom DNS servers, configure forwarding for the relevant Azure private DNS namespace (for example, through Azure DNS Private Resolver). A VNet link alone does not configure custom DNS forwarding.

## Clean up

Review the destroy plan:

```bash
terraform plan -destroy
terraform destroy
```

This configuration manages the Private Endpoint and the Blob Private DNS zone, VNet link and zone group. The existing Storage Account, Resource Group, VNet and subnet are data sources and are not deleted.

If the connection was approved, deleting the consumer Private Endpoint removes the connection from the provider side as part of Azure's lifecycle. Verify the connection list after cleanup.

## Official references

- [Microsoft — Manage private endpoint connections](https://learn.microsoft.com/en-us/azure/private-link/manage-private-endpoint)
- [Microsoft — Private Endpoint DNS configuration](https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-dns)
- [Microsoft — Azure CLI private endpoint connection commands](https://learn.microsoft.com/en-us/cli/azure/network/private-endpoint-connection)
- [HashiCorp — AzureRM Private Endpoint resource](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint)

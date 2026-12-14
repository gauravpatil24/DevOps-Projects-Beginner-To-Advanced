# Day 06–07: Azure Storage Private Endpoint with Terraform

## Project overview

This folder builds a private access path to an Azure Storage Account over an existing Azure Virtual Network. The work is split into three stages so each concept can be deployed and understood independently.

| Stage | What it builds |
|---|---|
| Day 06 | Reads the existing Resource Group and VNet, creates a dedicated subnet and a Storage Account with public network access disabled |
| Day 07 | Creates a Private Endpoint for the Storage Account's Blob service |
| Day 08 | Adds the private DNS zone, VNet link and DNS zone group, then validates name resolution |

## Architecture

The existing network uses Resource Group `rg-terraform-modules-dev`, VNet `vnet-dev`, and address space `10.20.0.0/16`. Existing subnets are `10.20.1.0/24` (app) and `10.20.2.0/24` (data). Day 06 adds `10.20.3.0/24` for Private Endpoints.

```mermaid
flowchart TB
  subgraph VNET["Existing VNet - 10.20.0.0/16"]
    APP["App subnet\n10.20.1.0/24"]
    DATA["Data subnet\n10.20.2.0/24"]
    PE_SUBNET["Private Endpoint subnet\n10.20.3.0/24"]
    PE["Blob Private Endpoint\nPrivate IP"]
    PE_SUBNET --> PE
  end
  SA["Azure Storage Account\nPublic network access: Disabled"]
  SA -->|"Private Link connection to blob subresource"| PE
  DNS["Private DNS zone\nprivatelink.blob.core.windows.net\nDay 08"]
  PE -. "DNS integration" .-> DNS
  DNS -. "VNet link" .-> VNET
```

**Traffic flow**

```mermaid
sequenceDiagram
  participant Client as Workload in VNet
  participant DNS as Private DNS (Day 08)
  participant PE as Private Endpoint IP
  participant Blob as Azure Blob Storage

  Client->>DNS: Resolve storageaccount.blob.core.windows.net
  DNS-->>Client: Return private endpoint IP
  Client->>PE: Connect over private IP
  PE->>Blob: Private Link connection
  Blob-->>Client: Blob service response
```

The sequence diagram represents the completed Day 08 design. After Day 07, the endpoint exists, but private DNS integration is not configured yet.

## Why use a Private Endpoint?

A Private Endpoint places a network interface with a private IP address in your VNet. It connects privately to a specific Azure service resource. In this project, the target subresource is `blob`.

- Public network access on the Storage Account remains disabled.
- The endpoint uses an IP from the dedicated subnet.
- The connection is scoped to the Blob service, not every Storage service.
- Private DNS is required so clients can resolve the normal Blob hostname to the private IP.

A Private Endpoint does not automatically configure private DNS. That is the focus of Day 08.

## Security settings from Day 06

| Setting | Configuration | Purpose |
|---|---|---|
| Public network access | Disabled | Blocks access through the Storage Account public endpoint |
| HTTPS only | Enabled | Requires encrypted transport |
| Minimum TLS | TLS 1.2 | Rejects older TLS versions |
| Blob public access | Disabled | Prevents anonymous public containers/blobs |
| Shared key access | Disabled | Encourages Microsoft Entra ID and Azure RBAC |

Because shared key authorization is disabled, use Microsoft Entra ID and an appropriate Blob data-plane RBAC role when accessing data.

## Prerequisites

- Azure subscription and permissions to read the existing VNet and create a subnet, Storage Account and Private Endpoint.
- Existing Resource Group and VNet from the Day 2 network project.
- Day 06 resources already applied: `snet-private-endpoints` and the Storage Account.
- Terraform 1.5+ and AzureRM provider 5.14.x.
- Azure CLI authentication.
- Continue using the same Terraform working directory and state created for Day 06. Do not discard the state between stages.

Authenticate and confirm the subscription:

```bash
az login
az account show --output table
az account set --subscription "<subscription-id>"
```

## Files

| File | Purpose |
|---|---|
| versions.tf | Terraform and AzureRM provider constraints |
| providers.tf | AzureRM provider |
| variables.tf | Network, subnet, Storage Account and tag inputs |
| main.tf | Reads existing network; creates subnet and Storage Account |
| private-endpoint.tf | Creates the Blob Private Endpoint |
| outputs.tf | Resource IDs, Blob endpoint and Private Endpoint IP |
| terraform.tfvars.example | Example input values |

## Day 06 — Prepare the Storage Account

If you have not completed Day 06, start here. Run from this directory:

```bash
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars and choose a globally unique Storage Account name.

terraform fmt -recursive
terraform init
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
```

The Storage Account name must be globally unique, 3–24 characters, and use lowercase letters and numbers only. Confirm that `10.20.3.0/24` is unused and does not overlap another subnet.

## Day 07 — Create the Blob Private Endpoint

The `private-endpoint.tf` resource uses the Storage Account ID and the dedicated subnet created in Day 06:

```hcl
resource "azurerm_private_endpoint" "storage_blob" {
  name                = "pe-${var.storage_account_name}-blob"
  location            = data.azurerm_resource_group.existing.location
  resource_group_name = data.azurerm_resource_group.existing.name
  subnet_id           = azurerm_subnet.private_endpoints.id

  private_service_connection {
    name                           = "psc-${var.storage_account_name}-blob"
    private_connection_resource_id = azurerm_storage_account.private.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  tags = var.tags
}
```

Run the checks and review the plan:

```bash
terraform fmt -recursive
terraform validate
terraform plan -out=tfplan
```

For an existing Day 06 state, the plan should add one Private Endpoint. It should not recreate the Resource Group, VNet, subnet or Storage Account.

Apply only after reviewing the plan:

```bash
terraform apply tfplan
```

## Verify the Private Endpoint

Display the endpoint's assigned private IP:

```bash
terraform output private_endpoint_private_ip
```

Inspect the endpoint and its connection state in Azure:

```bash
az network private-endpoint show \
  --name "pe-<your-storage-account-name>-blob" \
  --resource-group "rg-terraform-modules-dev" \
  --query "{name:name, subnet:subnet.id, connections:privateLinkServiceConnections[].privateLinkServiceConnectionState.status}" \
  --output json
```

The connection should be approved. If it is pending, check the approval workflow and the identity's permissions. The endpoint's network interface should have a private IP from `10.20.3.0/24`.

**DNS is not configured yet:** do not treat a failed hostname lookup from a VNet client as a Private Endpoint failure at this stage. Day 08 adds the private DNS zone and VNet integration. A successful endpoint deployment alone does not prove end-to-end DNS resolution.

## Troubleshooting

| Issue | What to check |
|---|---|
| Resource Group or VNet not found | Confirm the active subscription and resource names |
| Subnet not found | Apply Day 06 first and verify the subnet exists |
| Storage Account not found | Confirm Day 06 completed and the same Terraform state is being used |
| Private Endpoint connection pending | Check the connection state and required approval permissions |
| Authorization failure | Check Azure RBAC permissions for Storage and network resources |
| Blob hostname resolves publicly or does not resolve privately | Expected until Day 08 private DNS configuration is completed |
| Address allocation issue | Confirm the subnet has available IP addresses and the CIDR is correct |

## Interview questions

**What is an Azure Private Endpoint?**  
It is a network interface with a private IP in a VNet that connects privately to a supported Azure service.

**What is a subresource in a Private Endpoint?**  
It identifies the specific service component being connected to. Here, `blob` targets Blob Storage.

**Does creating a Private Endpoint configure DNS automatically?**  
No. Private DNS integration must also be configured so the service hostname resolves to the endpoint's private IP.

**What is the difference between a Service Endpoint and a Private Endpoint?**  
A Service Endpoint keeps the service on its public endpoint while extending VNet identity. A Private Endpoint provides a private IP in the VNet for the service.

**Why disable public network access on the Storage Account?**  
It blocks the public endpoint and requires clients to use an approved private connectivity path.

## Clean up

Review the destroy plan carefully before deleting anything:

```bash
terraform plan -destroy
terraform destroy
```

This configuration manages the subnet, Storage Account and Private Endpoint it creates. It only reads the existing Resource Group and VNet. Destroying this stage also removes the Day 06 resources managed by the same state.

## Official references

- https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-overview
- https://learn.microsoft.com/en-us/azure/storage/common/storage-private-endpoints
- https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security
- https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint
- https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account

---
**Day 07: Add an Azure Storage Blob Private Endpoint with Terraform**

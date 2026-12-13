# Day 06: Prepare Azure Storage for a Private Endpoint with Terraform

## Goal

This is the first contribution in a three-day Azure Private Endpoint project.

Today we reuse the existing network from Day 2, create a dedicated subnet for Private Endpoints, and provision a Storage Account with public network access disabled. Day 07 will add the Blob Private Endpoint. Day 08 will add private DNS and validate name resolution.

## Architecture

The existing network uses Resource Group `rg-terraform-modules-dev`, VNet `vnet-dev`, and address space `10.20.0.0/16`. Existing subnets are `10.20.1.0/24` (app) and `10.20.2.0/24` (data). This stage adds `10.20.3.0/24`.

```mermaid
flowchart TD
  RG[Existing Resource Group] --> VNET[Existing VNet 10.20.0.0/16]
  VNET --> APP[App subnet 10.20.1.0/24]
  VNET --> DATA[Data subnet 10.20.2.0/24]
  VNET --> PE[Private Endpoint subnet 10.20.3.0/24]
  SA[Storage Account - public access disabled] -. Day 07 .-> PEP[Blob Private Endpoint]
  PEP -. Day 08 .-> DNS[Private DNS zone and VNet link]
```

The diagram shows the target design. Only the subnet and Storage Account are created today.

## Why these settings?

| Setting | Configuration | Purpose |
|---|---|---|
| Public network access | Disabled | Block access through the public endpoint |
| HTTPS only | Enabled | Require encrypted transport |
| Minimum TLS | TLS 1.2 | Reject older TLS versions |
| Blob public access | Disabled | Prevent anonymous public containers/blobs |
| Shared key access | Disabled | Prefer Microsoft Entra ID and Azure RBAC |

Because shared key authorization is disabled, use Microsoft Entra ID and an appropriate Blob data-plane RBAC role when accessing data. The Storage Account is intentionally isolated at the end of Day 06; private connectivity is added in the next stages.

## Prerequisites

- Azure subscription and permissions to read the existing VNet and create a subnet and Storage Account.
- Existing Resource Group and VNet from Day 2.
- Confirm that `10.20.3.0/24` is unused and does not overlap another subnet.
- Terraform 1.5+ and AzureRM provider 5.14.x.
- Azure CLI authentication.

```bash
az login
az account show --output table
az account set --subscription "<subscription-id>"
```

## Files

| File | Purpose |
|---|---|
| versions.tf | Terraform and provider constraints |
| providers.tf | AzureRM provider |
| variables.tf | Network, subnet, Storage Account and tag inputs |
| main.tf | Reads existing network; creates subnet and Storage Account |
| outputs.tf | Resource IDs, name and Blob endpoint |
| terraform.tfvars.example | Example input values |

## Implementation notes

- The Resource Group and VNet are read with Terraform data sources. They are not recreated or brought under management by this project.
- The Storage Account name must be globally unique, 3-24 characters, and use lowercase letters and numbers only.
- The dedicated subnet uses `private_endpoint_network_policies = "Disabled"` for this Private Endpoint exercise.
- Confirm the subnet CIDR is available in the VNet before applying.
- The sample tfvars name is a placeholder; replace it locally.

## Run Terraform

Run from this directory:

```bash
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars and set a globally unique storage_account_name.

terraform fmt -recursive
terraform init
terraform validate
terraform plan -out=tfplan
```

Review the plan. It should read the existing Resource Group and VNet and create one subnet and one Storage Account. It should not recreate the VNet or Resource Group, and it should not create a Private Endpoint or DNS resources yet.

```bash
terraform apply tfplan
```

## Verify in Azure

```bash
az network vnet subnet show \
  --resource-group "rg-terraform-modules-dev" \
  --vnet-name "vnet-dev" \
  --name "snet-private-endpoints" \
  --output table
```

```bash
az storage account show \
  --resource-group "rg-terraform-modules-dev" \
  --name "<your-storage-account-name>" \
  --query "{name:name, publicNetworkAccess:publicNetworkAccess, httpsOnly:enableHttpsTrafficOnly, minTlsVersion:minimumTlsVersion}" \
  --output table
```

Public network access should show as disabled. Blob access from a public client is not expected to work yet; continue with the Private Endpoint and DNS stages.

## Clean up

If you are stopping after this exercise:

```bash
terraform destroy
```

Review the destroy plan. This configuration manages the subnet and Storage Account it creates; it only reads the existing Resource Group and VNet. If continuing to Day 07, keep the resources and state.

## Troubleshooting

| Issue | Check |
|---|---|
| Resource Group or VNet not found | Confirm subscription, names and Resource Group |
| Subnet address overlap | Select an unused CIDR inside the VNet |
| Storage Account name unavailable | Choose another globally unique lowercase name |
| Authorization failure | Check Azure RBAC for network and Storage operations |
| Blob access denied | Shared key is disabled; use Entra ID and the required data role |
| Public client cannot connect | Expected because public network access is disabled |

## Interview questions

**Why use data sources for the Resource Group and VNet?** They let Terraform read existing infrastructure without recreating or managing its lifecycle.

**Why use a dedicated Private Endpoint subnet?** It provides a clear location for endpoint IP allocation and network policy management.

**What happens when public network access is disabled on Storage?** The public endpoint is blocked; clients need a private connectivity path such as a Private Endpoint.

**Service Endpoint vs Private Endpoint?** A Service Endpoint keeps the service on its public endpoint while extending VNet identity. A Private Endpoint creates a private IP in the VNet for the service.

**Why disable shared key access?** It encourages identity-based authorization with Microsoft Entra ID and Azure RBAC rather than account keys.

## Official references

- https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-overview
- https://learn.microsoft.com/en-us/azure/storage/common/storage-private-endpoints
- https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security
- https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/subnet
- https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account

---
**Day 06: Prepare Azure Storage for a Private Endpoint with Terraform**

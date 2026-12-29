# Day 09: Azure Key Vault with Private Endpoint and RBAC

## What are we building?

This project applies the private connectivity pattern from the Azure Storage exercise to **Azure Key Vault**, a managed service for application secrets, keys and certificates.

We create a vault that uses Azure RBAC, disables public network access, and is reachable through a Private Endpoint and Private DNS. A supplied Microsoft Entra ID object receives the **Key Vault Secrets User** role at this vault's scope.

This project has its own Terraform state. It reads the existing Resource Group, VNet and Private Endpoint subnet; it does not manage or modify those shared network resources.

## 1. Architecture

Existing network:
- Resource Group: **rg-terraform-modules-dev**
- VNet: **vnet-dev** (10.20.0.0/16)
- Private Endpoint subnet: **snet-private-endpoints** (10.20.3.0/24)

~~~mermaid
flowchart TB
  subgraph VNET["Existing VNet - 10.20.0.0/16"]
    CLIENT["Application / VM"]
    DNS["Private DNS zone\nprivatelink.vaultcore.azure.net"]
    PE["Key Vault Private Endpoint\nPrivate IP"]
    CLIENT -->|"Resolve vault hostname"| DNS
    DNS -->|"Private IP"| PE
  end
  PE -->|"Private Link - vault subresource"| KV["Azure Key Vault\nRBAC enabled\nPublic access disabled"]
  ID["Microsoft Entra ID identity"] -->|"Key Vault Secrets User\nscoped to this vault"| KV
  PUBLIC["Public network"] -. "Blocked" .-> KV
~~~

**Request flow:** the workload requests the normal vault hostname, private DNS resolves it to the endpoint's private IP, and the workload connects privately. Key Vault separately evaluates the caller's Entra ID token and RBAC permissions.

Private connectivity and authorization are separate controls. A private route does not grant permission to read secrets, and an RBAC role does not bypass the network restriction.

## 2. Resources created

| Resource | Purpose |
|---|---|
| Azure Key Vault | Stores secrets, keys and certificates |
| Private Endpoint | Connects the vault subresource to the VNet |
| Private DNS zone | Hosts privatelink.vaultcore.azure.net |
| DNS VNet link | Makes the private zone available to the linked VNet |
| Private DNS zone group | Associates the DNS zone with the endpoint |
| Role assignment | Grants the supplied identity read access to secrets in this vault |

The existing Private Endpoint subnet is reused; no new subnet is created.

## 3. Security decisions

### RBAC and least privilege

The vault uses rbac_authorization_enabled = true. We assign **Key Vault Secrets User**, which allows reading secret contents but does not grant permission to create or delete secrets.

The identity running Terraform needs management permissions to create the vault and permission to create role assignments (for example, **Role Based Access Control Administrator** or **User Access Administrator** at an appropriate scope). These management permissions are separate from the data-plane role assigned to the workload identity.

### Public network access

public_network_access_enabled = false. Workloads must use an approved private network path. A machine outside the VNet or a connected network should not be expected to reach the vault.

### Soft delete and purge protection

This learning example sets soft-delete retention to 7 days and enables purge protection. **Purge protection cannot be disabled after it is enabled.** A deleted vault remains recoverable during its retention period and cannot be permanently purged before that period expires. Choose the retention period deliberately, especially in production.

### Terraform state

Do not store secret values in this project or commit real terraform.tfvars files. Terraform state can contain resource attributes and sensitive information. Use a protected remote backend with restricted access and encryption for team or production use.

## 4. Prerequisites

- Azure subscription and permissions to create Key Vault and network resources.
- Existing Resource Group, VNet and snet-private-endpoints from the earlier network projects.
- Terraform 1.5+ and AzureRM provider 5.14.x.
- Azure CLI authentication.
- A globally unique Key Vault name (3–24 characters; starts with a letter; letters, numbers and hyphens only; ends with a letter or number).
- Microsoft Entra object ID of the user, group or service principal receiving Key Vault Secrets User.

~~~bash
az login
az account show --output table
az account set --subscription "<subscription-id>"
~~~

For the signed-in user, retrieve the object ID with:

~~~bash
az ad signed-in-user show --query id --output tsv
~~~

For a service principal or group, retrieve its **object ID** from Microsoft Entra ID. Do not use an application/client ID where an object ID is required.

## 5. Folder structure

~~~text
Day-09-Azure-Key-Vault-Private-Endpoint/
|-- versions.tf
|-- providers.tf
|-- variables.tf
|-- main.tf
|-- private-endpoint.tf
|-- private-dns.tf
|-- role-assignments.tf
|-- outputs.tf
|-- terraform.tfvars.example
|-- README.md
~~~

| File | Purpose |
|---|---|
| versions.tf | Terraform and AzureRM provider constraints |
| providers.tf | AzureRM provider configuration |
| variables.tf | Resource names, identity and tags |
| main.tf | Reads existing network and creates Key Vault |
| private-endpoint.tf | Creates the Key Vault Private Endpoint |
| private-dns.tf | Creates the private DNS zone and VNet link |
| role-assignments.tf | Grants scoped Key Vault data-plane access |
| outputs.tf | Exposes vault, DNS and endpoint details |
| terraform.tfvars.example | Example input values |

## 6. Configure and deploy

Copy the example file, then replace the Key Vault name and principal object ID:

~~~bash
cp terraform.tfvars.example terraform.tfvars
terraform fmt -recursive
terraform init
terraform validate
terraform plan -out=tfplan
~~~

Review the plan. It should create the Key Vault, Private Endpoint, DNS zone, VNet link, DNS zone group and one role assignment. It should only read the existing Resource Group, VNet and subnet. Confirm that no shared network resources are being changed.

Apply only after reviewing the plan:

~~~bash
terraform apply tfplan
~~~

RBAC role assignments can take time to propagate. If an authorized request initially returns a permission error, wait briefly and retry.

## 7. Verify the deployment

Show Key Vault configuration:

~~~bash
az keyvault show \
  --name "<your-key-vault-name>" \
  --query "{name:name, enableRbacAuthorization:properties.enableRbacAuthorization, publicNetworkAccess:properties.publicNetworkAccess}" \
  --output json
~~~

Check the Private Endpoint connection:

~~~bash
az network private-endpoint show \
  --name "pe-<your-key-vault-name>" \
  --resource-group "rg-terraform-modules-dev" \
  --query "{name:name, subnet:subnet.id, connections:privateLinkServiceConnections[].privateLinkServiceConnectionState.status}" \
  --output json
~~~

Display the private IP:

~~~bash
terraform output private_endpoint_private_ip
~~~

From a VM or workload using the linked VNet's Azure DNS resolution path:

~~~bash
nslookup <your-key-vault-name>.vault.azure.net
~~~

The lookup should resolve to the Private Endpoint's private IP, potentially through a CNAME under privatelink.vaultcore.azure.net.

Inspect the role assignment:

~~~bash
az role assignment list \
  --scope "$(terraform output -raw key_vault_id)" \
  --include-inherited false \
  --output table
~~~

From the identity granted the role and a workload with private network connectivity, test listing secrets:

~~~bash
az keyvault secret list --vault-name "<your-key-vault-name>" --output table
~~~

An empty list can be a successful authorization result if no secrets have been created. This project intentionally does not create a secret value.

## 8. Troubleshooting

| Issue | What to check |
|---|---|
| Key Vault name already exists | Choose another globally unique name |
| Resource Group, VNet or subnet not found | Confirm subscription and earlier network deployment |
| Private Endpoint creation fails | Check subnet capacity, subnet policies and network permissions |
| Connection is pending or rejected | Inspect Private Link connection state and approval permissions |
| Vault hostname resolves publicly or fails | Check DNS zone group, VNet link and client DNS path |
| DNS works but secret access is denied | Check caller object ID, Key Vault Secrets User role and RBAC propagation |
| Role assignment creation is denied | Terraform identity needs permission to create role assignments |
| Access works from one machine but not another | Check VNet connectivity and custom DNS forwarding |

**Custom DNS note:** A VNet link alone does not configure custom DNS servers to resolve Azure Private DNS zones. If the VNet uses custom DNS, configure an appropriate forwarding path, such as Azure DNS Private Resolver, for the private namespace.

## 9. Clean up

Review the destroy plan:

~~~bash
terraform plan -destroy
~~~

If the resources are no longer needed:

~~~bash
terraform destroy
~~~

This removes the role assignment, Private Endpoint, DNS zone and link, and Key Vault managed by this project. It does not delete the existing Resource Group, VNet or subnet.

Because purge protection is enabled, deleting the Key Vault does not immediately erase it permanently. The deleted vault remains subject to its soft-delete retention period and cannot be purged before that period expires. Do not enable purge protection casually on a production vault or a name you expect to reuse immediately.

## 10. Interview questions

**What is Azure Key Vault?**  
A managed Azure service for securely storing secrets, keys and certificates.

**What is the difference between Key Vault access policies and RBAC?**  
Access policies are a legacy Key Vault-specific permission model. RBAC uses Azure role assignments and provides a consistent way to manage access.

**What is the difference between management-plane and data-plane permissions?**  
Management-plane permissions control the vault resource. Data-plane permissions control operations on secrets, keys and certificates inside it.

**Why use a Private Endpoint for Key Vault?**  
It gives the vault a private IP in the VNet so connected workloads can access it over private connectivity.

**Which Private Link subresource and DNS zone are used?**  
The subresource is vault and the private DNS zone is privatelink.vaultcore.azure.net.

**Does a Private Endpoint grant access to secrets?**  
No. Network connectivity and authorization are separate. The caller still needs a valid identity and the appropriate data-plane role.

**What does Key Vault Secrets User allow?**  
It allows reading secret contents. It does not provide broad management permissions to create or delete secrets.

**Why enable purge protection?**  
It prevents permanent deletion of a soft-deleted vault before the retention period expires.

## 11. Official references

- Azure Key Vault Private Link: https://learn.microsoft.com/en-us/azure/key-vault/general/private-link-service
- Azure Key Vault RBAC guide: https://learn.microsoft.com/en-us/azure/key-vault/general/rbac-guide
- Azure Key Vault soft delete and purge protection: https://learn.microsoft.com/en-us/azure/key-vault/general/soft-delete-overview
- AzureRM Key Vault resource: https://registry.terraform.io/providers/hashicorp/azurerm/5.14.0/docs/resources/key_vault
- AzureRM Private Endpoint resource: https://registry.terraform.io/providers/hashicorp/azurerm/5.14.0/docs/resources/private_endpoint
- AzureRM role assignment resource: https://registry.terraform.io/providers/hashicorp/azurerm/5.14.0/docs/resources/role_assignment

---

**Day 09: Azure Key Vault with Private Endpoint and RBAC using Terraform**

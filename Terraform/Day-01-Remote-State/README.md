# Day 01: Terraform Remote State with Azure Blob Storage

## Goal

Configure Terraform to store its state file remotely in Azure Blob Storage so infrastructure can be managed consistently across a team and from CI/CD pipelines.

## 1. What is Terraform State?

Terraform state is a file that maintains the mapping between resources defined in Terraform configuration and the real infrastructure deployed in a cloud provider.

By default, Terraform stores state locally in `terraform.tfstate`.

State helps Terraform:
- Identify resources it already manages.
- Track resource IDs and dependencies.
- Detect infrastructure changes.
- Calculate the changes required during `terraform plan` and `apply`.

## 2. Why use Remote State?

Local state creates problems in team environments:

- Other engineers cannot easily access the latest state.
- Losing a local state file can make resource management difficult.
- Multiple engineers may run Terraform against outdated state.
- Sharing state files manually creates security risks.

With remote state, Terraform stores the state centrally in Azure Blob Storage.

Benefits:
- Centralized state storage.
- Team collaboration.
- Automatic state locking.
- Azure RBAC-based access control.
- Better integration with CI/CD pipelines.

## 3. Azure Remote State Architecture

Typical workflow:

Developer / CI-CD Pipeline
        |
        v
Terraform CLI
        |
        v
Microsoft Entra ID Authentication
        |
        v
Azure Storage Account
        |
        v
Private Blob Container
        |
        v
Terraform State File

The AzureRM backend stores the state as a blob inside an Azure Storage container.

## 4. Prerequisites

Before configuring the backend, prepare:

1. An Azure subscription.
2. A resource group for Terraform state storage.
3. An Azure Storage Account.
4. A private Blob Container, for example `tfstate`.
5. An identity with the required Blob data-plane permissions.
6. Terraform installed on the machine or CI/CD agent.

Important: Create the backend storage infrastructure before initializing the Terraform configuration that uses it. A separate bootstrap configuration is one way to manage these resources.

## 5. Configure the AzureRM Backend

Add the following backend block to your Terraform configuration:

```hcl
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-terraform-state"
    storage_account_name = "sttfstateexample"
    container_name       = "tfstate"
    key                  = "dev.terraform.tfstate"

    use_azuread_auth = true
  }
}
```

Replace the example resource group and storage account names with your actual Azure resources. Storage account names must be globally unique.

Notes:
- `resource_group_name`: Resource group containing the storage account. It is optional when using the standard Azure Blob endpoint; it is needed for management-plane endpoint lookup.
- `storage_account_name`: Azure Storage Account name.
- `container_name`: Blob container that stores the state.
- `key`: Name of the Terraform state blob.
- `use_azuread_auth`: Uses Microsoft Entra ID for Blob data-plane access.

Backend configuration is initialized before Terraform evaluates normal input variables. Do not try to reference Terraform variables inside the backend block.

## 6. Authenticate and Initialize

For local development, authenticate with Azure CLI:

```bash
az login

az account set --subscription "<subscription-id>"
```

Then initialize Terraform:

```bash
terraform init
```

If you are migrating an existing local state file to the remote backend, back up the state first and use:

```bash
terraform init -migrate-state
```

Review the migration prompt carefully before confirming.

For Azure DevOps pipelines, use a properly configured workload identity federation / OIDC setup rather than storing long-lived credentials in pipeline YAML.

## 7. State Locking and Concurrent Execution

The AzureRM backend supports state locking and consistency checking using Azure Blob Storage native capabilities.

When Terraform performs an operation that writes state:

1. Terraform attempts to acquire a lock on the state blob.
2. Azure Blob Storage uses a lease to protect the state from concurrent writes.
3. Terraform performs the state operation.
4. The lock is released when the operation completes.

Example:

Engineer A                  Engineer B
    |                           |
    | terraform apply           | terraform apply
    |                           |
    v                           v
Acquire state lock          Request state lock
    |                           |
    v                           v
Apply changes               Wait / retry
    |
    v
Write updated state
    |
    v
Release lock
                                |
                                v
                         Continue when available

This prevents two Terraform operations from writing to the same state simultaneously.

Best practices:
- Do not use `-lock=false` to bypass locking during normal operations.
- Investigate an active operation before attempting to unlock state.
- Use `terraform force-unlock` only after confirming that the lock is stale and no operation is still running.

## 8. Separate State for Dev, QA and Production

Each environment should have its own state.

Example using separate blob keys:

| Environment | State Blob Key |
|---|---|
| Development | dev.terraform.tfstate |
| QA | qa.terraform.tfstate |
| Production | prod.terraform.tfstate |

Example backend configuration for QA:

```hcl
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-terraform-state"
    storage_account_name = "sttfstateexample"
    container_name       = "tfstate"
    key                  = "qa.terraform.tfstate"
    use_azuread_auth     = true
  }
}
```

For stronger isolation, use separate containers or storage accounts with separate RBAC assignments for different environments.

Important: A different state key separates state files, but does not automatically provide access-control isolation.

## 9. RBAC and Security Best Practices

For Microsoft Entra ID authentication, the recommended data-plane role for Terraform state access is:

`Storage Blob Data Contributor`

Assign it to the Terraform identity at the narrowest practical scope, ideally the state container.

Additional security practices:

- Prefer Microsoft Entra ID authentication over storage account keys.
- Use managed identity or workload identity federation where appropriate.
- Never commit credentials, access keys or SAS tokens to Git.
- Restrict storage account network access using firewall rules or private endpoints where appropriate.
- Enable Blob versioning and soft delete to help recover from accidental changes or deletions.
- Keep access limited to the identities that actually need state access.

### Important: Protect the State File

Terraform state can contain sensitive information, including values that are marked sensitive in Terraform configuration.

The `sensitive` attribute hides values in certain CLI output; it does not encrypt those values inside the state file.

Azure Storage encrypts data at rest, but access to the state must still be tightly controlled.

Never commit these files to Git:

```gitignore
.terraform/
*.tfstate
*.tfstate.*
*.tfplan
crash.log
```

Treat downloaded state files and saved plan files as sensitive data.

## 10. Common Troubleshooting Scenarios

| Error / Situation | What to Check |
|---|---|
| HTTP 403 | Verify Entra ID authentication and Blob data-plane RBAC |
| State lock error | Check whether another Terraform operation is active |
| Backend initialization failure | Verify storage account, container and key |
| State not found | Check the configured backend key and environment |
| Pipeline authentication failure | Verify the OIDC federation and identity configuration |
| Network timeout | Check storage firewall, DNS and private endpoint connectivity |

## 11. Interview Question

**Question:** What happens if two engineers execute `terraform apply` simultaneously against the same remote state?

**Answer:**

The AzureRM backend uses Azure Blob Storage locking capabilities. When the first operation acquires the state lock, the second operation cannot write to that state concurrently. It waits or retries and may eventually fail if the lock cannot be acquired within the configured timeout.

This protects the state from concurrent writes and inconsistent updates.

## 12. Official References

- Terraform AzureRM Backend:
  https://developer.hashicorp.com/terraform/language/backend/azurerm

- Microsoft Learn - Store Terraform State in Azure Storage:
  https://learn.microsoft.com/en-us/azure/developer/terraform/get-started/store-state-in-azure-storage

- Terraform State:
  https://developer.hashicorp.com/terraform/language/state

---

**Day 01 Complete: Terraform Remote State with Azure Blob Storage**

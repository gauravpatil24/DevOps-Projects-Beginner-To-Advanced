# Day 15: Azure SQL private connectivity foundation with Terraform

## Goal

Create an Azure SQL logical server and a small Azure SQL database as the foundation for a Private Endpoint lab.

This stage deliberately does **not** create the Private Endpoint or Private DNS zone. Those are the next stage, so the network connection and DNS behavior can be learned separately.

## What this stage creates

- Reads an existing Resource Group.
- Creates an Azure SQL logical server.
- Creates a Basic Azure SQL database for learning.
- Disables public network access on the SQL logical server from the beginning.
- Enforces TLS 1.2.
- Exposes the server ID and FQDN for the Private Endpoint stage.

## Architecture

```mermaid
flowchart LR
  RG["Existing Resource Group"] --> SQL["Azure SQL logical server"]
  SQL --> DB["Azure SQL database"]
  SQL -. "Public network access disabled" .-> PUBLIC["Public endpoint blocked"]
  SQL -. "Next stage" .-> PE["Private Endpoint"]
  PE -. "Next stage" .-> DNS["Private DNS zone"]
```

The next stage will connect the SQL server through the `sqlServer` Private Link subresource and configure the `privatelink.database.windows.net` private DNS zone.

## Prerequisites

- Terraform 1.11 or later (required for ephemeral variables and write-only resource arguments).
- Azure CLI installed and authenticated.
- An Azure subscription with the `Microsoft.Sql` resource provider registered.
- Permission to create Azure SQL resources in the existing Resource Group.
- The existing Resource Group from the earlier Terraform network lab, or update `resource_group_name` to another Resource Group you can use.
- A globally unique SQL logical server name.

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
| `variables.tf` | Resource names, credentials, SKU and tags |
| `main.tf` | Existing Resource Group lookup, SQL server and database |
| `outputs.tf` | SQL server and database IDs plus server FQDN |
| `terraform.tfvars.example` | Non-secret example values |

## Configure the lab

Copy the example file:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Change `sql_server_name` to a globally unique name. Azure SQL server names must be unique across Azure.

Set the administrator password as an environment variable rather than writing it to `terraform.tfvars`.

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

The SQL administrator login is supplied in `terraform.tfvars`. Do not use a personal email address, real person's name, or other confidential information as the login.

The password variable is marked ephemeral and is passed to AzureRM's write-only `administrator_login_password_wo` argument. With Terraform 1.11 or later, the password is not written to Terraform state or saved plan files. Protect the state file anyway: it can contain other sensitive infrastructure metadata.

## Validate and review

Run these commands from this directory:

```bash
terraform fmt -recursive
terraform init
terraform validate
terraform plan -out=tfplan
```

Review the plan before applying it. It should create one SQL logical server and one database, and read the existing Resource Group. The password should appear as a write-only attribute, not as a literal value.

Apply only after checking the plan:

```bash
terraform apply tfplan
```

## Verify the deployment

Read the Terraform outputs:

```bash
terraform output sql_server_fqdn
terraform output sql_server_id
terraform output sql_database_id
terraform output sql_server_public_network_access_enabled
```

The last output should be `false`.

You can also inspect the server from Azure CLI:

```bash
az sql server show \
  --name "<sql-server-name>" \
  --resource-group "<resource-group-name>" \
  --query "{fullyQualifiedDomainName:fullyQualifiedDomainName, publicNetworkAccess:publicNetworkAccess, minimalTlsVersion:minimalTlsVersion}" \
  --output table
```

Because public network access is disabled, a connection attempt through the public SQL endpoint is expected to fail. That is intentional. This stage is not yet a complete connectivity test; the Private Endpoint and private DNS configuration are added in the next stage.

## Important security and cost notes

- Do not enable public network access just to make a local connection work. Complete the private connectivity stage instead.
- Do not commit `terraform.tfvars`, state files, plan files, passwords or credentials.
- The password is supplied through an ephemeral environment variable and a write-only provider argument. Increment `sql_admin_password_version` when rotating it.
- A Basic database is selected to keep this learning exercise small, but Azure SQL pricing varies by region and configuration. Check current pricing before applying resources.
- The SQL logical server and database are billable resources. Destroy them when the lab is complete if you do not need them.

## Clean up

Review the destroy plan carefully. It will delete the SQL database and logical server created by this project:

```bash
terraform plan -destroy
terraform destroy
```

Remove the password from the current shell when finished:

PowerShell:

```powershell
Remove-Item Env:TF_VAR_sql_admin_password
```

Bash:

```bash
unset TF_VAR_sql_admin_password
```

## What comes next — Day 16

The next stage will add:

1. An Azure SQL Private Endpoint using the `sqlServer` subresource.
2. The `privatelink.database.windows.net` Private DNS zone.
3. A VNet link and Private DNS zone group.
4. DNS and TCP validation from a workload inside the connected VNet.

## Official references

- [Azure SQL Database Terraform quickstart](https://learn.microsoft.com/en-us/azure/azure-sql/database/single-database-create-terraform-quickstart)
- [AzureRM azurerm_mssql_server resource](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mssql_server)
- [AzureRM azurerm_mssql_database resource](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mssql_database)
- [Azure SQL Private Endpoint overview](https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-overview)

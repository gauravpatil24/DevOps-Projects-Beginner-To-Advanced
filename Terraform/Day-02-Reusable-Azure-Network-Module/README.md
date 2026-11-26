# Day 02: Build a Reusable Azure Network Module with Terraform

## Goal

Create a reusable Terraform child module that provisions an Azure Virtual Network and multiple subnets. This exercise demonstrates how to organize Terraform code into reusable components instead of maintaining all resource definitions inside a single main.tf file.

## 1. What is a Terraform Module?

A Terraform module is a collection of Terraform configuration files that work together to manage infrastructure. Every Terraform configuration has a root module. A root module can call one or more child modules.

A reusable module helps teams:
- Avoid repeating resource definitions.
- Standardize infrastructure deployments.
- Reuse the same configuration across Dev, QA and Production.
- Maintain cleaner Terraform code.
- Simplify infrastructure changes and reviews.

## 2. Root Module vs Child Module

The root module is the directory where Terraform commands are run. It calls child modules and provides their input values.

A child module contains reusable resource definitions. It receives values through input variables and exposes selected resource attributes through outputs.

Example:

```text
Root Module
    |
    v
Network Module
    |
    +---- Virtual Network
    |
    +---- Application Subnet
    |
    +---- Database Subnet
```

## 3. Project Architecture

| Resource | Name |
|---|---|
| Resource Group | rg-terraform-modules-dev |
| Virtual Network | vnet-dev |
| VNet Address Space | 10.20.0.0/16 |
| Application Subnet | 10.20.1.0/24 |
| Database Subnet | 10.20.2.0/24 |

The example creates one Resource Group, one Virtual Network and two subnets.

## 4. Project Folder Structure

```text
Day-02-Reusable-Azure-Network-Module/
|-- versions.tf
|-- main.tf
|-- variables.tf
|-- outputs.tf
|-- modules/
    |-- network/
        |-- main.tf
        |-- variables.tf
        |-- outputs.tf
```

The root module manages the Resource Group and calls the reusable network module. The child module manages the Virtual Network and its subnets.

## 5. Configure the AzureRM Provider

File: versions.tf

```hcl
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
  }
}

provider "azurerm" {
  features {}
}
```

Explanation:
- required_version defines the minimum Terraform CLI version.
- required_providers declares the AzureRM provider dependency.
- version = "~> 5.0" allows compatible 5.x provider releases.
- features {} is required by the AzureRM provider.

Terraform records the selected provider version in .terraform.lock.hcl. Commit that lock file to source control.

## 6. Root Module Configuration

File: main.tf

```hcl
resource "azurerm_resource_group" "main" {
  name     = var.resource_group_name
  location = var.location

  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

module "network" {
  source = "./modules/network"

  name                = "vnet-${var.environment}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  address_space = ["10.20.0.0/16"]

  subnets = {
    app = {
      address_prefixes = ["10.20.1.0/24"]
    }

    data = {
      address_prefixes = ["10.20.2.0/24"]
    }
  }

  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}
```

Important concepts:
- source tells Terraform where the child module is located.
- Inputs such as name and address_space are passed to the child module.
- The Resource Group attributes are passed using Terraform references.
- The module creates the VNet and subnets.

The reference to the Resource Group creates an implicit dependency.

## 7. Define Root Module Variables

File: variables.tf

```hcl
variable "resource_group_name" {
  description = "Name of the Azure Resource Group"
  type        = string
  default     = "rg-terraform-modules-dev"
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "Central India"
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "dev"

  validation {
    condition = contains(
      ["dev", "qa", "prod"],
      var.environment
    )

    error_message = "Environment must be dev, qa or prod."
  }
}
```

Variables make the root module configurable without changing the underlying resource definitions.

## 8. Create the Reusable Network Module

Create the child module files inside modules/network/.

### File: modules/network/variables.tf

```hcl
variable "name" {
  description = "Name of the Virtual Network"
  type        = string
}

variable "resource_group_name" {
  description = "Resource Group containing the Virtual Network"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
}

variable "address_space" {
  description = "Address space assigned to the Virtual Network"
  type        = list(string)
}

variable "subnets" {
  description = "Map of subnet names and their address prefixes"

  type = map(object({
    address_prefixes = list(string)
  }))

  validation {
    condition     = length(var.subnets) > 0
    error_message = "At least one subnet must be configured."
  }
}

variable "tags" {
  description = "Tags applied to the Virtual Network"
  type        = map(string)
  default     = {}
}
```

### File: modules/network/main.tf

```hcl
resource "azurerm_virtual_network" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  address_space       = var.address_space
  tags                = var.tags
}

resource "azurerm_subnet" "this" {
  for_each = var.subnets

  name                 = each.key
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = each.value.address_prefixes
}
```

### Understanding for_each

We use for_each to create multiple subnet resources from a map.

```hcl
subnets = {
  app = {
    address_prefixes = ["10.20.1.0/24"]
  }

  data = {
    address_prefixes = ["10.20.2.0/24"]
  }
}
```

Terraform creates:
- azurerm_subnet.this["app"]
- azurerm_subnet.this["data"]

This makes it easier to add another subnet by adding another entry to the map.

The Virtual Network reference in virtual_network_name also creates an implicit dependency, so Terraform knows the VNet must exist before creating its subnets.

### File: modules/network/outputs.tf

```hcl
output "virtual_network_id" {
  description = "ID of the created Virtual Network"
  value       = azurerm_virtual_network.this.id
}

output "subnet_ids" {
  description = "Map of subnet names and their resource IDs"

  value = {
    for name, subnet in azurerm_subnet.this :
    name => subnet.id
  }
}
```

Outputs allow the root module or another module to consume the resource IDs without directly accessing the child module's internal resource definitions.

## 9. Expose Child Module Outputs

File: outputs.tf

```hcl
output "virtual_network_id" {
  description = "Virtual Network ID"
  value       = module.network.virtual_network_id
}

output "subnet_ids" {
  description = "Subnet IDs"
  value       = module.network.subnet_ids
}
```

We can now access the child module outputs through:

```hcl
module.network.virtual_network_id
module.network.subnet_ids
```

The root module outputs make these values visible after Terraform apply.

## 10. Authenticate with Azure

First, authenticate locally:

```bash
az login
```

Select the correct subscription:

```bash
az account set --subscription "<subscription-id>"
```

Set the subscription ID for the AzureRM provider.

Linux / Bash:

```bash
export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
```

PowerShell:

```powershell
$env:ARM_SUBSCRIPTION_ID = (
  az account show --query id -o tsv
)
```

The AzureRM provider supports Azure CLI authentication for local development. For non-interactive CI/CD execution, use a managed identity or workload identity federation.

## 11. Check Azure Resource Provider Registration

The Azure Network resource provider must be registered in the subscription.

Check its registration status:

```bash
az provider show \
  --namespace Microsoft.Network \
  --query registrationState \
  -o tsv
```

If it is not registered and you have permission to register it:

```bash
az provider register --namespace Microsoft.Network
```

Wait until the registration state is Registered before provisioning.

## 12. Initialize and Validate Terraform

Run these commands from the root project directory.

Format the Terraform files:

```bash
terraform fmt -recursive
```

Initialize the configuration and install providers/modules:

```bash
terraform init
```

Validate the configuration:

```bash
terraform validate
```

Review the execution plan:

```bash
terraform plan -out=tfplan
```

Apply the reviewed plan:

```bash
terraform apply tfplan
```

Expected resources:
- 1 Resource Group
- 1 Virtual Network
- 2 Subnets

Total: 4 resources to add for a fresh deployment.

Always review the plan before applying it.

## 13. Verify the Deployment

Check the Resource Group:

```bash
az group show \
  --name rg-terraform-modules-dev
```

Check the Virtual Network:

```bash
az network vnet show \
  --resource-group rg-terraform-modules-dev \
  --name vnet-dev
```

List the subnets:

```bash
az network vnet subnet list \
  --resource-group rg-terraform-modules-dev \
  --vnet-name vnet-dev \
  --output table
```

Terraform outputs can also be inspected using:

```bash
terraform output
```

## 14. How to Reuse the Module

The same child module can be called by another root configuration with different input values.

For example, a QA environment can use:

```hcl
module "network" {
  source = "./modules/network"

  name                = "vnet-qa"
  resource_group_name = "rg-terraform-modules-qa"
  location            = "Central India"

  address_space = ["10.30.0.0/16"]

  subnets = {
    app = {
      address_prefixes = ["10.30.1.0/24"]
    }

    data = {
      address_prefixes = ["10.30.2.0/24"]
    }
  }
}
```

The module code remains unchanged. Only the input values differ.

For production environments, use separate state files and appropriate access controls. Refer to Day 01 for the Azure remote-state configuration.

## 15. Important Module Best Practices

- Keep modules focused on a clear infrastructure responsibility.
- Use input variables instead of hardcoding environment-specific values.
- Expose only useful attributes through outputs.
- Keep provider configuration in the root module for this example.
- Use meaningful resource and variable names.
- Validate inputs where practical.
- Review plans before applying changes.
- Commit .terraform.lock.hcl to preserve provider selections.
- Use separate state and access controls for different environments.

For local module paths, Terraform does not support the registry version argument. For registry modules, use version constraints to control which release is installed.

Important Azure networking rule:

This example uses standalone azurerm_subnet resources. Do not also configure inline subnet blocks inside the same azurerm_virtual_network resource. Mixing both management methods can cause configuration conflicts.

## 16. Cleanup

After completing the exercise, remove the resources if they are no longer required:

```bash
terraform destroy
```

Review the destroy plan and confirm that only the intended resources will be removed.

## 17. Interview Questions

### Q1. What is the difference between a root module and a child module?

The root module is the main Terraform configuration from which commands are executed. A child module is a reusable collection of resources called by the root or another module.

### Q2. How do you pass values to a child module?

By declaring input variables in the child module and passing values through arguments in the module block.

### Q3. How do you retrieve a resource ID from a child module?

Define an output in the child module and reference it using:

```hcl
module.<module_name>.<output_name>
```

### Q4. What is the difference between count and for_each?

count creates instances based on a numeric count and identifies them using numeric indexes.

for_each creates instances using stable map keys or set values, which is useful when each resource has its own configuration.

### Q5. What happens when you change a module source?

Terraform must initialize the configuration again so that it can install or update the module source.

## 18. Official References

- Terraform Modules:
  https://developer.hashicorp.com/terraform/language/modules

- Module Configuration:
  https://developer.hashicorp.com/terraform/language/modules/configuration

- Terraform Input Variables:
  https://developer.hashicorp.com/terraform/language/values/variables

- AzureRM Provider:
  https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs

- Azure Virtual Network:
  https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/virtual_network

- Azure Subnet:
  https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/subnet

---

**Day 02 Complete: Reusable Azure Network Module with Terraform**

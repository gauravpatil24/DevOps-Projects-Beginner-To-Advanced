# Day 02: Build a Reusable Azure Network Module with Terraform

## What are we building?

Imagine your team needs the same network structure in Development, QA and Production.

Each environment needs:
- One Azure Resource Group
- One Virtual Network
- One Application Subnet
- One Database Subnet

We could write the same Terraform resource definitions three times. But that creates repeated code and makes future changes harder.

Instead, we'll create one reusable Terraform module and pass different values to it for each environment.

By the end of this exercise, you'll understand how root modules, child modules, variables, outputs and `for_each` work together.

**Important:** This guide demonstrates a local module and a single environment deployment first. The same module can then be called from separate environment configurations.

## 1. What is a Terraform Module?

A Terraform module is a group of Terraform files that work together to manage infrastructure.

Every Terraform configuration has a root module. The root module can call other modules, which are called child modules.

Think of a module like a reusable function in programming.

You write the logic once, pass different inputs when calling it, and get the required outputs.

For example:

| Environment | VNet name | Address space |
|---|---|---|
| Dev | vnet-dev | 10.20.0.0/16 |
| QA | vnet-qa | 10.30.0.0/16 |
| Prod | vnet-prod | 10.40.0.0/16 |

The network module remains the same. Only the input values change.

### Why use modules?

- Avoid writing the same Terraform resources repeatedly.
- Maintain a common infrastructure standard.
- Make configuration easier to understand and maintain.
- Reuse tested infrastructure definitions.
- Simplify code reviews and future changes.

## 2. Understand Root Module and Child Module

**Root module**

This is the main Terraform configuration directory from which you run commands such as `terraform init`, `terraform plan` and `terraform apply`.

It calls the child module and passes values to it.

**Child module**

This contains the reusable resource definitions. It receives input values and exposes selected resource information through outputs.

### How the two modules communicate

```mermaid
flowchart TD
    A[Root Module] --> B[Input Variables]
    B --> C[Module network]
    C --> D[Child Module]
    D --> E[Azure Virtual Network]
    D --> F[Application Subnet]
    D --> G[Database Subnet]
    E --> H[Child Module Outputs]
    F --> H
    G --> H
    H --> I[Root Module Outputs]
```

The root module does not need to know every internal detail of the child module. It only needs to know which inputs the module accepts and which outputs it provides.

## 3. Project Architecture

For this exercise, we'll create the following resources:

| Resource | Name / Configuration |
|---|---|
| Resource Group | rg-terraform-modules-dev |
| Virtual Network | vnet-dev |
| VNet Address Space | 10.20.0.0/16 |
| Application Subnet | 10.20.1.0/24 |
| Database Subnet | 10.20.2.0/24 |
| Azure Region | Central India |

### Infrastructure flow

```mermaid
flowchart TD
    A[Terraform Root Configuration] --> B[Create Resource Group]
    B --> C[Call Reusable Network Module]
    C --> D[Create Virtual Network]
    D --> E[Create Application Subnet]
    D --> F[Create Database Subnet]
    E --> G[Return Subnet IDs]
    F --> G
    D --> H[Return VNet ID]
    G --> I[Root Module Outputs]
    H --> I
```

The Resource Group is created by the root module. The network module receives the Resource Group name and creates the VNet and subnets inside it.

## 4. Project Folder Structure

Create the following structure:

```text
Day-02-Reusable-Azure-Network-Module/
|
|-- versions.tf
|-- providers.tf
|-- main.tf
|-- variables.tf
|-- outputs.tf
|-- terraform.tfvars.example
|
|-- modules/
    |
    |-- network/
        |-- main.tf
        |-- variables.tf
        |-- outputs.tf
```

What each file does:

| File | Purpose |
|---|---|
| versions.tf | Defines Terraform and AzureRM provider version requirements |
| providers.tf | Configures the AzureRM provider |
| main.tf | Creates the Resource Group and calls the child module |
| variables.tf | Declares root module inputs |
| outputs.tf | Exposes useful values from the root module |
| terraform.tfvars.example | Provides safe example values to copy into a local terraform.tfvars file |
| modules/network/main.tf | Creates the VNet and subnets |
| modules/network/variables.tf | Defines inputs accepted by the network module |
| modules/network/outputs.tf | Returns VNet and subnet IDs |

## 5. Configure Terraform and Azure Provider

File: `versions.tf`

```hcl
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.14.0"
    }
  }
}
```

File: `providers.tf`

```hcl
provider "azurerm" {
  features {}
}
```

Explanation:

- `required_version` defines the minimum Terraform CLI version.
- `required_providers` declares which provider the configuration needs.
- `source` identifies the provider publisher and name.
- `version` controls which provider versions Terraform can select.
- `features {}` is required by the AzureRM provider.

Terraform records the selected provider version in `.terraform.lock.hcl`.

**Best practice:** Commit `.terraform.lock.hcl` to Git so that team members and CI/CD pipelines use consistent provider selections.

For this example, the Azure provider is configured in the root module. The child module uses the provider configuration inherited from the root module.

## 6. Configure the Root Module

File: `main.tf`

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

  address_space = var.address_space
  subnets       = var.subnets

  tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}
```

Let's understand the important parts.

**1. Resource Group**

The root module creates the Resource Group using the values supplied through input variables.

**2. Module block**

```hcl
module "network" {
  source = "./modules/network"
}
```

This tells Terraform to use the child module located inside the `modules/network` directory.

**3. Passing inputs**

```hcl
resource_group_name = azurerm_resource_group.main.name
```

We are passing the actual Resource Group name to the child module.

Notice that we are not hardcoding the Resource Group name again.

This reference also creates an implicit dependency. Terraform understands that the Resource Group must be created before the resources that depend on it.

## 7. Define Root Module Variables

File: `variables.tf`

```hcl
variable "resource_group_name" {
  description = "Name of the Azure Resource Group"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "Central India"
}

variable "environment" {
  description = "Deployment environment"
  type        = string

  validation {
    condition = contains(
      ["dev", "qa", "prod"],
      var.environment
    )

    error_message = "Environment must be dev, qa or prod."
  }
}

variable "address_space" {
  description = "Address space for the Virtual Network"
  type        = list(string)
}

variable "subnets" {
  description = "Subnet configuration"

  type = map(object({
    address_prefixes = list(string)
  }))
}
```

Variables make the root configuration flexible.

For example, instead of changing `main.tf` for every environment, we can supply different values through a variable file.

## 8. Create the Reusable Network Module

Now let's build the actual child module.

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

This file defines what information the child module expects from its caller.

For example, the child module cannot create a VNet without knowing its name, Resource Group, location and address space.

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

This is where the actual Azure network resources are defined.

### Understanding for_each

One of the useful features in Terraform is `for_each`.

Instead of writing a separate subnet resource for every subnet, we can define a map and let Terraform create the resources from it.

For example:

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

Terraform creates two subnet instances:

```text
azurerm_subnet.this["app"]
azurerm_subnet.this["data"]
```

If tomorrow we need another subnet, we can add another entry to the map.

We don't need to duplicate the resource block.

**Why use for_each instead of count?**

`count` identifies instances using numerical indexes, such as `[0]` and `[1]`.

`for_each` identifies instances using meaningful keys, such as `["app"]` and `["data"]`.

For resources with individual names and configurations, `for_each` is often easier to maintain.

### Understanding the dependency

```hcl
virtual_network_name = azurerm_virtual_network.this.name
```

This is another implicit dependency.

Terraform knows that the Virtual Network must exist before the subnet can be created.

We don't need to add `depends_on` for this relationship.

## 9. Define Child Module Outputs

File: `modules/network/outputs.tf`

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

Why do we need outputs?

Suppose another module needs the subnet ID to associate an NSG with the subnet.

Instead of accessing the internal resource directly, we expose the required ID through an output.

For example:

```hcl
module.network.subnet_ids["app"]
```

This gives us the ID of the application subnet.

Outputs provide a clean interface between modules.

## 10. Expose Outputs from the Root Module

File: `outputs.tf`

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

The child module outputs are now exposed through the root module.

After applying the configuration, we can inspect them using:

```bash
terraform output
```

## 11. Supply Environment-Specific Values

File: `terraform.tfvars.example`

Copy this example file to `terraform.tfvars` in your local working directory. The real `terraform.tfvars` file is intentionally not committed.

```hcl
resource_group_name = "rg-terraform-modules-dev"
location            = "Central India"
environment         = "dev"

address_space = ["10.20.0.0/16"]

subnets = {
  app = {
    address_prefixes = ["10.20.1.0/24"]
  }

  data = {
    address_prefixes = ["10.20.2.0/24"]
  }
}
```

The advantage is that the Terraform resource definitions do not need to change when we deploy to another environment.

For example, create a separate QA variable file named `qa.tfvars`:

```hcl
resource_group_name = "rg-terraform-modules-qa"
location            = "Central India"
environment         = "qa"

address_space = ["10.30.0.0/16"]

subnets = {
  app = {
    address_prefixes = ["10.30.1.0/24"]
  }

  data = {
    address_prefixes = ["10.30.2.0/24"]
  }
}
```

Use the QA variable file when running Terraform:

```bash
terraform plan -var-file="qa.tfvars"
```

**Important:** This example uses the same root configuration with different variable values. For independent environments, use separate state files and carefully manage access to each state.

A different `.tfvars` file alone does not create a separate state file.

## 12. Authenticate with Azure

For local development, first authenticate through Azure CLI:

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

The AzureRM provider supports Azure CLI authentication for local development.

For non-interactive CI/CD execution, use a managed identity or workload identity federation instead of relying on an interactive login.

The identity must have the required permissions to manage the resources.

## 13. Check Azure Resource Provider Registration

The Azure Network resource provider must be registered in the subscription.

Check its status:

```bash
az provider show \
  --namespace Microsoft.Network \
  --query registrationState \
  -o tsv
```

If it is not registered and your identity has permission to register it:

```bash
az provider register --namespace Microsoft.Network
```

Wait until the registration state is `Registered`.

## 14. Initialize, Validate and Deploy

Run these commands from the root project directory.

**Step 1: Format the code**

```bash
terraform fmt -recursive
```

This formats Terraform files consistently.

**Step 2: Initialize Terraform**

```bash
terraform init
```

This downloads the required providers and initializes the module dependencies.

**Step 3: Validate the configuration**

```bash
terraform validate
```

This checks the Terraform configuration for syntax and internal consistency.

**Step 4: Review the execution plan**

```bash
terraform plan -out=tfplan
```

Terraform calculates the proposed infrastructure changes and saves the plan.

**Step 5: Apply the reviewed plan**

```bash
terraform apply tfplan
```

Terraform applies the saved plan rather than generating a new one.

For the fresh Dev deployment, we expect:

| Resource | Expected count |
|---|---:|
| Resource Group | 1 |
| Virtual Network | 1 |
| Subnets | 2 |
| Total | 4 |

Always review the plan before applying it.

The actual resource count can differ if the configuration or existing state is different.

## 15. Verify the Deployment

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

Check Terraform outputs:

```bash
terraform output
```

You should be able to see the VNet ID and subnet IDs.

## 14A. Git Hygiene

Do not commit Terraform runtime data, state files, saved plans or your local `terraform.tfvars` file.

Example `.gitignore` entries:

```gitignore
.terraform/
*.tfstate
*.tfstate.*
*.tfplan
terraform.tfvars
crash.log
```

Commit `.terraform.lock.hcl` after running `terraform init` so that the selected provider version and checksums are shared with the team.

## 16. How Does This Help in a Real Project?

Consider a team managing three environments.

Without modules:

- Dev has its own VNet resource definitions.
- QA has another copy of the same resource definitions.
- Production has another copy.

If the team needs to add a new network tag or change a common configuration, the same modification must be made in multiple places.

With a reusable module:

- The network resource definitions are maintained in one place.
- Each environment passes its own values.
- Common improvements can be made in the module and reviewed centrally.

For example:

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

The module code stays unchanged. The caller supplies different values.

For Production, use appropriate network ranges, state isolation, permissions and review controls. Do not blindly reuse Development settings.

## 17. Common Troubleshooting Scenarios

| Problem | Possible reason | What to check |
|---|---|---|
| Module not found | Incorrect module source path | Verify `source = "./modules/network"` and folder names |
| Provider initialization fails | Provider version or network issue | Check `required_providers` and run `terraform init` again |
| Resource creation returns 403 | Insufficient Azure permissions | Verify the identity's Azure RBAC roles |
| Network provider error | Microsoft.Network not registered | Check registration state |
| Subnet address conflict | Subnet range overlaps with another subnet | Review VNet and subnet CIDR ranges |
| Resource Group not found | Wrong name or subscription | Check selected subscription and Resource Group |
| Output not found | Output not declared or incorrect reference | Check child and root module output names |
| Existing module changes not detected | Module source or initialization issue | Run `terraform init` and review the module source |

Useful commands:

```bash
terraform init
terraform validate
terraform plan
terraform providers
terraform output
```

Do not delete the `.terraform` directory or state file as a first troubleshooting step. Understand the error and protect the existing state before attempting recovery.

## 18. Important Module Best Practices

- Keep modules focused on a clear infrastructure responsibility.
- Use input variables instead of hardcoding environment-specific values.
- Expose useful resource attributes through outputs.
- Keep provider configuration in the root module for this example.
- Use meaningful resource and variable names.
- Validate inputs where practical.
- Commit `.terraform.lock.hcl` to source control.
- Review execution plans before applying changes.
- Use separate state files and suitable access controls for different environments.
- Avoid managing the same subnet through both inline VNet subnet blocks and standalone `azurerm_subnet` resources.

**One important distinction:** A local module such as `./modules/network` is referenced through a filesystem path. Terraform Registry modules can use version constraints, but the `version` argument is not supported for local module paths.

## 19. Cleanup

If this was only a learning environment and you no longer need the resources, run:

```bash
terraform plan -destroy
```

Review the proposed deletion carefully.

If the plan contains only the resources created for this exercise, you can run:

```bash
terraform destroy
```

Do not run destroy against a shared or production environment without the appropriate approval.

## 20. Interview Questions

### Q1. What is the difference between a root module and a child module?

The root module is the main Terraform configuration from which Terraform commands are executed. A child module is a reusable collection of resources called by the root module or another module.

### Q2. How do you pass values to a child module?

Declare input variables in the child module and pass values through arguments in the module block.

### Q3. How do you retrieve a resource ID from a child module?

Define an output in the child module and reference it using:

```hcl
module.<module_name>.<output_name>
```

### Q4. What is the difference between count and for_each?

`count` creates resource instances using numerical indexes.

`for_each` creates instances using keys from a map or values from a set. It is useful when each instance has its own configuration.

### Q5. What happens when you change a module source?

Terraform may need to download or update the module. Run `terraform init` to initialize the changed module source.

### Q6. Can we use the same module for Dev, QA and Production?

Yes. The same module can be called with different input values. For independent environments, use separate state management and appropriate access controls.

### Q7. Where should provider configuration be maintained?

For this example, provider configuration is maintained in the root module and inherited by the child module. This keeps authentication and provider settings centralized.

## 21. Official References

- Terraform Modules:
  https://developer.hashicorp.com/terraform/language/modules

- Module Configuration:
  https://developer.hashicorp.com/terraform/language/modules/configuration

- Terraform Input Variables:
  https://developer.hashicorp.com/terraform/language/values/variables

- Terraform Outputs:
  https://developer.hashicorp.com/terraform/language/values/outputs

- AzureRM Provider:
  https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs

- Azure Virtual Network:
  https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/virtual_network

- Azure Subnet:
  https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/subnet

---

**Day 02 Complete: Reusable Azure Network Module with Terraform**

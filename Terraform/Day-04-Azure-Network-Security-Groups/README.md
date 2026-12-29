# Day 04: Secure Azure Subnets with Network Security Groups and Terraform

## What are we building?

In Day 2, we created an Azure Virtual Network with two subnets:

- **app** – for application workloads.
- **data** – for database workloads.

Now we'll add Network Security Groups (NSGs) to control which network traffic is allowed to reach those subnets.

We'll manage the NSGs in a separate Terraform configuration. The existing Virtual Network and subnets will be looked up using Terraform data sources, not recreated.

By the end, we'll have:

- One NSG associated with the application subnet.
- One NSG associated with the data subnet.
- An inbound rule allowing HTTPS (TCP 443) to the application subnet.
- An inbound rule allowing SQL (TCP 1433) from the application subnet to the data subnet.
- An explicit rule denying Internet-originated SQL traffic to the data subnet.

This is a learning example. Real production rules should be based on the application's actual traffic requirements.

## 1. Architecture

The project reuses the network from Day 2.

| Resource | Name / Configuration |
|---|---|
| Resource Group | rg-terraform-modules-dev |
| Virtual Network | vnet-dev |
| VNet address space | 10.20.0.0/16 |
| App subnet | 10.20.1.0/24 |
| Data subnet | 10.20.2.0/24 |
| App NSG | nsg-dev-app |
| Data NSG | nsg-dev-data |

### Traffic flow

```mermaid
flowchart TD
    Internet[Internet users] -->|HTTPS TCP 443| AppNSG[Application subnet NSG]
    AppNSG --> AppSubnet[App subnet]
    AppSubnet --> App[Application workload]
    App -->|SQL TCP 1433| DataNSG[Data subnet NSG]
    DataNSG --> DataSubnet[Data subnet]
    DataSubnet --> DB[Database workload]
    Internet -.->|SQL TCP 1433 denied| DataNSG
```

The diagram shows the intended traffic policy. It does not mean that a web server, database server, public IP, or Application Gateway is created by this project. This configuration creates NSGs and associates them with existing subnets.

## 2. What is an NSG?

A Network Security Group is an Azure network security feature that contains inbound and outbound security rules.

Each rule can match properties such as:

- Source address or service tag.
- Source port.
- Destination address or service tag.
- Destination port.
- Protocol.
- Direction: inbound or outbound.
- Access: allow or deny.
- Priority.

An NSG can be associated with a subnet or a network interface (NIC). A subnet-level NSG applies to traffic for resources in that subnet. A NIC-level NSG applies to traffic for that network interface.

If both a subnet NSG and a NIC NSG are present, traffic must be allowed by both applicable NSGs.

## 3. Inbound and outbound rules

**Inbound rules** control traffic entering a subnet or network interface.

Example: Allow TCP 443 from the Internet to the application subnet.

**Outbound rules** control traffic leaving a subnet or network interface.

Example: Allow an application workload to connect to an external service.

NSGs are stateful. When an allowed connection is established, return traffic for that connection is automatically permitted. You normally do not need a separate reverse-direction rule just for the response traffic.

## 4. How rule priorities work

Azure evaluates NSG rules by priority. A lower number means a higher priority.

For example:

| Priority | Rule | Action |
|---:|---|---|
| 100 | Allow SQL from App subnet | Allow |
| 200 | Deny SQL from Internet | Deny |
| 65000 | Default AllowVNetInBound | Allow |
| 65001 | Default AllowAzureLoadBalancerInBound | Allow |
| 65500 | Default DenyAllInBound | Deny |

The first matching rule decides the result. Custom rules use priorities from 100 to 4096. Each priority in an NSG must be unique.

The default rules are created by Azure and cannot be deleted, although custom rules with higher priority can take precedence.

**Important:** The explicit Internet SQL deny rule is included to make the intended policy visible. Azure also has a default deny inbound rule. The custom deny rule does not replace the need to review all other rules and effective network paths.

## 5. Why use separate Terraform state for NSGs?

Day 2 owns the Resource Group, Virtual Network and subnets.

Day 4 will own only:

- Application NSG.
- Data NSG.
- Security rules.
- Subnet-to-NSG associations.

We use Terraform data sources to look up the existing VNet and subnets. This avoids managing the same Azure resources from two independent Terraform states.

Do not declare the Day 2 VNet or subnet resources again in this configuration.

If a subnet already has an NSG association managed elsewhere, coordinate the ownership change first. A subnet can have only one subnet-level NSG association at a time.

## 6. Project folder structure

```text
Day-04-Azure-Network-Security-Groups/
|
|-- versions.tf
|-- providers.tf
|-- variables.tf
|-- main.tf
|-- security-rules.tf
|-- outputs.tf
|-- terraform.tfvars.example
```

| File | Purpose |
|---|---|
| versions.tf | Terraform and AzureRM provider version requirements |
| providers.tf | AzureRM provider configuration |
| variables.tf | Input variables |
| main.tf | Looks up the existing network, creates NSGs and associates them with subnets |
| security-rules.tf | Defines inbound security rules |
| outputs.tf | Exposes NSG and subnet IDs |
| terraform.tfvars.example | Safe example input values |

## 7. Configure Terraform and Azure

### versions.tf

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

This uses the same Terraform and AzureRM provider constraints as the Day 2 project.

### providers.tf

```hcl
provider "azurerm" {
  features {}
}
```

The provider allows Terraform to communicate with Azure. For local development, authenticate with Azure CLI:

```bash
az login
az account set --subscription "<subscription-id>"
```

Use an appropriately scoped identity. For CI/CD, prefer Workload Identity Federation or managed identity rather than storing long-lived credentials in source control.

## 8. Define the input variables

### variables.tf

```hcl
variable "resource_group_name" {
  description = "Existing Resource Group containing the VNet"
  type        = string
}

variable "vnet_name" {
  description = "Existing Virtual Network name"
  type        = string
}

variable "app_subnet_name" {
  description = "Existing application subnet name"
  type        = string
  default     = "app"
}

variable "data_subnet_name" {
  description = "Existing database subnet name"
  type        = string
  default     = "data"
}

variable "environment" {
  description = "Deployment environment"
  type        = string

  validation {
    condition     = contains(["dev", "qa", "prod"], var.environment)
    error_message = "Environment must be dev, qa or prod."
  }
}

variable "tags" {
  description = "Tags applied to Network Security Groups"
  type        = map(string)
  default     = {}
}
```

These inputs allow the same configuration to use different network names and environments without editing the resource definitions.

## 9. Look up the existing VNet and subnets

### main.tf – data sources

```hcl
data "azurerm_virtual_network" "existing" {
  name                = var.vnet_name
  resource_group_name = var.resource_group_name
}

data "azurerm_subnet" "app" {
  name                 = var.app_subnet_name
  virtual_network_name = data.azurerm_virtual_network.existing.name
  resource_group_name  = var.resource_group_name
}

data "azurerm_subnet" "data" {
  name                 = var.data_subnet_name
  virtual_network_name = data.azurerm_virtual_network.existing.name
  resource_group_name  = var.resource_group_name
}
```

A data source reads information about an existing resource. It does not create or take ownership of that resource.

For example:

```hcl
data.azurerm_subnet.app.address_prefixes
```

returns the address prefixes configured on the existing application subnet. We use this value as the source range for the database SQL rule.

## 10. Create the NSGs and associate them with subnets

Add the following to `main.tf` after the data sources:

```hcl
resource "azurerm_network_security_group" "app" {
  name                = "nsg-${var.environment}-app"
  location            = data.azurerm_virtual_network.existing.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_network_security_group" "data" {
  name                = "nsg-${var.environment}-data"
  location            = data.azurerm_virtual_network.existing.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_subnet_network_security_group_association" "app" {
  subnet_id                 = data.azurerm_subnet.app.id
  network_security_group_id = azurerm_network_security_group.app.id
}

resource "azurerm_subnet_network_security_group_association" "data" {
  subnet_id                 = data.azurerm_subnet.data.id
  network_security_group_id = azurerm_network_security_group.data.id
}
```

The NSGs are created in the same Resource Group and Azure region as the existing VNet.

The association resources connect each NSG to its subnet. They do not create new subnets.

## 11. Create the security rules

### security-rules.tf

**Rule 1: Allow HTTPS to the application subnet**

```hcl
resource "azurerm_network_security_rule" "app_allow_https" {
  name                        = "Allow-HTTPS-Inbound"
  priority                    = 100
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = "443"
  source_address_prefix       = "Internet"
  destination_address_prefix  = "*"
  resource_group_name         = var.resource_group_name
  network_security_group_name = azurerm_network_security_group.app.name
}
```

This permits inbound TCP 443 traffic from the Internet service tag to destinations in the application subnet.

**Rule 2: Allow SQL from the application subnet to the data subnet**

```hcl
resource "azurerm_network_security_rule" "data_allow_sql_from_app" {
  name                        = "Allow-SQL-From-App"
  priority                    = 100
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = "1433"
  source_address_prefixes     = data.azurerm_subnet.app.address_prefixes
  destination_address_prefix  = "*"
  resource_group_name         = var.resource_group_name
  network_security_group_name = azurerm_network_security_group.data.name
}
```

The source is the application subnet's actual address prefixes. This is more maintainable than copying the CIDR range into the rule manually.

**Rule 3: Deny Internet-originated SQL traffic to the data subnet**

```hcl
resource "azurerm_network_security_rule" "data_deny_sql_from_internet" {
  name                        = "Deny-SQL-From-Internet"
  priority                    = 200
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = "1433"
  source_address_prefix       = "Internet"
  destination_address_prefix  = "*"
  resource_group_name         = var.resource_group_name
  network_security_group_name = azurerm_network_security_group.data.name
}
```

The allow rule has priority 100 and the deny rule has priority 200. The application subnet traffic matches the allow rule first. Internet-originated SQL traffic matches the deny rule.

This does not make the database publicly reachable or create a public IP. It defines the subnet's inbound filtering policy.

## 12. Expose useful outputs

### outputs.tf

```hcl
output "app_nsg_id" {
  description = "ID of the application subnet NSG"
  value       = azurerm_network_security_group.app.id
}

output "data_nsg_id" {
  description = "ID of the database subnet NSG"
  value       = azurerm_network_security_group.data.id
}

output "app_subnet_id" {
  description = "ID of the existing application subnet"
  value       = data.azurerm_subnet.app.id
}

output "data_subnet_id" {
  description = "ID of the existing data subnet"
  value       = data.azurerm_subnet.data.id
}
```

Outputs make the resource IDs available after deployment. They are useful for verification and for other Terraform configurations that need to consume these values.

## 13. Supply example values

### terraform.tfvars.example

```hcl
resource_group_name = "rg-terraform-modules-dev"
vnet_name           = "vnet-dev"

app_subnet_name  = "app"
data_subnet_name = "data"

environment = "dev"

tags = {
  Environment = "dev"
  ManagedBy   = "Terraform"
  Project     = "Day-04-NSG"
}
```

Copy this file to `terraform.tfvars` locally and adjust the values if your Day 2 network uses different names.

Do not commit your real `terraform.tfvars` file if it contains environment-specific or sensitive values.

## 14. Initialize, validate and deploy

Run these commands from the Day 4 project directory.

**Step 1 – Format the code**

```bash
terraform fmt -recursive
```

**Step 2 – Initialize Terraform**

```bash
terraform init
```

**Step 3 – Validate the configuration**

```bash
terraform validate
```

**Step 4 – Review the proposed changes**

```bash
terraform plan -out=tfplan
```

Review the plan. It should show two NSGs, three security rules, and two subnet association resources to be created. Data sources should be read, not created.

**Step 5 – Apply the saved plan**

```bash
terraform apply tfplan
```

Only apply after confirming that the plan is correct and that the subnet associations are not already managed by another configuration.

## 15. Verify the deployment

List NSGs in the Resource Group:

```bash
az network nsg list \
  --resource-group rg-terraform-modules-dev \
  --output table
```

Show the application NSG rules:

```bash
az network nsg rule list \
  --resource-group rg-terraform-modules-dev \
  --nsg-name nsg-dev-app \
  --output table
```

Show the data NSG rules:

```bash
az network nsg rule list \
  --resource-group rg-terraform-modules-dev \
  --nsg-name nsg-dev-data \
  --output table
```

Check the application subnet association:

```bash
az network vnet subnet show \
  --resource-group rg-terraform-modules-dev \
  --vnet-name vnet-dev \
  --name app \
  --query networkSecurityGroup.id \
  --output tsv
```

Check the data subnet association:

```bash
az network vnet subnet show \
  --resource-group rg-terraform-modules-dev \
  --vnet-name vnet-dev \
  --name data \
  --query networkSecurityGroup.id \
  --output tsv
```

You can also inspect Terraform outputs:

```bash
terraform output
```

These checks confirm the NSG resources, their rules and subnet associations. Actual end-to-end application connectivity requires workloads and network paths to test.

## 16. Clean up the Day 4 resources

When finished testing, run:

```bash
terraform destroy
```

Review the destroy plan before confirming.

Because this configuration uses data sources for the existing VNet and subnets, Terraform should destroy only the NSGs, security rules and associations managed by this Day 4 state. It should not destroy the Day 2 Resource Group, VNet or subnets.

Do not delete the Day 4 state file before destroying the resources. Keep the state available until cleanup is complete.

## 17. Common troubleshooting scenarios

| Problem | Possible reason | What to check |
|---|---|---|
| VNet data source not found | Wrong VNet or Resource Group name | Check the selected subscription and resource names |
| Subnet data source not found | Wrong subnet name | Verify the app and data subnet names |
| HTTP 403 | Insufficient Azure permissions | Check the identity's RBAC permissions |
| Subnet association fails | Subnet already has an NSG association | Identify the current owner and coordinate the change |
| Duplicate priority error | Two custom rules use the same priority in one NSG | Assign unique priorities |
| Invalid address prefix | Incorrect CIDR or unsupported prefix value | Check the subnet address prefixes |
| Rule does not allow expected traffic | Another applicable NSG or network control blocks it | Review effective security rules and routing |
| Terraform wants to replace an association | Configuration or existing association differs | Review the plan and state ownership before applying |

## 18. Production considerations

This example is deliberately small so the NSG concepts are easy to understand. Before using a similar design in production:

- Confirm the exact application and database traffic requirements.
- Avoid broad source ranges when a smaller trusted range is possible.
- Review both subnet-level and NIC-level NSGs.
- Review effective security rules and routes, not only the NSG rule list.
- Consider Azure Firewall or another network security service for centralized inspection and egress control.
- Enable appropriate network flow logging and monitoring.
- Keep NSG ownership clear across Terraform states and teams.
- Use separate state and access controls for different environments.
- Avoid changing an existing subnet association without understanding its current owner and impact.

An NSG is one layer of network security. It does not replace identity controls, host firewalls, application authentication or database permissions.

## 19. Interview questions

### Q1. What is an Azure NSG?

An NSG filters inbound and outbound network traffic using security rules based on source, destination, ports, protocol, direction and priority.

### Q2. What is the difference between inbound and outbound rules?

Inbound rules control traffic entering a subnet or NIC. Outbound rules control traffic leaving it.

### Q3. How does Azure evaluate NSG priorities?

Rules are evaluated from the lowest priority number to the highest. The first matching rule decides whether traffic is allowed or denied.

### Q4. Can an NSG be associated with a subnet and a NIC?

Yes. Both associations can exist. Traffic must pass the applicable rules at both levels.

### Q5. What happens if two NSGs are applied to a resource?

The traffic must be allowed by both the subnet-level and NIC-level NSGs. A deny in either applicable NSG blocks the traffic.

### Q6. What is the difference between a Terraform resource and a data source?

A resource manages the lifecycle of infrastructure. A data source reads information about an existing resource without managing its lifecycle.

### Q7. Why did we use a data source for the Day 2 VNet?

The VNet and subnets are already managed by the Day 2 Terraform configuration. Looking them up avoids managing the same resources in two separate states.

### Q8. Are NSGs stateful?

Yes. Return traffic for an allowed connection is automatically permitted by the stateful behavior of NSGs.

### Q9. Does an NSG replace Azure Firewall?

No. NSGs provide network-level filtering. Azure Firewall provides centralized network security capabilities such as traffic inspection and policy management.

### Q10. How would you troubleshoot traffic that is unexpectedly blocked?

Check the source and destination, ports, protocol, direction, rule priorities, all applicable NSGs, effective security rules, routes and any other network security controls.

## 20. Official references

- Azure Network Security Groups: https://learn.microsoft.com/en-us/azure/virtual-network/network-security-groups-overview
- NSG security rules: https://learn.microsoft.com/en-us/azure/virtual-network/network-security-groups
- Terraform AzureRM NSG resource: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_security_group
- Terraform AzureRM NSG rule resource: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_security_rule
- Terraform AzureRM subnet NSG association: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/subnet_network_security_group_association
- Terraform AzureRM VNet data source: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/virtual_network
- Terraform AzureRM subnet data source: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/subnet

---

**Day 04: Azure Network Security Groups with Terraform**

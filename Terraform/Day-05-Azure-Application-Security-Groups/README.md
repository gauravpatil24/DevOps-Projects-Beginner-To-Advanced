# Day 05: Azure Application Security Groups with Terraform

## What are we building?

In Day 2, we created a Virtual Network with application and data subnets. In Day 4, we added Network Security Groups (NSGs) to control traffic at the subnet level.

Now we'll use **Application Security Groups (ASGs)** to group network interfaces by their application role. Instead of writing rules around changing IP addresses, we can write a rule such as:

> Allow traffic from the application ASG to the database ASG on TCP 1433.

This project creates two ASGs and one workload NSG. It attaches existing network interfaces (NICs) to the ASGs and associates the workload NSG with those NICs.

**This project does not create virtual machines or NICs.** You must supply the resource IDs of existing NICs.

## 1. Architecture

The design has two logical groups:

- `asg-dev-app`: NICs belonging to the application tier.
- `asg-dev-data`: NICs belonging to the database tier.

The workload NSG is associated with the supplied NICs. Its rules allow HTTPS to application-ASG members and SQL traffic from application-ASG members to database-ASG members.

```mermaid
flowchart TD
    Internet[Internet] -->|TCP 443| NSG[Workload NSG]
    NSG -->|Destination: app ASG| AppNIC[Application NICs]
    AppNIC -->|TCP 1433| NSG
    NSG -->|Source: app ASG / Destination: data ASG| DataNIC[Database NICs]
    AppASG[Application ASG] -. groups .-> AppNIC
    DataASG[Database ASG] -. groups .-> DataNIC
```

The diagram is a logical traffic-policy view. An ASG is not a subnet, VM, or firewall. It is a grouping of NICs that can be referenced in NSG rules.

## 2. ASG vs NSG

| Feature | Application Security Group | Network Security Group |
|---|---|---|
| Main purpose | Groups NICs by application role | Filters network traffic |
| Contains | References to network interfaces | Inbound and outbound security rules |
| Attached to | NICs | Subnets or NICs |
| Used for | Source/destination grouping in rules | Allow/deny decisions |
| Example | App tier or database tier | Allow TCP 443 or TCP 1433 |

An ASG does not filter traffic by itself. The NSG rule uses ASG membership to identify the source or destination.

## 3. Traffic rules in this project

| Priority | Direction | Source | Destination | Port | Action |
|---:|---|---|---|---:|---|
| 100 | Inbound | Internet | Application ASG | TCP 443 | Allow |
| 110 | Inbound | Application ASG | Database ASG | TCP 1433 | Allow |

The SQL rule is evaluated on inbound traffic at the destination NIC. The source ASG identifies the application NICs, and the destination ASG identifies the database NICs.

The workload NSG is associated with both sets of NICs. Azure's default inbound deny rule blocks other unmatched inbound traffic. The NSG is stateful, so return traffic for an allowed connection is automatically permitted.

## 4. How this fits with Day 4

Day 4 created subnet-level NSGs. Day 5 creates a separate NSG and associates it at NIC level.

When both subnet-level and NIC-level NSGs apply, traffic must be allowed by both. A deny in either applicable NSG blocks the traffic.

The Day 4 data-subnet SQL rule allows SQL from the application subnet address range. The Day 5 NIC-level rule adds a narrower check: the source NIC must belong to the application ASG and the destination NIC must belong to the data ASG.

The Day 4 app subnet NSG allows inbound HTTPS from the Internet. Day 5 also includes an HTTPS rule in the NIC-level NSG, otherwise the NIC-level default inbound deny could block that traffic.

Keep resource ownership separate. Do not manage Day 4 NSGs or subnet associations again in this configuration.

## 5. Important prerequisites

Before running Terraform, you need:

- An Azure subscription and an existing Resource Group.
- Existing application-tier and database-tier NICs.
- The NICs and ASGs in the same Azure region.
- Permission to create ASGs and NSGs and update NIC associations.
- Permission to read the existing NICs.
- Terraform 1.5 or later and AzureRM provider 5.14.x.
- Azure CLI authentication for local testing, or an appropriately configured identity in CI/CD.

The NICs must be suitable for ASG membership. A NIC can be associated with multiple ASGs, but Azure imposes platform limits. Check current Azure limits before designing a large deployment.

**Association ownership matters:** this Terraform configuration manages the ASG memberships and NIC-level NSG associations for the NIC IDs supplied. If those associations are already managed by another Terraform state or process, coordinate the ownership change before applying.

## 6. Folder structure

```text
Day-05-Azure-Application-Security-Groups/
|
|-- versions.tf
|-- providers.tf
|-- variables.tf
|-- main.tf
|-- associations.tf
|-- security-rules.tf
|-- outputs.tf
|-- terraform.tfvars.example
|-- README.md
```

| File | Purpose |
|---|---|
| versions.tf | Terraform and provider version requirements |
| providers.tf | AzureRM provider configuration |
| variables.tf | Resource Group, region, environment and NIC ID inputs |
| main.tf | Creates two ASGs and the workload NSG |
| associations.tf | Adds NICs to ASGs and associates the workload NSG |
| security-rules.tf | Defines HTTPS and app-to-data SQL rules |
| outputs.tf | Exposes ASG, NSG and NIC IDs |
| terraform.tfvars.example | Example input values |

## 7. Configure provider and variables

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

### providers.tf

```hcl
provider "azurerm" {
  features {}
}
```

For local testing:

```bash
az login
az account set --subscription "<subscription-id>"
az account show --output table
```

### variables.tf

The important inputs are `app_nic_ids` and `data_nic_ids`. They accept lists of existing NIC resource IDs. Validation ensures at least one NIC is supplied for each tier.

```hcl
variable "resource_group_name" {
  description = "Existing Resource Group for the network interfaces and security resources"
  type        = string
}

variable "location" {
  description = "Azure region for the Application Security Groups and NSG"
  type        = string
  default     = "Central India"
}

variable "environment" {
  description = "Deployment environment"
  type        = string

  validation {
    condition     = contains(["dev", "qa", "prod"], var.environment)
    error_message = "Environment must be dev, qa or prod."
  }
}

variable "app_nic_ids" {
  description = "Resource IDs of existing application-tier network interfaces"
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.app_nic_ids) > 0
    error_message = "Provide at least one application network interface ID."
  }
}

variable "data_nic_ids" {
  description = "Resource IDs of existing database-tier network interfaces"
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.data_nic_ids) > 0
    error_message = "Provide at least one database network interface ID."
  }
}

variable "tags" {
  description = "Tags applied to Application Security Groups and the NSG"
  type        = map(string)
  default     = {}
}
```

## 8. Create the ASGs and workload NSG

### main.tf

```hcl
resource "azurerm_application_security_group" "app" {
  name                = "asg-${var.environment}-app"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_application_security_group" "data" {
  name                = "asg-${var.environment}-data"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_network_security_group" "workload" {
  name                = "nsg-${var.environment}-workload"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}
```

We create two ASGs because application and database NICs have different roles. The workload NSG contains the rules that use those groups.

## 9. Associate NICs with ASGs and the NSG

### associations.tf

```hcl
resource "azurerm_network_interface_application_security_group_association" "app" {
  for_each = toset(var.app_nic_ids)

  network_interface_id          = each.value
  application_security_group_id = azurerm_application_security_group.app.id
}

resource "azurerm_network_interface_application_security_group_association" "data" {
  for_each = toset(var.data_nic_ids)

  network_interface_id          = each.value
  application_security_group_id = azurerm_application_security_group.data.id
}

locals {
  workload_nic_ids = toset(concat(var.app_nic_ids, var.data_nic_ids))
}

resource "azurerm_network_interface_security_group_association" "workload" {
  for_each = local.workload_nic_ids

  network_interface_id      = each.value
  network_security_group_id = azurerm_network_security_group.workload.id
}
```

Why use `for_each`?

If you provide three application NIC IDs, Terraform creates three ASG association resources. The same approach works for the database NICs.

The `toset()` conversion removes duplicate IDs. The local value combines both NIC lists so the same workload NSG can be associated with every supplied NIC.

## 10. Define NSG rules using ASGs

### security-rules.tf

**Allow HTTPS to application ASG members:**

```hcl
resource "azurerm_network_security_rule" "allow_https_to_app" {
  name                                       = "Allow-HTTPS-To-App-ASG"
  priority                                   = 100
  direction                                  = "Inbound"
  access                                     = "Allow"
  protocol                                   = "Tcp"
  source_port_range                          = "*"
  destination_port_range                     = "443"
  source_address_prefix                      = "Internet"
  destination_application_security_group_ids = [azurerm_application_security_group.app.id]
  resource_group_name                        = var.resource_group_name
  network_security_group_name                = azurerm_network_security_group.workload.name
}
```

This rule targets NICs that belong to the application ASG. If an application NIC is added to the ASG later, the rule can apply to it without changing the rule's destination IP range.

**Allow SQL from application ASG to database ASG members:**

```hcl
resource "azurerm_network_security_rule" "allow_app_to_data_sql" {
  name                                       = "Allow-App-ASG-To-Data-ASG-SQL"
  priority                                   = 110
  direction                                  = "Inbound"
  access                                     = "Allow"
  protocol                                   = "Tcp"
  source_port_range                          = "*"
  destination_port_range                     = "1433"
  source_application_security_group_ids      = [azurerm_application_security_group.app.id]
  destination_application_security_group_ids = [azurerm_application_security_group.data.id]
  resource_group_name                        = var.resource_group_name
  network_security_group_name                = azurerm_network_security_group.workload.name
}
```

This rule is evaluated on inbound traffic to the database NIC. The source must be a NIC in the application ASG, and the destination must be a NIC in the database ASG.

## 11. Outputs

### outputs.tf

```hcl
output "app_asg_id" {
  description = "ID of the application-tier Application Security Group"
  value       = azurerm_application_security_group.app.id
}

output "data_asg_id" {
  description = "ID of the database-tier Application Security Group"
  value       = azurerm_application_security_group.data.id
}

output "workload_nsg_id" {
  description = "ID of the NSG associated with the supplied workload NICs"
  value       = azurerm_network_security_group.workload.id
}

output "associated_workload_nic_ids" {
  description = "Network interface IDs associated with the workload NSG"
  value       = keys(azurerm_network_interface_security_group_association.workload)
}
```

## 12. Example input file

Copy `terraform.tfvars.example` to `terraform.tfvars` and replace the placeholder NIC IDs with actual resource IDs.

```hcl
resource_group_name = "rg-terraform-modules-dev"
location            = "Central India"
environment         = "dev"

app_nic_ids = [
  "/subscriptions/<subscription-id>/resourceGroups/<resource-group>/providers/Microsoft.Network/networkInterfaces/<app-nic-name>"
]

data_nic_ids = [
  "/subscriptions/<subscription-id>/resourceGroups/<resource-group>/providers/Microsoft.Network/networkInterfaces/<data-nic-name>"
]

tags = {
  Environment = "dev"
  ManagedBy   = "Terraform"
  Project     = "Day-05-ASG"
}
```

Do not commit real environment-specific values or secrets.

## 13. Run Terraform

Run the commands from this project directory.

```bash
terraform fmt -recursive
terraform init
terraform validate
terraform plan -out=tfplan
```

Review the plan carefully. It should create:

- Two Application Security Groups.
- One workload NSG.
- One ASG association for each supplied NIC.
- One NSG association for each unique supplied NIC.
- Two NSG rules.

It should not create or replace the existing NICs or VMs.

Only apply after checking the planned NIC associations and confirming that another Terraform state or team does not own them.

```bash
terraform apply tfplan
```

## 14. Verify in Azure

List the ASGs:

```bash
az network asg list \
  --resource-group "<resource-group-name>" \
  --output table
```

Show the application ASG:

```bash
az network asg show \
  --resource-group "<resource-group-name>" \
  --name "asg-dev-app"
```

Show the workload NSG rules:

```bash
az network nsg rule list \
  --resource-group "<resource-group-name>" \
  --nsg-name "nsg-dev-workload" \
  --output table
```

Inspect a NIC and its ASG membership:

```bash
az network nic show \
  --ids "<network-interface-resource-id>" \
  --query "{name:name, asgs:ipConfigurations[].applicationSecurityGroups[].id, nsg:networkSecurityGroup.id}" \
  --output json
```

Also review the effective security rules for a NIC in the Azure portal or using the Network Watcher tools. The effective result includes applicable subnet and NIC security rules.

## 15. Clean up

Run:

```bash
terraform destroy
```

Review the destroy plan before confirming. This configuration should remove the ASGs, workload NSG, rules and associations it manages. It should not delete the existing NICs or virtual machines.

Keep the Terraform state until cleanup has completed successfully.

## 16. Common troubleshooting

| Issue | What to check |
|---|---|
| NIC not found | Verify the complete NIC resource ID and subscription |
| ASG association fails | Confirm the NIC and ASG are in the same Azure region |
| NSG association conflict | Check whether another NSG is already associated with the NIC |
| ASG membership conflict | Check existing ASG memberships and ownership |
| Unexpected traffic block | Review both subnet and NIC effective security rules |
| Rule validation error | Confirm source/destination ASG IDs and supported rule fields |
| Permission denied | Check RBAC permissions for ASG, NSG and NIC association operations |

## 17. Production considerations

- Use clear ownership for NIC, ASG and NSG associations.
- Avoid changing an existing NIC's NSG association without checking its current configuration.
- Keep ASG membership aligned with workload roles.
- Review subnet-level and NIC-level effective rules together.
- Use narrow rules and only the ports the application needs.
- Consider centralized network inspection where required.
- Protect Terraform state and use controlled identities in pipelines.
- Validate Azure platform limits before scaling the number of ASGs and NIC associations.

ASGs make NSG rules easier to maintain, but they do not replace network segmentation, identity controls, host firewalls or application security.

## 18. Interview questions

**Q1. What is an Application Security Group?**

An ASG groups network interfaces by application role. NSG rules can use the ASG as a source or destination instead of relying on manually maintained IP address ranges.

**Q2. What is the difference between an ASG and an NSG?**

An ASG is a logical group of NICs. An NSG contains the rules that allow or deny network traffic.

**Q3. Can an ASG be associated with a subnet?**

No. ASGs are associated with network interfaces. NSGs can be associated with subnets or NICs.

**Q4. How can an NSG rule allow application-to-database traffic using ASGs?**

Use the source ASG ID and destination ASG ID in an inbound rule on the destination-side NSG, with the required protocol and port.

**Q5. What happens when both subnet and NIC NSGs are applied?**

Traffic must be allowed by both applicable NSGs. A deny in either one blocks the traffic.

**Q6. Why did we use Terraform `for_each` for NIC associations?**

It creates one association resource per NIC ID, so the same configuration can support multiple application and database NICs.

**Q7. Does an ASG filter network traffic by itself?**

No. The NSG evaluates the rule. The ASG provides the logical source or destination grouping used by that rule.

**Q8. How would you troubleshoot a connection that is blocked?**

Check the NIC's ASG membership, NSG rules and priorities, subnet-level NSG, NIC-level NSG, effective security rules, routing and any other network controls.

## 19. Official references

- Azure Application Security Groups: https://learn.microsoft.com/en-us/azure/virtual-network/application-security-groups
- Azure Network Security Groups: https://learn.microsoft.com/en-us/azure/virtual-network/network-security-groups-overview
- AzureRM Application Security Group resource: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/application_security_group
- AzureRM NIC-ASG association: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_interface_application_security_group_association
- AzureRM NIC-NSG association: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_interface_security_group_association
- AzureRM NSG rule resource: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_security_rule

---

**Day 05: Azure Application Security Groups with Terraform**

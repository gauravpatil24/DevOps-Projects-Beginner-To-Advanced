variable "resource_group_name" {
  description = "Existing Resource Group containing the VNet"
  type        = string
  default     = "rg-terraform-modules-dev"
}

variable "virtual_network_name" {
  description = "Existing Virtual Network name"
  type        = string
  default     = "vnet-dev"
}

variable "private_endpoint_subnet_name" {
  description = "Dedicated subnet name for Private Endpoints"
  type        = string
  default     = "snet-private-endpoints"
}

variable "private_endpoint_subnet_address_prefixes" {
  description = "Unused address range within the existing VNet"
  type        = list(string)
  default     = ["10.20.3.0/24"]
}

variable "storage_account_name" {
  description = "Globally unique name: 3-24 lowercase letters and numbers"
  type        = string
  validation {
    condition     = can(regex("^[a-z0-9]{3,24}$", var.storage_account_name))
    error_message = "Use 3-24 lowercase letters or numbers only."
  }
}

variable "tags" {
  description = "Tags applied to resources created by this project"
  type        = map(string)
  default = {
    Environment = "dev"
    ManagedBy   = "Terraform"
    Project     = "Day-06-Private-Endpoint"
  }
}

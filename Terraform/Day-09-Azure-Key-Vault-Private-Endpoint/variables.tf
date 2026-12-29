variable "resource_group_name" {
  description = "Existing Resource Group containing the VNet and Private Endpoint subnet"
  type        = string
  default     = "rg-terraform-modules-dev"
}

variable "virtual_network_name" {
  description = "Existing Virtual Network name"
  type        = string
  default     = "vnet-dev"
}

variable "private_endpoint_subnet_name" {
  description = "Existing dedicated Private Endpoint subnet"
  type        = string
  default     = "snet-private-endpoints"
}

variable "key_vault_name" {
  description = "Globally unique Key Vault name: 3-24 characters, starts with a letter and uses letters, numbers or hyphens"
  type        = string
  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9-]{1,22}[A-Za-z0-9]$", var.key_vault_name))
    error_message = "Use 3-24 characters; start with a letter, end with a letter or number, and use only letters, numbers or hyphens."
  }
}

variable "principal_object_id" {
  description = "Microsoft Entra object ID of the user, group or service principal that can read secrets in this vault"
  type        = string
  validation {
    condition     = can(regex("^[0-9a-fA-F-]{36}$", var.principal_object_id))
    error_message = "Provide a valid Microsoft Entra object ID in GUID format."
  }
}

variable "tags" {
  description = "Tags applied to resources created by this project"
  type        = map(string)
  default = {
    Environment = "dev"
    ManagedBy   = "Terraform"
    Project     = "Day-09-Key-Vault-Private-Endpoint"
  }
}

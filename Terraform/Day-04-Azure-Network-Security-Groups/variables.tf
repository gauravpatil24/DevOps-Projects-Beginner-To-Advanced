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

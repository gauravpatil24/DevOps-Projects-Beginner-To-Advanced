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

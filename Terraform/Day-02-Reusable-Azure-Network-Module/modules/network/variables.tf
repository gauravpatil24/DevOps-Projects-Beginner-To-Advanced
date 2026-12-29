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
  description = "Map of subnet names and address prefixes"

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

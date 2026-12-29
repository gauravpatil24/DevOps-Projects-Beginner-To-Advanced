variable "resource_group_name" {
  description = "Resource Group containing the existing Storage Account and VNet."
  type        = string
  default     = "rg-terraform-modules-dev"
}

variable "storage_account_name" {
  description = "Name of the existing Storage Account created in the earlier private endpoint lab."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{3,24}$", var.storage_account_name))
    error_message = "Use 3-24 lowercase letters or numbers."
  }
}

variable "virtual_network_name" {
  description = "Existing VNet used by the Private Endpoint."
  type        = string
  default     = "vnet-dev"
}

variable "private_endpoint_subnet_name" {
  description = "Existing dedicated Private Endpoint subnet."
  type        = string
  default     = "snet-private-endpoints"
}

variable "request_message" {
  description = "Short explanation shown to the Storage Account owner with the approval request."
  type        = string
  default     = "Please approve this Blob Private Endpoint for the application workload."

  validation {
    condition     = length(var.request_message) <= 140
    error_message = "The request message must be 140 characters or fewer. Service-specific limits may be shorter."
  }
}

variable "tags" {
  description = "Tags applied to resources created by this lab."
  type        = map(string)
  default = {
    environment = "lab"
    project     = "private-endpoint-manual-approval"
    managed_by  = "terraform"
  }
}

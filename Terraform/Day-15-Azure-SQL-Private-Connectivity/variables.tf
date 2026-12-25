variable "resource_group_name" {
  description = "Existing resource group in which the Azure SQL resources will be created."
  type        = string
  default     = "rg-terraform-modules-dev"
}

variable "virtual_network_name" {
  description = "Existing VNet that will be linked to the SQL Private DNS zone."
  type        = string
  default     = "vnet-dev"
}

variable "private_endpoint_subnet_name" {
  description = "Existing dedicated subnet for Private Endpoints."
  type        = string
  default     = "snet-private-endpoints"
}

variable "sql_server_name" {
  description = "Globally unique Azure SQL logical server name (3-63 lowercase letters, numbers, or hyphens)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.sql_server_name))
    error_message = "The SQL server name must be 3-63 characters, start and end with a letter or number, and contain only lowercase letters, numbers, or hyphens."
  }
}

variable "sql_database_name" {
  description = "Name of the Azure SQL database."
  type        = string
  default     = "appdb"
}

variable "sql_admin_login" {
  description = "SQL administrator login name. Do not use personal or confidential information."
  type        = string
  sensitive   = true
}

variable "sql_admin_password" {
  description = "SQL administrator password. Supply through TF_VAR_sql_admin_password; do not commit it in a tfvars file."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "sql_admin_password_version" {
  description = "Increment this value when rotating the write-only SQL administrator password."
  type        = number
  default     = 1
}

variable "database_sku_name" {
  description = "Azure SQL database compute/service tier. Basic is selected for this learning lab."
  type        = string
  default     = "Basic"
}

variable "tags" {
  description = "Tags applied to the SQL resources."
  type        = map(string)
  default = {
    environment = "lab"
    project     = "azure-sql-private-connectivity"
    managed_by  = "terraform"
  }
}

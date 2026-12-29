output "resource_group_name" {
  description = "Name of the created Resource Group"
  value       = azurerm_resource_group.main.name
}

output "virtual_network_id" {
  description = "ID of the created Virtual Network"
  value       = module.network.virtual_network_id
}

output "subnet_ids" {
  description = "Map of subnet names and their resource IDs"
  value       = module.network.subnet_ids
}

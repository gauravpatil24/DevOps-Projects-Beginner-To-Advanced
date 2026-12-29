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

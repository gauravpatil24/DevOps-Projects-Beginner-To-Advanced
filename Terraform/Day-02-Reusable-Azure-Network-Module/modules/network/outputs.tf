output "virtual_network_id" {
  description = "ID of the created Virtual Network"
  value       = azurerm_virtual_network.this.id
}

output "subnet_ids" {
  description = "Map of subnet names and their resource IDs"

  value = {
    for name, subnet in azurerm_subnet.this :
    name => subnet.id
  }
}

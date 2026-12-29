output "key_vault_id" {
  description = "Resource ID of the Key Vault"
  value       = azurerm_key_vault.private.id
}

output "key_vault_name" {
  description = "Name of the Key Vault"
  value       = azurerm_key_vault.private.name
}

output "key_vault_uri" {
  description = "Vault URI used by clients"
  value       = azurerm_key_vault.private.vault_uri
}

output "private_endpoint_id" {
  description = "Resource ID of the Key Vault Private Endpoint"
  value       = azurerm_private_endpoint.key_vault.id
}

output "private_endpoint_private_ip" {
  description = "Private IP assigned to the Key Vault Private Endpoint"
  value       = azurerm_private_endpoint.key_vault.private_service_connection[0].private_ip_address
}

output "private_dns_zone_id" {
  description = "Resource ID of the Key Vault Private DNS zone"
  value       = azurerm_private_dns_zone.key_vault.id
}

output "private_dns_vnet_link_id" {
  description = "Resource ID of the Key Vault Private DNS VNet link"
  value       = azurerm_private_dns_zone_virtual_network_link.key_vault.id
}

output "role_assignment_id" {
  description = "Resource ID of the Key Vault Secrets User role assignment"
  value       = azurerm_role_assignment.key_vault_secrets_user.id
}

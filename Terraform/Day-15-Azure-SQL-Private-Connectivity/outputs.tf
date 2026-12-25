output "sql_server_id" {
  description = "Resource ID of the Azure SQL logical server."
  value       = azurerm_mssql_server.sql.id
}

output "sql_server_fqdn" {
  description = "Fully qualified DNS name used by SQL clients."
  value       = azurerm_mssql_server.sql.fully_qualified_domain_name
}

output "sql_database_id" {
  description = "Resource ID of the Azure SQL database."
  value       = azurerm_mssql_database.app.id
}

output "sql_server_public_network_access_enabled" {
  description = "Confirms whether public network access is enabled on the logical server."
  value       = azurerm_mssql_server.sql.public_network_access_enabled
}

output "sql_private_endpoint_id" {
  description = "Resource ID of the SQL Private Endpoint."
  value       = azurerm_private_endpoint.sql.id
}

output "sql_private_endpoint_ip" {
  description = "Private IP assigned to the SQL Private Endpoint."
  value       = azurerm_private_endpoint.sql.private_service_connection[0].private_ip_address
}

output "sql_private_endpoint_connection_status" {
  description = "Approval and connection status reported by the SQL Private Link connection."
  value       = azurerm_private_endpoint.sql.private_service_connection[0].status
}

output "sql_private_dns_zone_id" {
  description = "Resource ID of the SQL Private DNS zone."
  value       = azurerm_private_dns_zone.sql.id
}

output "sql_private_dns_vnet_link_id" {
  description = "Resource ID of the SQL Private DNS VNet link."
  value       = azurerm_private_dns_zone_virtual_network_link.sql.id
}

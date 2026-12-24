output "sql_server_id" {
  description = "Resource ID of the Azure SQL logical server. Used by the Private Endpoint stage."
  value       = azurerm_mssql_server.sql.id
}

output "sql_server_fqdn" {
  description = "Fully qualified DNS name of the Azure SQL logical server."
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

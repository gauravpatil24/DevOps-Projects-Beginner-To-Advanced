output "storage_account_id" {
  description = "Resource ID of the private Storage Account"
  value       = azurerm_storage_account.private.id
}

output "storage_account_name" {
  description = "Name of the private Storage Account"
  value       = azurerm_storage_account.private.name
}

output "storage_account_primary_blob_endpoint" {
  description = "Blob endpoint; private DNS integration is added in Day 08"
  value       = azurerm_storage_account.private.primary_blob_endpoint
}

output "private_endpoint_subnet_id" {
  description = "Resource ID of the dedicated Private Endpoint subnet"
  value       = azurerm_subnet.private_endpoints.id
}

output "private_endpoint_id" {
  description = "Resource ID of the Blob Private Endpoint"
  value       = azurerm_private_endpoint.storage_blob.id
}

output "private_endpoint_private_ip" {
  description = "Private IP assigned to the Blob Private Endpoint"
  value       = azurerm_private_endpoint.storage_blob.private_service_connection[0].private_ip_address
}

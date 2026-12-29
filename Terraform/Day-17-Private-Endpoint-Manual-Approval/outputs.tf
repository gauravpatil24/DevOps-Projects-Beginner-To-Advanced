output "target_storage_account_id" {
  description = "Resource ID of the existing Storage Account receiving the connection request."
  value       = data.azurerm_storage_account.target.id
}

output "private_endpoint_id" {
  description = "ID of the manually approved Private Endpoint request."
  value       = azurerm_private_endpoint.storage_blob_manual.id
}

output "private_endpoint_ip" {
  description = "Private IP allocated to the endpoint. An IP may exist while approval is still pending."
  value       = azurerm_private_endpoint.storage_blob_manual.private_service_connection[0].private_ip_address
}

output "private_endpoint_connection_status" {
  description = "Current connection state reported by Azure: Pending, Approved, Rejected or Disconnected."
  value       = azurerm_private_endpoint.storage_blob_manual.private_service_connection[0].status
}

output "private_dns_zone_id" {
  description = "ID of the Blob Private DNS zone."
  value       = azurerm_private_dns_zone.blob.id
}

output "private_dns_vnet_link_id" {
  description = "ID of the VNet link for Blob private DNS."
  value       = azurerm_private_dns_zone_virtual_network_link.blob.id
}

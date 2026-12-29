resource "azurerm_private_endpoint" "storage_blob_manual" {
  name                = "pe-${var.storage_account_name}-blob-manual"
  location            = data.azurerm_resource_group.existing.location
  resource_group_name = data.azurerm_resource_group.existing.name
  subnet_id           = data.azurerm_subnet.private_endpoints.id

  private_service_connection {
    name                           = "psc-${var.storage_account_name}-blob-manual"
    private_connection_resource_id = data.azurerm_storage_account.target.id
    subresource_names              = ["blob"]
    is_manual_connection           = true
    request_message                = var.request_message
  }

  private_dns_zone_group {
    name                 = "blob-private-dns-zone-group"
    private_dns_zone_ids = [azurerm_private_dns_zone.blob.id]
  }

  tags = var.tags
}

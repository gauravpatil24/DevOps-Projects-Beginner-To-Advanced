# Permit HTTPS from the Internet to NICs that belong to the application ASG.
resource "azurerm_network_security_rule" "allow_https_to_app" {
  name                                       = "Allow-HTTPS-To-App-ASG"
  priority                                   = 100
  direction                                  = "Inbound"
  access                                     = "Allow"
  protocol                                   = "Tcp"
  source_port_range                          = "*"
  destination_port_range                     = "443"
  source_address_prefix                      = "Internet"
  destination_application_security_group_ids = [azurerm_application_security_group.app.id]
  resource_group_name                        = var.resource_group_name
  network_security_group_name                = azurerm_network_security_group.workload.name
}

# Permit SQL only from application-ASG NICs to database-ASG NICs.
resource "azurerm_network_security_rule" "allow_app_to_data_sql" {
  name                                       = "Allow-App-ASG-To-Data-ASG-SQL"
  priority                                   = 110
  direction                                  = "Inbound"
  access                                     = "Allow"
  protocol                                   = "Tcp"
  source_port_range                          = "*"
  destination_port_range                     = "1433"
  source_application_security_group_ids      = [azurerm_application_security_group.app.id]
  destination_application_security_group_ids = [azurerm_application_security_group.data.id]
  resource_group_name                        = var.resource_group_name
  network_security_group_name                = azurerm_network_security_group.workload.name
}

resource "azurerm_application_security_group" "app" {
  name                = "asg-${var.environment}-app"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_application_security_group" "data" {
  name                = "asg-${var.environment}-data"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_network_security_group" "workload" {
  name                = "nsg-${var.environment}-workload"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

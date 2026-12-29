data "azurerm_resource_group" "existing" {
  name = var.resource_group_name
}

resource "azurerm_mssql_server" "sql" {
  name                = var.sql_server_name
  resource_group_name = data.azurerm_resource_group.existing.name
  location            = data.azurerm_resource_group.existing.location
  version             = "12.0"

  administrator_login                      = var.sql_admin_login
  administrator_login_password_wo         = var.sql_admin_password
  administrator_login_password_wo_version = var.sql_admin_password_version

  minimum_tls_version           = "1.2"
  public_network_access_enabled = false

  tags = var.tags
}

resource "azurerm_mssql_database" "app" {
  name        = var.sql_database_name
  server_id   = azurerm_mssql_server.sql.id
  sku_name    = var.database_sku_name
  max_size_gb = 2

  tags = var.tags
}

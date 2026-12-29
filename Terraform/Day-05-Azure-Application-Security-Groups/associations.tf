resource "azurerm_network_interface_application_security_group_association" "app" {
  for_each = toset(var.app_nic_ids)

  network_interface_id          = each.value
  application_security_group_id = azurerm_application_security_group.app.id
}

resource "azurerm_network_interface_application_security_group_association" "data" {
  for_each = toset(var.data_nic_ids)

  network_interface_id          = each.value
  application_security_group_id = azurerm_application_security_group.data.id
}

locals {
  workload_nic_ids = toset(concat(var.app_nic_ids, var.data_nic_ids))
}

resource "azurerm_network_interface_security_group_association" "workload" {
  for_each = local.workload_nic_ids

  network_interface_id      = each.value
  network_security_group_id = azurerm_network_security_group.workload.id
}

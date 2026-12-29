output "app_asg_id" {
  description = "ID of the application-tier Application Security Group"
  value       = azurerm_application_security_group.app.id
}

output "data_asg_id" {
  description = "ID of the database-tier Application Security Group"
  value       = azurerm_application_security_group.data.id
}

output "workload_nsg_id" {
  description = "ID of the NSG associated with the supplied workload NICs"
  value       = azurerm_network_security_group.workload.id
}

output "associated_workload_nic_ids" {
  description = "Network interface IDs associated with the workload NSG"
  value       = keys(azurerm_network_interface_security_group_association.workload)
}

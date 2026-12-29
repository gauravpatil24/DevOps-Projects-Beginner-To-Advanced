resource "azurerm_role_assignment" "key_vault_secrets_user" {
  scope                = azurerm_key_vault.private.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = var.principal_object_id
}

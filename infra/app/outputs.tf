output "resource_group" {
  value = azurerm_resource_group.lab.name
}

output "key_vault_name" {
  value = azurerm_key_vault.lab.name
}

output "container_registry" {
  value = azurerm_container_registry.lab.login_server
}

output "log_analytics_workspace" {
  value = azurerm_log_analytics_workspace.lab.name
}

output "app_url" {
  value = "https://${azurerm_container_app.app.ingress[0].fqdn}"
}

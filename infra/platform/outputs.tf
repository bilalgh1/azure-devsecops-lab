# Identifiers to store as GitHub Actions secrets (they are not credentials,
# but storing them as secrets masks them in the public workflow logs).

output "azure_client_id_plan" {
  value = azurerm_user_assigned_identity.gh_plan.client_id
}

output "azure_client_id_apply" {
  value = azurerm_user_assigned_identity.gh_apply.client_id
}

output "azure_tenant_id" {
  value = azurerm_user_assigned_identity.gh_apply.tenant_id
}

output "azure_client_id_build" {
  value = azurerm_user_assigned_identity.gh_build.client_id
}

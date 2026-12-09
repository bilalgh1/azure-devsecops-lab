# Terraform refreshes a container app by calling "listSecrets" on it, even when the
# app defines no secret. The built-in Reader role deliberately excludes this action
# (secrets are sensitive), so the read-only plan identity failed with a 403 once
# the container app existed.
#
# Instead of a broad role (Contributor), the plan identity gets a custom role
# with this single action, limited to the app resource group.

resource "azurerm_role_definition" "container_app_secrets_reader" {
  name        = "Container App Secrets Reader (lab plan)"
  scope       = data.azurerm_resource_group.app.id
  description = "Lets the read-only Terraform plan identity refresh container apps (listSecrets only)."

  permissions {
    actions = ["Microsoft.App/containerApps/listSecrets/action"]
  }

  assignable_scopes = [data.azurerm_resource_group.app.id]
}

resource "azurerm_role_assignment" "gh_plan_container_app_secrets" {
  scope              = data.azurerm_resource_group.app.id
  role_definition_id = azurerm_role_definition.container_app_secrets_reader.role_definition_resource_id
  principal_id       = azurerm_user_assigned_identity.gh_plan.principal_id
  principal_type     = "ServicePrincipal"
}

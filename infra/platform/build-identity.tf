# ---------- Build identity (push images only) ----------
#
# Used by the "build" job on pushes to main. It can publish images to the
# registry and nothing else: no access to the Terraform state, the Key Vault
# or any other resource.

data "azurerm_container_registry" "app" {
  name                = var.container_registry
  resource_group_name = var.app_resource_group
}

resource "azurerm_user_assigned_identity" "gh_build" {
  name                = "id-github-build"
  location            = azurerm_resource_group.platform.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "gh_build_main" {
  name                      = "github-main-branch"
  user_assigned_identity_id = azurerm_user_assigned_identity.gh_build.id
  issuer                    = local.github_issuer
  audience                  = local.github_audience
  subject                   = "repo:${var.github_repository}:ref:refs/heads/main"
}

resource "azurerm_role_assignment" "gh_build_acr_push" {
  scope                = data.azurerm_container_registry.app.id
  role_definition_name = "AcrPush"
  principal_id         = azurerm_user_assigned_identity.gh_build.principal_id
  principal_type       = "ServicePrincipal"
}

# Lets "az acr login" resolve the registry. Read-only, registry scope only.
resource "azurerm_role_assignment" "gh_build_acr_reader" {
  scope                = data.azurerm_container_registry.app.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.gh_build.principal_id
  principal_type       = "ServicePrincipal"
}

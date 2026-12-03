# Pipeline identities for GitHub Actions, with OIDC federation: no client secret exists.
#
# Two identities, two privilege levels:
#   - plan  : read-only on the app resource group, used on pull requests and on main
#   - apply : can change the app resource group, only from the "production" environment
#             (which requires a manual approval in GitHub)
#
# Both live in a separate resource group that the pipeline cannot touch:
# the pipeline cannot change its own permissions.

locals {
  tags = {
    project    = "devsecops-lab"
    managed_by = "terraform-platform"
    owner      = "bilalgh1"
  }

  github_issuer   = "https://token.actions.githubusercontent.com"
  github_audience = ["api://AzureADTokenExchange"]

  # Built-in role IDs the apply identity is allowed to assign (and nothing else).
  assignable_roles = join(", ", [
    "7f951dda-4ed3-4680-a7ca-43fe172d538d", # AcrPull
    "4633458b-17de-408a-b874-0445c86b69e6", # Key Vault Secrets User
    "b86a8fe4-44ce-4948-aee5-eccb2c155cd7", # Key Vault Secrets Officer
  ])
}

data "azurerm_resource_group" "app" {
  name = var.app_resource_group
}

data "azurerm_storage_account" "state" {
  name                = var.state_storage_account
  resource_group_name = var.state_resource_group
}

resource "azurerm_resource_group" "platform" {
  name     = "rg-platform-lab"
  location = var.location
  tags     = local.tags
}

# ---------- Plan identity (read-only) ----------

resource "azurerm_user_assigned_identity" "gh_plan" {
  name                = "id-github-plan"
  location            = azurerm_resource_group.platform.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "gh_plan_pr" {
  name                      = "github-pull-request"
  user_assigned_identity_id = azurerm_user_assigned_identity.gh_plan.id
  issuer                    = local.github_issuer
  audience                  = local.github_audience
  subject                   = "repo:${var.github_repository}:pull_request"
}

resource "azurerm_federated_identity_credential" "gh_plan_main" {
  name                      = "github-main-branch"
  user_assigned_identity_id = azurerm_user_assigned_identity.gh_plan.id
  issuer                    = local.github_issuer
  audience                  = local.github_audience
  subject                   = "repo:${var.github_repository}:ref:refs/heads/main"
}

resource "azurerm_role_assignment" "gh_plan_reader" {
  scope                = data.azurerm_resource_group.app.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.gh_plan.principal_id
  principal_type       = "ServicePrincipal"
}

# ---------- Apply identity (write, approval required) ----------

resource "azurerm_user_assigned_identity" "gh_apply" {
  name                = "id-github-apply"
  location            = azurerm_resource_group.platform.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "gh_apply_production" {
  name                      = "github-environment-production"
  user_assigned_identity_id = azurerm_user_assigned_identity.gh_apply.id
  issuer                    = local.github_issuer
  audience                  = local.github_audience
  subject                   = "repo:${var.github_repository}:environment:production"
}

resource "azurerm_role_assignment" "gh_apply_contributor" {
  scope                = data.azurerm_resource_group.app.id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.gh_apply.principal_id
  principal_type       = "ServicePrincipal"
}

# Contributor cannot assign roles. The app needs a few role assignments
# (e.g. AcrPull for its managed identity), so the apply identity gets a
# *constrained* RBAC Administrator role: it can only assign or remove the
# three roles listed above, never Owner, Contributor or User Access Administrator.
resource "azurerm_role_assignment" "gh_apply_rbac_constrained" {
  scope                = data.azurerm_resource_group.app.id
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = azurerm_user_assigned_identity.gh_apply.principal_id
  principal_type       = "ServicePrincipal"
  condition_version    = "2.0"
  condition            = <<-EOT
    (
      (
        !(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})
      )
      OR
      (
        @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.assignable_roles}}
      )
    )
    AND
    (
      (
        !(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})
      )
      OR
      (
        @Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.assignable_roles}}
      )
    )
  EOT
}

# ---------- Access to the Terraform state (both identities) ----------
# Blob data role: read/write the state and take the lock (blob lease).
# Reader: lets the backend read the storage account properties.

resource "azurerm_role_assignment" "gh_plan_state_data" {
  scope                = data.azurerm_storage_account.state.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.gh_plan.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "gh_plan_state_reader" {
  scope                = data.azurerm_storage_account.state.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.gh_plan.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "gh_apply_state_data" {
  scope                = data.azurerm_storage_account.state.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.gh_apply.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "gh_apply_state_reader" {
  scope                = data.azurerm_storage_account.state.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.gh_apply.principal_id
  principal_type       = "ServicePrincipal"
}

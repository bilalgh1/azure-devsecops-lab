locals {
  tags = {
    project    = var.project
    managed_by = "terraform"
    owner      = "bilalgh1"
  }
}

# Some Azure names must be globally unique: a short random suffix avoids collisions.
resource "random_string" "suffix" {
  length  = 5
  upper   = false
  special = false
}

data "azurerm_client_config" "current" {}

resource "azurerm_resource_group" "lab" {
  name     = "rg-${var.project}"
  location = var.location
  tags     = local.tags
}

# Central log destination for every resource in the lab.
resource "azurerm_log_analytics_workspace" "lab" {
  name                = "log-${var.project}"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = local.tags
}

# Key Vault in RBAC mode: access is granted with Azure roles, not legacy access policies.
resource "azurerm_key_vault" "lab" {
  name                       = "kv-devsecops-${random_string.suffix.result}"
  location                   = azurerm_resource_group.lab.location
  resource_group_name        = azurerm_resource_group.lab.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false # lab only: allows a clean destroy (documented exception)
  tags                       = local.tags
}

# Every read or change of a secret is written to Log Analytics.
resource "azurerm_monitor_diagnostic_setting" "kv" {
  name                       = "diag-kv-to-law"
  target_resource_id         = azurerm_key_vault.lab.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.lab.id

  enabled_log {
    category = "AuditEvent"
  }
}

# The human admin can manage secrets (data plane). Owner alone would not be enough.
resource "azurerm_role_assignment" "admin_kv_secrets" {
  scope                = azurerm_key_vault.lab.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = var.admin_object_id
}

# Private container registry. The admin user (a shared password) stays disabled:
# pulls and pushes use Entra identities only.
resource "azurerm_container_registry" "lab" {
  name                = "acrdevsecops${random_string.suffix.result}"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  sku                 = "Basic"
  admin_enabled       = false
  tags                = local.tags
}

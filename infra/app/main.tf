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
  # Accepted risks (Checkov), see docs/04-devsecops-pipeline.md:
  #checkov:skip=CKV_AZURE_109:No VNet in this lab: Container Apps (consumption, no VNet integration) reach the vault over its public endpoint. Access is RBAC-only and audited.
  #checkov:skip=CKV_AZURE_189:Same reason as CKV_AZURE_109. In production: private endpoint and public access disabled.
  #checkov:skip=CKV2_AZURE_32:Same reason as CKV_AZURE_109. A private endpoint requires a VNet, out of scope for this lab.
  name                       = "kv-devsecops-${random_string.suffix.result}"
  location                   = azurerm_resource_group.lab.location
  resource_group_name        = azurerm_resource_group.lab.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = true # a deleted vault can always be recovered during the retention period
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
  # Accepted risks (Checkov), see docs/04-devsecops-pipeline.md.
  # These features require the Premium SKU (about 45 EUR/month) or Defender for Containers.
  # Compensating controls: Trivy scan BEFORE push, push restricted to the build identity,
  # admin user disabled, pulls through managed identity only.
  #checkov:skip=CKV_AZURE_139:Disabling public network access requires Premium + private endpoint.
  #checkov:skip=CKV_AZURE_164:Content trust requires Premium.
  #checkov:skip=CKV_AZURE_165:Geo-replication requires Premium; single-region lab.
  #checkov:skip=CKV_AZURE_166:Quarantine requires Premium; images are scanned by Trivy in the pipeline before push.
  #checkov:skip=CKV_AZURE_167:Retention policy requires Premium.
  #checkov:skip=CKV_AZURE_233:Zone redundancy requires Premium.
  #checkov:skip=CKV_AZURE_237:Dedicated data endpoints require Premium.
  #checkov:skip=CKV_AZURE_163:Registry scanning requires Defender for Containers; Trivy scans every image in the pipeline instead.
  name                = "acrdevsecops${random_string.suffix.result}"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  sku                 = "Basic"
  admin_enabled       = false
  tags                = local.tags
}

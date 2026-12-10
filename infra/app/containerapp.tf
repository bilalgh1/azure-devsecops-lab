# The application and its identity.
#
# Order matters: the identity and its roles are created BEFORE the container app,
# so that the very first image pull is already authorized. This is why a
# user-assigned identity is used instead of a system-assigned one (which would
# only exist once the app itself is created).

resource "azurerm_user_assigned_identity" "app" {
  name                = "id-app-devsecops"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags
}

# Pull images only: the app can never push or replace an image.
resource "azurerm_role_assignment" "app_acr_pull" {
  scope                = azurerm_container_registry.lab.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.app.principal_id
  principal_type       = "ServicePrincipal"
}

# Read secrets only: the app can never create, change or delete a secret.
resource "azurerm_role_assignment" "app_kv_secrets_user" {
  scope                = azurerm_key_vault.lab.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.app.principal_id
  principal_type       = "ServicePrincipal"
}

# Serverless container platform, with application logs sent to Log Analytics.
resource "azurerm_container_app_environment" "lab" {
  name                       = "cae-devsecops-lab"
  location                   = azurerm_resource_group.lab.location
  resource_group_name        = azurerm_resource_group.lab.name
  logs_destination           = "log-analytics"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.lab.id
  tags                       = local.tags

  # Azure adds a default "Consumption" workload profile that is not in this code.
  # Without this, every plan wants to remove it (permanent drift, see doc 05),
  # and a noisy plan is a plan nobody reads.
  lifecycle {
    ignore_changes = [workload_profile]
  }
}

resource "azurerm_container_app" "app" {
  name                         = "ca-devsecops-app"
  container_app_environment_id = azurerm_container_app_environment.lab.id
  resource_group_name          = azurerm_resource_group.lab.name
  revision_mode                = "Single"
  tags                         = local.tags

  # Azure places the app on the environment's default "Consumption" profile.
  # Declared explicitly so that the code matches reality and plans stay empty.
  workload_profile_name = "Consumption"

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app.id]
  }

  # Image pulls use the managed identity: no registry password anywhere.
  registry {
    server   = azurerm_container_registry.lab.login_server
    identity = azurerm_user_assigned_identity.app.id
  }

  # HTTPS only: plain HTTP is refused.
  ingress {
    external_enabled           = true
    target_port                = 8000
    allow_insecure_connections = false

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    # Scale to zero when idle: no cost when nobody uses the app.
    min_replicas = 0
    max_replicas = 1

    container {
      name   = "app"
      image  = var.app_image
      cpu    = 0.25
      memory = "0.5Gi"

      env {
        name  = "AZURE_CLIENT_ID"
        value = azurerm_user_assigned_identity.app.client_id
      }

      env {
        name  = "KEY_VAULT_URL"
        value = azurerm_key_vault.lab.vault_uri
      }

      # Only the secret NAME is known by Terraform. The secret itself is created
      # by hand, so its value never appears in the code or in the Terraform state.
      env {
        name  = "SECRET_NAME"
        value = var.secret_name
      }

      env {
        name  = "APP_VERSION"
        value = var.app_image
      }

      liveness_probe {
        transport = "HTTP"
        port      = 8000
        path      = "/health"
      }
    }
  }

  depends_on = [
    azurerm_role_assignment.app_acr_pull,
    azurerm_role_assignment.app_kv_secrets_user,
  ]
}

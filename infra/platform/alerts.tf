# Security alerts on control-plane changes that an attacker would use to gain
# privileges, remove guardrails or keep access (persistence).
# Activity Log alerts are free; they are "global" resources (allowed by the policy).

resource "azurerm_monitor_action_group" "security" {
  name                = "ag-security-lab"
  resource_group_name = azurerm_resource_group.platform.name
  short_name          = "secalerts"
  tags                = local.tags

  email_receiver {
    name                    = "security-owner"
    email_address           = var.alert_email
    use_common_alert_schema = true
  }
}

locals {
  security_alerts = {
    "role-assignment-created" = {
      operation   = "Microsoft.Authorization/roleAssignments/write"
      description = "A role assignment was created: possible privilege escalation."
    }
    "role-assignment-deleted" = {
      operation   = "Microsoft.Authorization/roleAssignments/delete"
      description = "A role assignment was deleted."
    }
    "policy-assignment-deleted" = {
      operation   = "Microsoft.Authorization/policyAssignments/delete"
      description = "A policy assignment was deleted: a guardrail may have been removed."
    }
    "federated-credential-written" = {
      operation   = "Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials/write"
      description = "A federated credential was created or changed: an external repository may now obtain Azure tokens (persistence)."
    }
  }
}

resource "azurerm_monitor_activity_log_alert" "security" {
  for_each = local.security_alerts

  name                = "alert-${each.key}"
  resource_group_name = azurerm_resource_group.platform.name
  location            = "global"
  scopes              = [data.azurerm_subscription.current.id]
  description         = each.value.description
  tags                = local.tags

  criteria {
    category       = "Administrative"
    operation_name = each.value.operation
  }

  action {
    action_group_id = azurerm_monitor_action_group.security.id
  }
}

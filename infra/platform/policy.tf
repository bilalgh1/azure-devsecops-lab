# Guardrails at subscription level: resources and resource groups can only be
# created in France Central. A stolen identity cannot spin up VMs in another region.
# These assignments were first created by the app layer, then imported here.

data "azurerm_subscription" "current" {}

import {
  to = azurerm_subscription_policy_assignment.allowed_locations
  id = "${data.azurerm_subscription.current.id}/providers/Microsoft.Authorization/policyAssignments/allowed-locations"
}

import {
  to = azurerm_subscription_policy_assignment.allowed_locations_rg
  id = "${data.azurerm_subscription.current.id}/providers/Microsoft.Authorization/policyAssignments/allowed-locations-rg"
}

resource "azurerm_subscription_policy_assignment" "allowed_locations" {
  name                 = "allowed-locations"
  display_name         = "Allowed locations (France Central only)"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c"

  parameters = jsonencode({
    listOfAllowedLocations = { value = [var.location] }
  })
}

resource "azurerm_subscription_policy_assignment" "allowed_locations_rg" {
  name                 = "allowed-locations-rg"
  display_name         = "Allowed locations for resource groups (France Central only)"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/e765b5de-1225-4ba3-bd56-1ac6695af988"

  parameters = jsonencode({
    listOfAllowedLocations = { value = [var.location] }
  })
}

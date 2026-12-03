# The location policies moved to the platform layer (infra/platform).
# They are only removed from this state: the real assignments are NOT destroyed.
# The pipeline that deploys this layer must not be able to remove its own guardrails.

removed {
  from = azurerm_subscription_policy_assignment.allowed_locations

  lifecycle {
    destroy = false
  }
}

removed {
  from = azurerm_subscription_policy_assignment.allowed_locations_rg

  lifecycle {
    destroy = false
  }
}

terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.42"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Remote state, created once by hand (see docs/01-bootstrap-and-foundation.md).
  # Shared keys are disabled on this storage account: access is Entra ID only.
  backend "azurerm" {
    resource_group_name  = "rg-tfstate-lab"
    storage_account_name = "sttfstate78470"
    container_name       = "tfstate"
    key                  = "devsecops-lab.tfstate"
    use_azuread_auth     = true
  }
}

provider "azurerm" {
  features {
    key_vault {
      # Purge protection is enabled: a deleted vault cannot be purged. On destroy it
      # stays soft-deleted for its retention period (7 days), at no cost.
      purge_soft_delete_on_destroy = false
    }
  }
  # The subscription ID is read from the ARM_SUBSCRIPTION_ID environment variable,
  # so it never appears in the repository.
  storage_use_azuread = true

  # Resource providers were registered once by an admin. The pipeline identity
  # has no subscription-level rights, so it must not try to register them.
  resource_provider_registrations = "none"
}

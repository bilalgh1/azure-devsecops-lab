variable "location" {
  description = "Only Azure region allowed in this lab."
  type        = string
  default     = "francecentral"
}

variable "github_repository" {
  description = "GitHub repository allowed to request Azure tokens, as it appears in the OIDC subject: owner@ownerID/name@repoID (immutable IDs)."
  type        = string
  default     = "bilalgh1@247796562/azure-devsecops-lab@1480692272"
}

variable "app_resource_group" {
  description = "Resource group deployed by the pipeline."
  type        = string
  default     = "rg-devsecops-lab"
}

variable "state_resource_group" {
  description = "Resource group of the Terraform state storage account."
  type        = string
  default     = "rg-tfstate-lab"
}

variable "state_storage_account" {
  description = "Storage account holding the Terraform state."
  type        = string
  default     = "sttfstate78470"
}

variable "container_registry" {
  description = "Container registry the build identity can push to."
  type        = string
  default     = "acrdevsecopsy5ew9"
}

variable "alert_email" {
  description = "Email address receiving security alerts. Personal data: set with TF_VAR_alert_email, never committed."
  type        = string
  sensitive   = true
}

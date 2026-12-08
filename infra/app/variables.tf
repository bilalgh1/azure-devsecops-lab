variable "location" {
  description = "Only Azure region allowed in this lab."
  type        = string
  default     = "francecentral"
}

variable "project" {
  description = "Short project name, used in resource names and tags."
  type        = string
  default     = "devsecops-lab"
}

variable "admin_object_id" {
  description = "Entra ID object ID of the human administrator (set with TF_VAR_admin_object_id, never committed)."
  type        = string
}

variable "app_image" {
  description = "Full image reference, tagged with the Git commit SHA (set by the pipeline with TF_VAR_app_image)."
  type        = string
}

variable "secret_name" {
  description = "Name of the Key Vault secret read by the app (the secret itself is created by hand)."
  type        = string
  default     = "demo-api-key"
}

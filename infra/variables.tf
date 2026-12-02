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

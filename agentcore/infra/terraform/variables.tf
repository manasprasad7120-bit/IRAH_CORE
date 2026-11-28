variable "project_name" {
  description = "Short lowercase prefix used for Azure resource names."
  type        = string
  default     = "agentcore"
}

variable "location" {
  description = "Azure region for the deployment."
  type        = string
  default     = "eastus2"
}

variable "kubernetes_version" {
  description = "AKS Kubernetes minor version; leave blank to use the current Azure default."
  type        = string
  default     = null
}

variable "postgres_sku" {
  description = "Azure Database for PostgreSQL Flexible Server SKU."
  type        = string
  default     = "GP_Standard_D2s_v5"
}

variable "redis_sku" {
  description = "Azure Managed Redis SKU."
  type        = string
  default     = "Balanced_B3"
}

variable "aks_vm_size" {
  description = "AKS system node VM size."
  type        = string
  default     = "Standard_D4s_v5"
}

variable "aks_min_node_count" {
  type    = number
  default = 2
}

variable "aks_max_node_count" {
  type    = number
  default = 5
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to Azure resources."
  default = {
    application = "agentcore"
    managed-by  = "terraform"
    environment = "production"
  }
}


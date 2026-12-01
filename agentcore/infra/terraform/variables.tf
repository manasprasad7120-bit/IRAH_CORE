variable "project_name" {
  description = "Short lowercase prefix used for Azure resource names."
  type        = string
  default     = "agentcore"
}

variable "location" {
  description = "Azure region for the deployment."
  type        = string
  default     = "centralus"
}

variable "kubernetes_version" {
  description = "AKS Kubernetes minor version; leave blank to use the current Azure default."
  type        = string
  default     = null
}

variable "postgres_sku" {
  description = "Azure Database for PostgreSQL Flexible Server SKU."
  type        = string
  default     = "GP_Standard_D2s_v3"
}

variable "redis_sku" {
  description = "Azure Managed Redis SKU."
  type        = string
  default     = "Balanced_B3"
}

variable "aks_vm_size" {
  description = "AKS system node VM size."
  type        = string
  default     = "Standard_D4s_v7"
}

variable "aks_min_node_count" {
  type    = number
  default = 1
}

variable "aks_max_node_count" {
  type    = number
  default = 1
}

variable "key_vault_public_network_access_enabled" {
  description = "Temporarily enable Key Vault public endpoint access for the first local bootstrap apply; firewall rules still restrict it to the supplied runner IP."
  type        = bool
  default     = false
}

variable "terraform_runner_ip_cidr" {
  description = "Single IPv4 CIDR allowed to reach Key Vault during the initial local bootstrap, for example 203.0.113.10/32."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition = var.terraform_runner_ip_cidr == null || (
      can(cidrhost(var.terraform_runner_ip_cidr, 0)) &&
      can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}/([0-9]|[12][0-9]|3[0-2])$", var.terraform_runner_ip_cidr))
    )
    error_message = "terraform_runner_ip_cidr must be a valid IPv4 CIDR."
  }
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to Azure resources."
  default = {
    application = "agentcore"
    managed-by  = "terraform"
    environment = "staging"
  }
}


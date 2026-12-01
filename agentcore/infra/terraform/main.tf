locals {
  prefix      = lower(trim(replace(var.project_name, "/[^a-zA-Z0-9-]/", "-"), "-"))
  common_name = "${local.prefix}-${random_string.suffix.result}"
  vnet_name   = "${local.common_name}-vnet"

  database_names = toset([
    "agentcore",
    "model_service",
    "mcp_service",
    "guardrails_service",
    "graph_rag_service",
    "pinecone_service",
  ])
  private_dns_zone_names = {
    acr      = "privatelink.azurecr.io"
    keyvault = "privatelink.vaultcore.azure.net"
    storage  = "privatelink.blob.core.windows.net"
  }
  password = random_password.postgres.result
  # Keep the existing per-service secret names while all services use the
  # shared database. The old logical databases remain provisioned for now.
  agentcore_db_url = "postgresql+psycopg://agentcoreadmin:${local.password}@${azurerm_postgresql_flexible_server.main.fqdn}:5432/agentcore?sslmode=require"
  db_urls = {
    for db in local.database_names :
    db => local.agentcore_db_url
  }
  api_secret_values = {
    "agentcore-secret-key"              = random_password.app_secrets["agentcore-secret-key"].result
    "agentcore-internal-secret"         = random_password.app_secrets["agentcore-internal-secret"].result
    "backend-service-api-key"           = random_password.app_secrets["backend-service-api-key"].result
    "model-service-api-key"             = random_password.app_secrets["model-service-api-key"].result
    "mcp-service-api-key"               = random_password.app_secrets["mcp-service-api-key"].result
    "guardrails-service-api-key"        = random_password.app_secrets["guardrails-service-api-key"].result
    "graph-rag-service-api-key"         = random_password.app_secrets["graph-rag-service-api-key"].result
    "pinecone-service-api-key"          = random_password.app_secrets["pinecone-service-api-key"].result
    "model-service-encryption-key"      = random_id.encryption_keys["model-service"].b64_std
    "mcp-service-encryption-key"        = random_id.encryption_keys["mcp-service"].b64_std
    "guardrails-service-encryption-key" = random_id.encryption_keys["guardrails-service"].b64_std
    "graph-rag-service-encryption-key"  = random_id.encryption_keys["graph-rag-service"].b64_std
    "pinecone-service-encryption-key"   = random_id.encryption_keys["pinecone-service"].b64_std
    "agentcore-region-registry"         = "[]"
  }
}

resource "azurerm_resource_group" "main" {
  name     = "${local.common_name}-rg"
  location = var.location
  tags     = var.tags
}

resource "azurerm_virtual_network" "main" {
  name                = local.vnet_name
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  address_space       = ["10.40.0.0/16"]
  tags                = var.tags
}

resource "azurerm_subnet" "aks" {
  name                 = "aks"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.40.0.0/20"]
}

resource "azurerm_subnet" "postgres" {
  name                 = "postgres"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.40.16.0/24"]
  service_endpoints    = ["Microsoft.Storage"]

  delegation {
    name = "postgres-flexible-server"
    service_delegation {
      name    = "Microsoft.DBforPostgreSQL/flexibleServers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_subnet" "private_endpoints" {
  name                              = "private-endpoints"
  resource_group_name               = azurerm_resource_group.main.name
  virtual_network_name              = azurerm_virtual_network.main.name
  address_prefixes                  = ["10.40.17.0/24"]
  private_endpoint_network_policies = "Disabled"
}

resource "azurerm_private_dns_zone" "postgres" {
  name                = "${local.common_name}.postgres.database.azure.com"
  resource_group_name = azurerm_resource_group.main.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "postgres" {
  name                  = "postgres-vnet-link"
  resource_group_name   = azurerm_resource_group.main.name
  private_dns_zone_name = azurerm_private_dns_zone.postgres.name
  virtual_network_id    = azurerm_virtual_network.main.id
  registration_enabled  = false
  tags                  = var.tags
}

resource "azurerm_private_dns_zone" "service_private_links" {
  for_each            = local.private_dns_zone_names
  name                = each.value
  resource_group_name = azurerm_resource_group.main.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "service_private_links" {
  for_each              = azurerm_private_dns_zone.service_private_links
  name                  = "${each.key}-vnet-link"
  resource_group_name   = azurerm_resource_group.main.name
  private_dns_zone_name = each.value.name
  virtual_network_id    = azurerm_virtual_network.main.id
  registration_enabled  = false
  tags                  = var.tags
}

resource "azurerm_log_analytics_workspace" "main" {
  name                = "${local.common_name}-logs"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = var.tags
}

resource "azurerm_monitor_workspace" "prometheus" {
  name                = "${local.common_name}-prom"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = var.tags
}

resource "azurerm_monitor_data_collection_endpoint" "prometheus" {
  name                = "${local.common_name}-prom-dce"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  kind                = "Linux"
  tags                = var.tags
}

resource "azurerm_monitor_data_collection_rule" "prometheus" {
  name                        = "${local.common_name}-prom-dcr"
  location                    = azurerm_resource_group.main.location
  resource_group_name         = azurerm_resource_group.main.name
  data_collection_endpoint_id = azurerm_monitor_data_collection_endpoint.prometheus.id
  kind                        = "Linux"
  description                 = "AKS Prometheus collection for AgentCore."
  tags                        = var.tags

  destinations {
    monitor_account {
      monitor_account_id = azurerm_monitor_workspace.prometheus.id
      name               = "agentcore-prometheus-workspace"
    }
  }

  data_flow {
    streams      = ["Microsoft-PrometheusMetrics"]
    destinations = ["agentcore-prometheus-workspace"]
  }

  data_sources {
    prometheus_forwarder {
      streams = ["Microsoft-PrometheusMetrics"]
      name    = "agentcore-prometheus-forwarder"
    }
  }
}

resource "azurerm_dashboard_grafana" "main" {
  name                  = "${local.common_name}-grafana"
  location              = azurerm_resource_group.main.location
  resource_group_name   = azurerm_resource_group.main.name
  grafana_major_version = 12
  sku                   = "Standard"
  tags                  = var.tags

  identity {
    type = "SystemAssigned"
  }

  azure_monitor_workspace_integrations {
    resource_id = azurerm_monitor_workspace.prometheus.id
  }
}

resource "azurerm_public_ip" "frontend" {
  name                = "${local.common_name}-frontend-ip"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "${local.prefix}-${random_string.suffix.result}"
  tags                = var.tags
}

resource "azurerm_container_registry" "main" {
  name                          = substr(replace("${local.prefix}${random_string.suffix.result}", "-", ""), 0, 50)
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  sku                           = "Premium"
  admin_enabled                 = false
  public_network_access_enabled = true
  tags                          = var.tags
}

resource "azurerm_key_vault" "main" {
  name                          = substr("kv-${local.prefix}-${random_string.suffix.result}", 0, 24)
  location                      = azurerm_resource_group.main.location
  resource_group_name           = azurerm_resource_group.main.name
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  public_network_access_enabled = var.key_vault_public_network_access_enabled
  soft_delete_retention_days    = 90
  purge_protection_enabled      = true
  tags                          = var.tags

  network_acls {
    bypass         = "None"
    default_action = "Deny"
    ip_rules = (
      var.key_vault_public_network_access_enabled && var.terraform_runner_ip_cidr != null
      ? [var.terraform_runner_ip_cidr]
      : []
    )
  }

  lifecycle {
    precondition {
      condition     = !var.key_vault_public_network_access_enabled || var.terraform_runner_ip_cidr != null
      error_message = "Set terraform_runner_ip_cidr when temporarily enabling Key Vault public access."
    }
  }
}

resource "azurerm_storage_account" "main" {
  name                            = substr(replace("${local.prefix}${random_string.suffix.result}", "-", ""), 0, 24)
  resource_group_name             = azurerm_resource_group.main.name
  location                        = azurerm_resource_group.main.location
  account_tier                    = "Standard"
  account_replication_type        = "ZRS"
  min_tls_version                 = "TLS1_2"
  public_network_access_enabled   = false
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false
  tags                            = var.tags

  blob_properties {
    versioning_enabled = true
    delete_retention_policy {
      days = 14
    }
    container_delete_retention_policy {
      days = 14
    }
  }
}

resource "random_password" "postgres" {
  length  = 32
  special = false
}

resource "random_password" "app_secrets" {
  for_each = toset([
    "agentcore-secret-key",
    "agentcore-internal-secret",
    "backend-service-api-key",
    "model-service-api-key",
    "mcp-service-api-key",
    "guardrails-service-api-key",
    "graph-rag-service-api-key",
    "pinecone-service-api-key",
  ])
  length  = 64
  special = false
}

resource "random_id" "encryption_keys" {
  for_each    = toset(["model-service", "mcp-service", "guardrails-service", "graph-rag-service", "pinecone-service"])
  byte_length = 32
}

resource "azurerm_postgresql_flexible_server" "main" {
  name                          = "${local.common_name}-pg"
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  version                       = "16"
  delegated_subnet_id           = azurerm_subnet.postgres.id
  private_dns_zone_id           = azurerm_private_dns_zone.postgres.id
  public_network_access_enabled = false
  administrator_login           = "agentcoreadmin"
  administrator_password        = random_password.postgres.result
  sku_name                      = var.postgres_sku
  storage_mb                    = 65536
  auto_grow_enabled             = true
  backup_retention_days         = 14
  geo_redundant_backup_enabled  = false
  zone                          = "1"
  tags                          = var.tags

  high_availability {
    mode                      = "ZoneRedundant"
    standby_availability_zone = "2"
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.postgres]
}

resource "azurerm_postgresql_flexible_server_database" "main" {
  for_each  = local.database_names
  name      = each.value
  server_id = azurerm_postgresql_flexible_server.main.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}

resource "azurerm_managed_redis" "main" {
  name                      = "${local.common_name}-redis"
  resource_group_name       = azurerm_resource_group.main.name
  location                  = azurerm_resource_group.main.location
  sku_name                  = var.redis_sku
  public_network_access     = "Disabled"
  high_availability_enabled = true
  tags                      = var.tags

  default_database {
    access_keys_authentication_enabled = false
    client_protocol                    = "Encrypted"
    clustering_policy                  = "OSSCluster"
    eviction_policy                    = "VolatileLRU"
  }
}

resource "azurerm_private_endpoint" "acr" {
  name                = "${local.common_name}-acr-pe"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "${local.common_name}-acr-connection"
    private_connection_resource_id = azurerm_container_registry.main.id
    is_manual_connection           = false
    subresource_names              = ["registry"]
  }

  private_dns_zone_group {
    name                 = "acr-dns"
    private_dns_zone_ids = [azurerm_private_dns_zone.service_private_links["acr"].id]
  }
}

resource "azurerm_private_endpoint" "key_vault" {
  name                = "${local.common_name}-kv-pe"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "${local.common_name}-kv-connection"
    private_connection_resource_id = azurerm_key_vault.main.id
    is_manual_connection           = false
    subresource_names              = ["vault"]
  }

  private_dns_zone_group {
    name                 = "key-vault-dns"
    private_dns_zone_ids = [azurerm_private_dns_zone.service_private_links["keyvault"].id]
  }
}

resource "azurerm_private_endpoint" "storage" {
  name                = "${local.common_name}-storage-pe"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "${local.common_name}-storage-connection"
    private_connection_resource_id = azurerm_storage_account.main.id
    is_manual_connection           = false
    subresource_names              = ["blob"]
  }

  private_dns_zone_group {
    name                 = "storage-dns"
    private_dns_zone_ids = [azurerm_private_dns_zone.service_private_links["storage"].id]
  }
}

resource "azurerm_user_assigned_identity" "workload" {
  name                = "${local.common_name}-workload"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone" "redis" {
  name                = "privatelink.redis.azure.net"
  resource_group_name = azurerm_resource_group.main.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "redis" {
  name                  = "redis-vnet-link"
  resource_group_name   = azurerm_resource_group.main.name
  private_dns_zone_name = azurerm_private_dns_zone.redis.name
  virtual_network_id    = azurerm_virtual_network.main.id
  registration_enabled  = false
  tags                  = var.tags
}

resource "azurerm_private_endpoint" "redis" {
  name                = "${local.common_name}-redis-pe"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "${local.common_name}-redis-connection"
    private_connection_resource_id = azurerm_managed_redis.main.id
    is_manual_connection           = false
    subresource_names              = ["redisEnterprise"]
  }

  private_dns_zone_group {
    name                 = "redis-dns"
    private_dns_zone_ids = [azurerm_private_dns_zone.redis.id]
  }
}

resource "azurerm_managed_redis_access_policy_assignment" "workload" {
  managed_redis_id = azurerm_managed_redis.main.id
  object_id        = azurerm_user_assigned_identity.workload.principal_id
}

resource "azurerm_user_assigned_identity" "aks" {
  name                = "${local.common_name}-aks-identity"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = var.tags
}

resource "azurerm_user_assigned_identity" "kubelet" {
  name                = "${local.common_name}-kubelet-identity"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = var.tags
}

resource "azurerm_role_assignment" "aks_vnet" {
  scope                = azurerm_virtual_network.main.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

resource "azurerm_role_assignment" "aks_frontend_ip" {
  scope                = azurerm_public_ip.frontend.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

resource "azurerm_role_assignment" "aks_acr_pull" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.kubelet.principal_id
}

resource "azurerm_role_assignment" "aks_kubelet_identity_operator" {
  scope                = azurerm_user_assigned_identity.kubelet.id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

resource "azurerm_kubernetes_cluster" "main" {
  name                              = "${local.common_name}-aks"
  location                          = azurerm_resource_group.main.location
  resource_group_name               = azurerm_resource_group.main.name
  dns_prefix                        = "${local.prefix}-aks"
  kubernetes_version                = var.kubernetes_version
  private_cluster_enabled           = true
  private_dns_zone_id               = "System"
  local_account_disabled            = true
  oidc_issuer_enabled               = true
  workload_identity_enabled         = true
  role_based_access_control_enabled = true
  sku_tier                          = "Standard"
  tags                              = var.tags

  default_node_pool {
    name                        = "system"
    vm_size                     = var.aks_vm_size
    vnet_subnet_id              = azurerm_subnet.aks.id
    auto_scaling_enabled        = true
    min_count                   = var.aks_min_node_count
    max_count                   = var.aks_max_node_count
    node_count                  = var.aks_min_node_count
    max_pods                    = 50
    os_disk_size_gb             = 128
    temporary_name_for_rotation = "sysrot"

    upgrade_settings {
      max_surge                     = "10%"
      drain_timeout_in_minutes      = 0
      node_soak_duration_in_minutes = 0
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  kubelet_identity {
    client_id                 = azurerm_user_assigned_identity.kubelet.client_id
    object_id                 = azurerm_user_assigned_identity.kubelet.principal_id
    user_assigned_identity_id = azurerm_user_assigned_identity.kubelet.id
  }

  azure_active_directory_role_based_access_control {
    tenant_id          = data.azurerm_client_config.current.tenant_id
    azure_rbac_enabled = true
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_policy      = "cilium"
    network_data_plane  = "cilium"
    load_balancer_sku   = "standard"
    service_cidr        = "10.41.0.0/16"
    dns_service_ip      = "10.41.0.10"
  }

  key_vault_secrets_provider {
    secret_rotation_enabled = true
  }

  oms_agent {
    log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  }

  monitor_metrics {
    annotations_allowed = null
    labels_allowed      = null
  }

  depends_on = [
    azurerm_role_assignment.aks_vnet,
    azurerm_role_assignment.aks_acr_pull,
    azurerm_role_assignment.aks_frontend_ip,
    azurerm_role_assignment.aks_kubelet_identity_operator,
  ]
}

resource "azurerm_monitor_data_collection_rule_association" "prometheus" {
  name                    = "${local.common_name}-prom-dcra"
  target_resource_id      = azurerm_kubernetes_cluster.main.id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.prometheus.id
  description             = "Associates AKS with the AgentCore Prometheus workspace."
}

resource "azurerm_federated_identity_credential" "workload" {
  name                = "agentcore-workload"
  resource_group_name = azurerm_resource_group.main.name
  parent_id           = azurerm_user_assigned_identity.workload.id
  issuer              = azurerm_kubernetes_cluster.main.oidc_issuer_url
  subject             = "system:serviceaccount:agentcore:agentcore"
  audience            = ["api://AzureADTokenExchange"]
}

resource "azurerm_role_assignment" "workload_key_vault" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = azurerm_user_assigned_identity.workload.principal_id
}

resource "azurerm_role_assignment" "workload_blob" {
  scope                = azurerm_storage_account.main.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.workload.principal_id
}

resource "azurerm_role_assignment" "workload_prometheus_reader" {
  scope                = azurerm_monitor_workspace.prometheus.id
  role_definition_name = "Monitoring Data Reader"
  principal_id         = azurerm_user_assigned_identity.workload.principal_id
}

resource "azurerm_role_assignment" "grafana_prometheus_reader" {
  scope                = azurerm_monitor_workspace.prometheus.id
  role_definition_name = "Monitoring Data Reader"
  principal_id         = azurerm_dashboard_grafana.main.identity[0].principal_id
}

resource "azurerm_role_assignment" "terraform_key_vault_admin" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Administrator"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_assignment" "terraform_blob_contributor" {
  scope                = azurerm_storage_account.main.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_key_vault_secret" "app" {
  for_each     = local.api_secret_values
  name         = each.key
  value        = each.value
  key_vault_id = azurerm_key_vault.main.id

  depends_on = [
    azurerm_private_endpoint.key_vault,
    azurerm_role_assignment.terraform_key_vault_admin,
  ]
}

resource "azurerm_key_vault_secret" "database_url" {
  for_each     = local.db_urls
  name         = "database-url-${replace(each.key, "_", "-")}"
  value        = each.value
  key_vault_id = azurerm_key_vault.main.id

  depends_on = [
    azurerm_private_endpoint.key_vault,
    azurerm_role_assignment.terraform_key_vault_admin,
  ]
}

resource "azurerm_key_vault_secret" "postgres_password" {
  name         = "postgres-admin-password"
  value        = random_password.postgres.result
  key_vault_id = azurerm_key_vault.main.id

  depends_on = [
    azurerm_private_endpoint.key_vault,
    azurerm_role_assignment.terraform_key_vault_admin,
  ]
}


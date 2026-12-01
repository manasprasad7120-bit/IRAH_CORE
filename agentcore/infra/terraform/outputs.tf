output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "aks_name" {
  value = azurerm_kubernetes_cluster.main.name
}

output "acr_name" {
  value = azurerm_container_registry.main.name
}

output "acr_login_server" {
  value = azurerm_container_registry.main.login_server
}

output "key_vault_name" {
  value = azurerm_key_vault.main.name
}

output "key_vault_uri" {
  value = azurerm_key_vault.main.vault_uri
}

output "workload_identity_client_id" {
  value = azurerm_user_assigned_identity.workload.client_id
}

output "postgres_fqdn" {
  value = azurerm_postgresql_flexible_server.main.fqdn
}

output "redis_hostname" {
  value = azurerm_managed_redis.main.hostname
}

output "redis_port" {
  value = azurerm_managed_redis.main.default_database[0].port
}

output "storage_account_url" {
  value = azurerm_storage_account.main.primary_blob_endpoint
}

output "frontend_public_ip" {
  value = azurerm_public_ip.frontend.ip_address
}

output "azure_monitor_workspace_resource_id" {
  value = azurerm_monitor_workspace.prometheus.id
}

output "azure_monitor_workspace_query_endpoint" {
  value = trimsuffix(azurerm_monitor_workspace.prometheus.query_endpoint, "/")
}

output "managed_grafana_endpoint" {
  value = azurerm_dashboard_grafana.main.endpoint
}


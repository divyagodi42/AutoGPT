output "resource_group" {
  description = "Existing Azure resource group containing the infrastructure."
  value       = data.azurerm_resource_group.environment.name
}

output "registry" {
  description = "Public login server for authenticated pushes and pulls to the Basic dev registry."
  value       = azurerm_container_registry.environment.login_server
}

output "aks_cluster" {
  description = "Name of the private AKS cluster."
  value       = azurerm_kubernetes_cluster.environment.name
}

output "key_vault" {
  description = "Name of the private Key Vault holding application settings."
  value       = azurerm_key_vault.environment.name
}

output "app_identity_client_id" {
  description = "Client ID for the workload identity annotation on the authorized Kubernetes service accounts."
  value       = azurerm_user_assigned_identity.app.client_id
}

output "app_public_ip" {
  description = "Unset (empty string); no public application IP or listener is provisioned."
  value       = ""
}

output "app_identity_resource_id" {
  description = "Azure resource ID of the application workload identity."
  value       = azurerm_user_assigned_identity.app.id
}

output "app_data_disk_id" {
  description = "Azure Disk CSI volume handle for the retained ext4 /data volume."
  value       = azurerm_managed_disk.app.id
}

output "application_insights_name" {
  description = "Application Insights component name for private operator setup; no connection string is exposed."
  value       = azurerm_application_insights.environment.name
}

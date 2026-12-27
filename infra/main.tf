data "azurerm_resource_group" "environment" {
  name = var.resource_group_name
}

data "azurerm_client_config" "current" {}

locals {
  group     = data.azurerm_resource_group.environment
  subnets   = { aks = var.aks_subnet_cidr, endpoints = var.endpoint_subnet_cidr }
  suffix    = var.name_suffix
  accounts  = toset(["backend", "frontend", "swap-proxy", "classic"])
  namespace = "app"
  monitor_dns_zones = {
    monitor  = "privatelink.monitor.azure.com"
    oms      = "privatelink.oms.opinsights.azure.com"
    ods      = "privatelink.ods.opinsights.azure.com"
    agentsvc = "privatelink.agentsvc.azure-automation.net"
    blob     = "privatelink.blob.core.windows.net"
  }
}

resource "azurerm_virtual_network" "environment" {
  name                = "vnet-${local.suffix}"
  resource_group_name = local.group.name
  location            = var.location
  address_space       = [var.vnet_cidr]
  tags                = var.tags
}

resource "azurerm_subnet" "environment" {
  for_each = local.subnets

  name                              = "snet-${each.key}-${local.suffix}"
  resource_group_name               = local.group.name
  virtual_network_name              = azurerm_virtual_network.environment.name
  address_prefixes                  = [each.value]
  default_outbound_access_enabled   = false
  private_endpoint_network_policies = "Enabled"
}

resource "azurerm_network_security_group" "environment" {
  for_each = local.subnets

  name                = "nsg-${each.key}-${local.suffix}"
  location            = var.location
  resource_group_name = local.group.name
  tags                = var.tags
}

resource "azurerm_subnet_network_security_group_association" "environment" {
  for_each = local.subnets

  subnet_id                 = azurerm_subnet.environment[each.key].id
  network_security_group_id = azurerm_network_security_group.environment[each.key].id
}

resource "azurerm_user_assigned_identity" "aks" {
  name                = "id-aks-${local.suffix}"
  location            = var.location
  resource_group_name = local.group.name
  tags                = var.tags
}

resource "azurerm_role_assignment" "aks_network" {
  scope                = azurerm_subnet.environment["aks"].id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_user_assigned_identity" "app" {
  name                = "id-app-${local.suffix}"
  location            = var.location
  resource_group_name = local.group.name
  tags                = var.tags
}

resource "azurerm_kubernetes_cluster" "environment" {
  name                                = "aks-${local.suffix}"
  location                            = var.location
  resource_group_name                 = local.group.name
  dns_prefix                          = "aks-${local.suffix}"
  sku_tier                            = "Free"
  private_cluster_enabled             = true
  private_cluster_public_fqdn_enabled = false
  local_account_disabled              = true
  role_based_access_control_enabled   = true
  run_command_enabled                 = false
  oidc_issuer_enabled                 = true
  workload_identity_enabled           = true
  azure_policy_enabled                = true
  automatic_upgrade_channel           = "patch"
  node_os_upgrade_channel             = "NodeImage"
  image_cleaner_enabled               = true
  image_cleaner_interval_hours        = 48
  tags                                = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled = true
    tenant_id          = data.azurerm_client_config.current.tenant_id
  }

  default_node_pool {
    name                   = "system"
    vm_size                = var.aks_vm_size
    node_count             = var.aks_node_count
    max_pods               = 50
    os_disk_type           = "Managed"
    os_disk_size_gb        = var.os_disk_size_gib
    node_public_ip_enabled = false
    vnet_subnet_id         = azurerm_subnet.environment["aks"].id
    tags                   = var.tags

    upgrade_settings {
      max_surge = "1"
    }
  }

  node_provisioning_profile {
    mode = "Manual"
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
    load_balancer_sku   = "standard"
    outbound_type       = "loadBalancer"
    pod_cidr            = var.pod_cidr
    service_cidr        = var.service_cidr
    dns_service_ip      = var.dns_service_ip
  }

  storage_profile {
    disk_driver_enabled = true
    file_driver_enabled = false
  }

  key_vault_secrets_provider {
    secret_rotation_enabled = true
  }

  oms_agent {
    log_analytics_workspace_id      = azurerm_log_analytics_workspace.environment.id
    msi_auth_for_monitoring_enabled = true
  }

  # Provision the private monitoring network before AKS starts the agent.
  # The configuration endpoint association itself requires the cluster ID.
  depends_on = [
    azurerm_private_endpoint.monitor,
    azurerm_private_dns_zone_virtual_network_link.monitor,
    azurerm_role_assignment.aks_network,
    azurerm_subnet_network_security_group_association.environment,
  ]
}

resource "azurerm_federated_identity_credential" "app" {
  for_each = local.accounts

  name                      = "fic-${each.key}-${local.suffix}"
  user_assigned_identity_id = azurerm_user_assigned_identity.app.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = azurerm_kubernetes_cluster.environment.oidc_issuer_url
  subject                   = "system:serviceaccount:${local.namespace}:${each.key}"
}

resource "azurerm_role_assignment" "cluster_admin" {
  for_each = var.aks_admin_principal_ids

  scope                = azurerm_kubernetes_cluster.environment.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = each.value
}

resource "azurerm_container_registry" "environment" {
  name                                         = var.registry_name
  resource_group_name                          = local.group.name
  location                                     = var.location
  sku                                          = "Basic"
  admin_enabled                                = false
  anonymous_pull_enabled                       = false
  azuread_authentication_as_arm_policy_enabled = false
  public_network_access_enabled                = true
  network_rule_bypass_option                   = "None"
  role_assignment_mode                         = "LegacyRegistryPermissions"
  tags                                         = var.tags
}

resource "azurerm_role_assignment" "registry_pull" {
  scope                = azurerm_container_registry.environment.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_kubernetes_cluster.environment.kubelet_identity[0].object_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_key_vault" "environment" {
  name                          = var.key_vault_name
  location                      = var.location
  resource_group_name           = local.group.name
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  public_network_access_enabled = false
  purge_protection_enabled      = true
  soft_delete_retention_days    = 90
  tags                          = var.tags

  network_acls {
    bypass         = "None"
    default_action = "Deny"
  }
}

resource "azurerm_private_dns_zone" "vault" {
  name                = "privatelink.vaultcore.azure.net"
  resource_group_name = local.group.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "vault" {
  name                 = "dnslink-kv-${local.suffix}"
  private_dns_zone_id  = azurerm_private_dns_zone.vault.id
  virtual_network_id   = azurerm_virtual_network.environment.id
  registration_enabled = false
  tags                 = var.tags
}

resource "azurerm_private_endpoint" "vault" {
  name                = "pe-kv-${local.suffix}"
  resource_group_name = local.group.name
  location            = var.location
  subnet_id           = azurerm_subnet.environment["endpoints"].id
  tags                = var.tags

  private_service_connection {
    name                           = "psc-kv-${local.suffix}"
    private_connection_resource_id = azurerm_key_vault.environment.id
    subresource_names              = ["vault"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "vault"
    private_dns_zone_ids = [azurerm_private_dns_zone.vault.id]
  }

  depends_on = [azurerm_subnet_network_security_group_association.environment]
}

resource "azurerm_role_assignment" "app_secrets" {
  scope                = azurerm_key_vault.environment.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.app.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "secrets_officer" {
  for_each = var.key_vault_officer_principal_ids

  scope                = azurerm_key_vault.environment.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = each.value
}

data "azurerm_disk_encryption_set" "app" {
  name                = var.disk_encryption_set_name
  resource_group_name = local.group.name
}

resource "azurerm_managed_disk" "app" {
  name                          = "disk-data-${local.suffix}"
  location                      = var.location
  resource_group_name           = local.group.name
  storage_account_type          = "StandardSSD_LRS"
  tier                          = "E6"
  create_option                 = "Empty"
  disk_size_gb                  = var.data_disk_size_gib
  disk_encryption_set_id        = data.azurerm_disk_encryption_set.app.id
  public_network_access_enabled = false
  network_access_policy         = "DenyAll"
  tags                          = var.tags
}

resource "azurerm_data_protection_backup_vault" "environment" {
  name                                = "bv-${local.suffix}"
  resource_group_name                 = local.group.name
  location                            = var.location
  datastore_type                      = "VaultStore"
  redundancy                          = "LocallyRedundant"
  cross_region_restore_enabled        = false
  alerts_for_all_job_failures_enabled = true
  soft_delete                         = "On"
  retention_duration_in_days          = 14
  tags                                = var.tags

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_data_protection_backup_policy_disk" "app" {
  name                            = "bpol-disk-${local.suffix}"
  vault_id                        = azurerm_data_protection_backup_vault.environment.id
  backup_repeating_time_intervals = [var.disk_backup_interval]
  default_retention_duration      = "P7D"
  time_zone                       = "UTC"
}

resource "azurerm_data_protection_backup_instance_disk" "app" {
  count = var.enable_disk_backup ? 1 : 0

  name                         = "bi-disk-${local.suffix}"
  vault_id                     = azurerm_data_protection_backup_vault.environment.id
  location                     = var.location
  disk_id                      = azurerm_managed_disk.app.id
  backup_policy_id             = azurerm_data_protection_backup_policy_disk.app.id
  snapshot_resource_group_name = local.group.name
}

resource "azurerm_log_analytics_workspace" "environment" {
  name                           = "log-${local.suffix}"
  resource_group_name            = local.group.name
  location                       = var.location
  sku                            = "PerGB2018"
  retention_in_days              = 30
  daily_quota_gb                 = var.telemetry_daily_cap_gb
  local_authentication_enabled   = false
  internet_ingestion_access_type = "Disabled"
  internet_query_access_type     = "Disabled"
  tags                           = var.tags
}

resource "azurerm_application_insights" "environment" {
  name                         = "appi-${local.suffix}"
  resource_group_name          = local.group.name
  location                     = var.location
  workspace_id                 = azurerm_log_analytics_workspace.environment.id
  application_type             = "web"
  retention_in_days            = 30
  daily_data_cap_in_gb         = var.telemetry_daily_cap_gb
  local_authentication_enabled = false
  internet_ingestion_enabled   = false
  internet_query_enabled       = false
  ip_masking_enabled           = true
  tags                         = var.tags
}

resource "azurerm_monitor_private_link_scope" "environment" {
  name                  = "ampls-${local.suffix}"
  resource_group_name   = local.group.name
  ingestion_access_mode = "PrivateOnly"
  query_access_mode     = "PrivateOnly"
  tags                  = var.tags
}

resource "azurerm_monitor_private_link_scoped_service" "workspace" {
  name                = "amplsr-log-${local.suffix}"
  resource_group_name = local.group.name
  scope_name          = azurerm_monitor_private_link_scope.environment.name
  linked_resource_id  = azurerm_log_analytics_workspace.environment.id
}

resource "azurerm_monitor_private_link_scoped_service" "application_insights" {
  name                = "amplsr-appi-${local.suffix}"
  resource_group_name = local.group.name
  scope_name          = azurerm_monitor_private_link_scope.environment.name
  linked_resource_id  = azurerm_application_insights.environment.id
}

# The agent retrieves its configuration privately; logs ingest through the linked workspace.
resource "azurerm_monitor_data_collection_endpoint" "aks_configuration" {
  name                          = "dce-aks-${local.suffix}"
  resource_group_name           = local.group.name
  location                      = var.location
  public_network_access_enabled = false
  tags                          = var.tags
}

resource "azurerm_monitor_private_link_scoped_service" "aks_configuration" {
  name                = "amplsr-dce-${local.suffix}"
  resource_group_name = local.group.name
  scope_name          = azurerm_monitor_private_link_scope.environment.name
  linked_resource_id  = azurerm_monitor_data_collection_endpoint.aks_configuration.id
}

# Azure Monitor private endpoints require these five private DNS zones.
resource "azurerm_private_dns_zone" "monitor" {
  for_each = local.monitor_dns_zones

  name                = each.value
  resource_group_name = local.group.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "monitor" {
  for_each = local.monitor_dns_zones

  name                 = "dnsl-mon-${each.key}-${local.suffix}"
  private_dns_zone_id  = azurerm_private_dns_zone.monitor[each.key].id
  virtual_network_id   = azurerm_virtual_network.environment.id
  registration_enabled = false
  tags                 = var.tags
}

resource "azurerm_private_endpoint" "monitor" {
  name                = "pe-mon-${local.suffix}"
  resource_group_name = local.group.name
  location            = var.location
  subnet_id           = azurerm_subnet.environment["endpoints"].id
  tags                = var.tags

  private_service_connection {
    name                           = "psc-mon-${local.suffix}"
    private_connection_resource_id = azurerm_monitor_private_link_scope.environment.id
    subresource_names              = ["azuremonitor"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "monitor"
    private_dns_zone_ids = [for key in sort(keys(local.monitor_dns_zones)) : azurerm_private_dns_zone.monitor[key].id]
  }

  depends_on = [
    azurerm_monitor_private_link_scoped_service.aks_configuration,
    azurerm_monitor_private_link_scoped_service.application_insights,
    azurerm_monitor_private_link_scoped_service.workspace,
    azurerm_subnet_network_security_group_association.environment,
  ]
}

resource "azurerm_monitor_data_collection_rule_association" "aks_configuration" {
  target_resource_id          = azurerm_kubernetes_cluster.environment.id
  data_collection_endpoint_id = azurerm_monitor_data_collection_endpoint.aks_configuration.id

  depends_on = [
    azurerm_private_endpoint.monitor,
    azurerm_private_dns_zone_virtual_network_link.monitor,
  ]
}

resource "azurerm_consumption_budget_resource_group" "environment" {
  name              = "budget-${local.suffix}"
  resource_group_id = local.group.id
  amount            = var.monthly_budget_usd
  time_grain        = "Monthly"

  time_period {
    start_date = "${formatdate("YYYY-MM", plantimestamp())}-01T00:00:00Z"
  }

  notification {
    enabled        = true
    threshold      = 80
    operator       = "GreaterThanOrEqualTo"
    threshold_type = "Actual"
    contact_emails = sort(tolist(var.budget_contact_emails))
    contact_roles  = var.budget_notify_group_owners ? ["Owner"] : []
  }

  lifecycle {
    ignore_changes = [time_period[0].start_date]

    precondition {
      condition     = length(var.budget_contact_emails) > 0 || var.budget_notify_group_owners
      error_message = "Set an approved budget alert recipient in dev.tfvars before deploying. Enable resource-group Owner alerts only with the budget owner's agreement."
    }
  }
}

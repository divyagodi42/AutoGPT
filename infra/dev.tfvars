resource_group_name = "rg-autogpt-dev-eus-001"
location            = "eastus"
name_suffix         = "autogpt-dev-eastus-001"
registry_name       = "crautogptdeveastus001"
key_vault_name      = "kv-autogpt-dev-eus-001"

tags = {
  application = "autogpt"
  environment = "dev"
}

vnet_cidr            = "10.40.0.0/16"
aks_subnet_cidr      = "10.40.0.0/22"
endpoint_subnet_cidr = "10.40.4.0/24"
pod_cidr             = "10.244.0.0/16"
service_cidr         = "10.96.0.0/16"
dns_service_ip       = "10.96.0.10"

aks_vm_size        = "Standard_D4as_v5"
aks_node_count     = 2
os_disk_size_gib   = 64
data_disk_size_gib = 64

# Approved existing customer-managed disk encryption set in the dev resource group.
disk_encryption_set_name = "des-autogpt-dev-eus-001"

# Keep backup registration off until an access administrator grants and verifies
# the vault identity's required disk and snapshot roles outside this pipeline (see README).
enable_disk_backup = false

# Operational snapshots run daily at 03:00 UTC.
disk_backup_interval   = "R/2025-01-01T03:00:00+00:00/PT24H"
telemetry_daily_cap_gb = 0.064
monthly_budget_usd     = 480

# Set approved budget recipient(s) before the first authenticated plan.
# Do not opt in to Azure Owner notifications without confirming the destination.
budget_contact_emails      = []
budget_notify_group_owners = false

aks_admin_principal_ids         = []
key_vault_officer_principal_ids = []

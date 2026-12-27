variable "resource_group_name" {
  description = "Existing resource group for dev infrastructure and operational disk snapshots."
  type        = string

  validation {
    condition     = var.resource_group_name == "rg-autogpt-dev-eus-001"
    error_message = "Use the existing rg-autogpt-dev-eus-001 resource group."
  }
}

variable "location" {
  description = "Azure location for new resources."
  type        = string

  validation {
    condition     = var.location == "eastus"
    error_message = "The dev hosting location is eastus."
  }
}

variable "name_suffix" {
  description = "Application, environment, region and sequence for Azure resource names."
  type        = string

  validation {
    condition     = can(regex("^autogpt-dev-eastus-[0-9]{3}$", var.name_suffix))
    error_message = "Use autogpt-dev-eastus followed by a three-digit sequence."
  }
}

variable "registry_name" {
  description = "Globally unique Basic registry name, without hyphens."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{5,50}$", var.registry_name))
    error_message = "An ACR name must be 5–50 lowercase letters or digits."
  }
}

variable "key_vault_name" {
  description = "Globally unique Key Vault name using the shortened region code."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,22}[a-z0-9]$", var.key_vault_name)) && !strcontains(var.key_vault_name, "--")
    error_message = "Use 3–24 lowercase letters, digits and hyphens, starting with a letter and ending with a letter or digit; no consecutive hyphens."
  }
}

variable "tags" {
  description = "Tags applied to all taggable Terraform resources."
  type        = map(string)

  validation {
    condition     = lookup(var.tags, "application", "") == "autogpt" && lookup(var.tags, "environment", "") == "dev"
    error_message = "Tags must include application=autogpt and environment=dev."
  }
}

variable "vnet_cidr" {
  description = "IPv4 VNet CIDR that contains the two Terraform-managed subnets."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.vnet_cidr))
    error_message = "Use an IPv4 CIDR for the VNet."
  }
}

variable "aks_subnet_cidr" {
  description = "IPv4 CIDR for the AKS nodes."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.aks_subnet_cidr))
    error_message = "Use an IPv4 CIDR for the node subnet."
  }
}

variable "endpoint_subnet_cidr" {
  description = "IPv4 CIDR for private service endpoints."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.endpoint_subnet_cidr))
    error_message = "Use an IPv4 CIDR for the endpoint subnet."
  }
}

variable "pod_cidr" {
  description = "Separate IPv4 CIDR for AKS overlay pod addresses."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.pod_cidr))
    error_message = "Use an IPv4 CIDR for overlay pod addresses."
  }
}

variable "service_cidr" {
  description = "Separate IPv4 CIDR for Kubernetes service addresses."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.service_cidr))
    error_message = "Use an IPv4 CIDR for Kubernetes service addresses."
  }
}

variable "dns_service_ip" {
  description = "Kubernetes DNS address inside the service CIDR."
  type        = string

  validation {
    condition     = can(cidrnetmask("${var.dns_service_ip}/32"))
    error_message = "Use a single IPv4 address for Kubernetes DNS."
  }
}

variable "aks_vm_size" {
  description = "Azure VM SKU for the system pool."
  type        = string

  validation {
    condition     = var.aks_vm_size == "Standard_D4as_v5"
    error_message = "The dev plan uses Standard_D4as_v5."
  }
}

variable "aks_node_count" {
  description = "Fixed number of dev system-pool nodes."
  type        = number

  validation {
    condition     = var.aks_node_count == 2
    error_message = "The dev plan uses two system-pool nodes."
  }
}

variable "os_disk_size_gib" {
  description = "Managed OS disk capacity in GiB per node; AKS selects its storage SKU."
  type        = number

  validation {
    condition     = var.os_disk_size_gib == 64
    error_message = "The dev plan uses 64 GiB OS disks."
  }
}

variable "data_disk_size_gib" {
  description = "Capacity in GiB of the retained E6 application disk."
  type        = number

  validation {
    condition     = var.data_disk_size_gib == 64
    error_message = "Standard SSD E6 requires a 64 GiB application disk for dev."
  }
}

variable "disk_encryption_set_name" {
  description = "Name of the existing customer-managed disk encryption set in the dev resource group."
  type        = string
  nullable    = false

  validation {
    condition     = length(trimspace(var.disk_encryption_set_name)) > 0
    error_message = "Supply the name of an existing disk encryption set with an active customer-managed key."
  }
}

variable "enable_disk_backup" {
  description = "Register the data disk for operational backups after an Azure access administrator grants and verifies the vault identity's required roles."
  type        = bool
  default     = false
}

variable "disk_backup_interval" {
  description = "ISO 8601 repeating backup schedule with a UTC start and a 24-hour interval."
  type        = string

  validation {
    condition     = can(regex("^R/[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\\+00:00/PT24H$", var.disk_backup_interval))
    error_message = "Use R/<UTC date and time with +00:00>/PT24H for a nightly schedule."
  }
}

variable "telemetry_daily_cap_gb" {
  description = "Daily cap for both workspace and application telemetry; not a monthly quota."
  type        = number

  validation {
    condition     = var.telemetry_daily_cap_gb > 0 && var.telemetry_daily_cap_gb <= 0.066
    error_message = "Use a positive daily GB cap of at most 0.066 GB for the dev ingestion target."
  }
}

variable "monthly_budget_usd" {
  description = "Monthly resource-group budget in USD; cost alerts do not stop Azure resources."
  type        = number

  validation {
    condition     = var.monthly_budget_usd == 480
    error_message = "The agreed monthly dev budget is 480 USD."
  }
}

variable "budget_contact_emails" {
  description = "Approved resource-group budget alert email addresses, if supplied by the budget owner."
  type        = set(string)
  default     = []

  validation {
    condition     = alltrue([for address in var.budget_contact_emails : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", address))])
    error_message = "Provide only valid budget alert email addresses."
  }
}

variable "budget_notify_group_owners" {
  description = "Opt in to notifying the Azure resource-group Owner role only after the budget owner approves."
  type        = bool
  default     = false
}

variable "aks_admin_principal_ids" {
  description = "Approved Entra object IDs for Azure Kubernetes Service RBAC Cluster Admin, not callers' client IDs."
  type        = set(string)
  default     = []

  validation {
    condition     = alltrue([for id in var.aks_admin_principal_ids : can(regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$", id))])
    error_message = "Provide Entra object IDs as GUIDs."
  }
}

variable "key_vault_officer_principal_ids" {
  description = "Approved Entra object IDs for operators that can provision application secrets over the private endpoint."
  type        = set(string)
  default     = []

  validation {
    condition     = alltrue([for id in var.key_vault_officer_principal_ids : can(regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$", id))])
    error_message = "Provide Entra object IDs as GUIDs."
  }
}

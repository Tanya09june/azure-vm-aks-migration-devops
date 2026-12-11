variable "project" {
  description = "Short workload identifier used in resource naming."
  type        = string
  default     = "mig"

  validation {
    condition     = can(regex("^[a-z0-9]{2,10}$", var.project))
    error_message = "project must be 2-10 lowercase alphanumeric characters."
  }
}

variable "environment" {
  description = "Target deployment environment."
  type        = string

  validation {
    condition     = contains(["dev", "test", "prod"], var.environment)
    error_message = "environment must be one of: dev, test, prod."
  }
}

variable "location" {
  description = "Primary Azure region for migration landing zone."
  type        = string
  default     = "westeurope"

  validation {
    condition     = contains(["westeurope", "northeurope", "uksouth", "eastus2"], var.location)
    error_message = "location must be an approved enterprise region (westeurope, northeurope, uksouth, eastus2)."
  }
}

variable "cost_center" {
  description = "Cost center tag for chargeback and FinOps tracking."
  type        = string
  default     = "cc-infra-4012"
}

variable "owner_team" {
  description = "Owning platform or operations team."
  type        = string
  default     = "platform-eng"
}

# -----------------------------------------------------------------------------
# Networking
# -----------------------------------------------------------------------------

variable "vnet_address_space" {
  description = "CIDR block for the environment spoke VNet."
  type        = list(string)

  validation {
    condition     = length(var.vnet_address_space) > 0 && alltrue([for cidr in var.vnet_address_space : can(cidrhost(cidr, 0))])
    error_message = "vnet_address_space must contain valid CIDR blocks."
  }
}

variable "subnet_prefixes" {
  description = "CIDR prefixes for workload and platform subnets."
  type = object({
    adds      = string
    app_linux = string
    app_win   = string
    aks_nodes = string
    mgmt      = string
  })

  validation {
    condition = alltrue([
      can(cidrhost(var.subnet_prefixes.adds, 0)),
      can(cidrhost(var.subnet_prefixes.app_linux, 0)),
      can(cidrhost(var.subnet_prefixes.app_win, 0)),
      can(cidrhost(var.subnet_prefixes.aks_nodes, 0)),
      can(cidrhost(var.subnet_prefixes.mgmt, 0)),
    ])
    error_message = "All subnet_prefixes entries must be valid CIDR blocks."
  }
}

variable "onprem_cidr_blocks" {
  description = "On-premises / VPN / ExpressRoute CIDR ranges allowed for migration replication, AD replication, and Zabbix."
  type        = list(string)
  default     = ["10.10.0.0/16"]

  validation {
    condition     = alltrue([for cidr in var.onprem_cidr_blocks : can(cidrhost(cidr, 0))])
    error_message = "onprem_cidr_blocks must contain valid CIDR ranges."
  }
}

variable "mgmt_allowed_cidrs" {
  description = "Trusted Bastion, jumpbox, or corporate VPN CIDRs allowed for SSH (22), RDP (3389), and WinRM (5986)."
  type        = list(string)

  validation {
    condition = length(var.mgmt_allowed_cidrs) > 0 && alltrue([
      for cidr in var.mgmt_allowed_cidrs : can(cidrhost(cidr, 0)) && cidr != "0.0.0.0/0"
    ])
    error_message = "mgmt_allowed_cidrs must be non-empty valid CIDRs and must not allow 0.0.0.0/0."
  }
}

variable "zabbix_server_cidrs" {
  description = "Zabbix server or proxy CIDRs allowed to reach agent port 10050 and receive active agent traffic on 10051."
  type        = list(string)
  default     = ["10.10.50.10/32"]

  validation {
    condition     = alltrue([for cidr in var.zabbix_server_cidrs : can(cidrhost(cidr, 0))])
    error_message = "zabbix_server_cidrs must contain valid CIDR ranges."
  }
}

variable "hub_vnet_id" {
  description = "Optional resource ID of central connectivity hub VNet for peering."
  type        = string
  default     = null
}

variable "hub_firewall_private_ip" {
  description = "Optional Azure Firewall private IP in the hub VNet for forced tunneling (0.0.0.0/0 -> VirtualAppliance)."
  type        = string
  default     = null
}

variable "custom_dns_servers" {
  description = "Custom DNS servers (e.g., on-prem or migrated AD DC IPs) applied to the VNet. Empty list uses Azure DNS."
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# Compute (Migrated VMs)
# -----------------------------------------------------------------------------

variable "linux_admin_username" {
  description = "Local administrator username for Linux VMs."
  type        = string
  default     = "azops"

  validation {
    condition     = !contains(["root", "admin", "administrator"], lower(var.linux_admin_username))
    error_message = "linux_admin_username must not be a generic reserved name (root, admin, administrator)."
  }
}

variable "linux_ssh_public_key" {
  description = "SSH public key for Linux VM administration (injected via pipeline secret or Key Vault lookup)."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^ssh-(ed25519|rsa)\\s+", var.linux_ssh_public_key))
    error_message = "linux_ssh_public_key must be a valid ssh-ed25519 or ssh-rsa public key."
  }
}

variable "windows_admin_username" {
  description = "Local administrator username for Windows VMs."
  type        = string
  default     = "winops"

  validation {
    condition     = !contains(["admin", "administrator"], lower(var.windows_admin_username))
    error_message = "windows_admin_username must not be admin or administrator."
  }
}

variable "windows_admin_password" {
  description = "Initial local admin password for Windows VMs (managed via pipeline secret / rotated post-domain-join)."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.windows_admin_password) >= 14
    error_message = "windows_admin_password must be at least 14 characters."
  }
}

variable "linux_vms" {
  description = "Map of Linux VMs to provision for lifted-and-shifted workloads."
  type = map(object({
    role            = string
    migration_wave  = string
    size            = string
    zone            = optional(string)
    private_ip      = optional(string)
    os_disk_size_gb = optional(number, 64)
    data_disks = optional(list(object({
      name                 = string
      size_gb              = number
      storage_account_type = optional(string, "Premium_LRS")
      lun                  = number
      caching              = optional(string, "ReadOnly")
    })), [])
    backup_tier = optional(string, "standard")
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in var.linux_vms : contains(["critical", "standard", "none"], v.backup_tier)])
    error_message = "Each Linux VM backup_tier must be one of: critical, standard, none."
  }
}

variable "windows_vms" {
  description = "Map of Windows VMs (including AD Domain Controllers and legacy .NET/IIS app VMs)."
  type = map(object({
    role            = string
    migration_wave  = string
    subnet_key      = string # "adds" or "app_win"
    size            = string
    zone            = optional(string)
    private_ip      = optional(string)
    os_disk_size_gb = optional(number, 128)
    image_sku       = optional(string, "2022-datacenter-azure-edition")
    license_type    = optional(string, "Windows_Server")
    data_disks = optional(list(object({
      name                 = string
      size_gb              = number
      storage_account_type = optional(string, "Premium_LRS")
      lun                  = number
      caching              = optional(string, "None") # Recommended "None" for AD DS NTDS/SYSVOL volume
    })), [])
    backup_tier = optional(string, "critical")
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in var.windows_vms : contains(["adds", "app_win"], v.subnet_key)])
    error_message = "Windows VM subnet_key must be either 'adds' or 'app_win'."
  }

  validation {
    condition     = alltrue([for k, v in var.windows_vms : contains(["critical", "standard", "none"], v.backup_tier)])
    error_message = "Each Windows VM backup_tier must be one of: critical, standard, none."
  }
}

# -----------------------------------------------------------------------------
# AKS Modernization Target
# -----------------------------------------------------------------------------

variable "aks_enabled" {
  description = "Whether to deploy the baseline AKS cluster in this environment."
  type        = bool
  default     = true
}

variable "aks_kubernetes_version" {
  description = "Kubernetes minor/patch version for AKS control plane and node pools."
  type        = string
  default     = "1.30"
}

variable "aks_sku_tier" {
  description = "AKS SKU tier (Free for dev/test, Standard for prod SLA)."
  type        = string
  default     = "Free"

  validation {
    condition     = contains(["Free", "Standard"], var.aks_sku_tier)
    error_message = "aks_sku_tier must be Free or Standard."
  }
}

variable "aks_private_cluster_enabled" {
  description = "Enable private AKS API endpoint (recommended for prod)."
  type        = bool
  default     = false
}

variable "aks_api_authorized_ip_ranges" {
  description = "Authorized IP CIDRs for public AKS API server when private cluster is disabled."
  type        = list(string)
  default     = []
}

variable "aks_system_node_pool" {
  description = "System node pool configuration for CoreDNS, metrics-server, and system add-ons."
  type = object({
    vm_size   = string
    min_count = number
    max_count = number
    zones     = list(string)
  })
  default = {
    vm_size   = "Standard_D4s_v5"
    min_count = 2
    max_count = 4
    zones     = ["1", "2"]
  }
}

variable "aks_user_node_pool" {
  description = "User workload node pool configuration for modernized containerized services."
  type = object({
    enabled   = bool
    vm_size   = string
    min_count = number
    max_count = number
    zones     = list(string)
  })
  default = {
    enabled   = true
    vm_size   = "Standard_D4s_v5"
    min_count = 2
    max_count = 6
    zones     = ["1", "2", "3"]
  }
}

variable "acr_id" {
  description = "Optional Azure Container Registry resource ID for granting AcrPull to the AKS kubelet identity."
  type        = string
  default     = null
}

# -----------------------------------------------------------------------------
# Backup & Retention
# -----------------------------------------------------------------------------

variable "backup_vault_redundancy" {
  description = "Storage redundancy for Recovery Services Vault (LocallyRedundant or GeoRedundant)."
  type        = string
  default     = "LocallyRedundant"

  validation {
    condition     = contains(["LocallyRedundant", "GeoRedundant", "ZoneRedundant"], var.backup_vault_redundancy)
    error_message = "backup_vault_redundancy must be LocallyRedundant, ZoneRedundant, or GeoRedundant."
  }
}

variable "backup_immutability_state" {
  description = "Recovery Services Vault immutability setting (Disabled, Unlocked, or Locked)."
  type        = string
  default     = "Unlocked"

  validation {
    condition     = contains(["Disabled", "Unlocked", "Locked"], var.backup_immutability_state)
    error_message = "backup_immutability_state must be Disabled, Unlocked, or Locked."
  }
}

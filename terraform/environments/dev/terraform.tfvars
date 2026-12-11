environment = "dev"
location    = "westeurope"
cost_center = "cc-infra-4012"
owner_team  = "platform-eng"

vnet_address_space = ["10.40.0.0/16"]

subnet_prefixes = {
  adds      = "10.40.1.0/24"
  app_linux = "10.40.2.0/24"
  app_win   = "10.40.3.0/24"
  aks_nodes = "10.40.16.0/20"
  mgmt      = "10.40.250.0/24"
}

onprem_cidr_blocks  = ["10.10.0.0/16"]
mgmt_allowed_cidrs  = ["10.10.99.0/24", "10.40.250.0/24"]
zabbix_server_cidrs = ["10.10.50.10/32"]
custom_dns_servers  = ["10.40.1.10", "10.10.1.10"]

linux_vms = {
  "app-api-01" = {
    role            = "api-backend"
    migration_wave  = "wave-2-linux-apps"
    size            = "Standard_B2ms"
    private_ip      = "10.40.2.10"
    os_disk_size_gb = 64
    backup_tier     = "standard"
    data_disks = [
      {
        name                 = "data"
        size_gb              = 64
        storage_account_type = "StandardSSD_LRS"
        lun                  = 0
        caching              = "ReadOnly"
      }
    ]
  }
}

windows_vms = {
  "dc-dev-01" = {
    role            = "adds-dc"
    migration_wave  = "wave-1-core-infra"
    subnet_key      = "adds"
    size            = "Standard_B2ms"
    private_ip      = "10.40.1.10"
    os_disk_size_gb = 128
    backup_tier     = "critical"
    data_disks = [
      {
        name                 = "ntds"
        size_gb              = 64
        storage_account_type = "Premium_LRS"
        lun                  = 0
        caching              = "None"
      }
    ]
  }
}

aks_enabled                 = true
aks_kubernetes_version      = "1.30"
aks_sku_tier                = "Free"
aks_private_cluster_enabled = false
aks_api_authorized_ip_ranges = [
  "10.10.99.0/24"
]

aks_system_node_pool = {
  vm_size   = "Standard_D2s_v5"
  min_count = 1
  max_count = 2
  zones     = ["1"]
}

aks_user_node_pool = {
  enabled   = true
  vm_size   = "Standard_D2s_v5"
  min_count = 1
  max_count = 3
  zones     = ["1"]
}

backup_vault_redundancy   = "LocallyRedundant"
backup_immutability_state = "Disabled"

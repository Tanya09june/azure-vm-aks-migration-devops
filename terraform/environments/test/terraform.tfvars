environment = "test"
location    = "westeurope"
cost_center = "cc-infra-4012"
owner_team  = "platform-eng"

vnet_address_space = ["10.41.0.0/16"]

subnet_prefixes = {
  adds      = "10.41.1.0/24"
  app_linux = "10.41.2.0/24"
  app_win   = "10.41.3.0/24"
  aks_nodes = "10.41.16.0/20"
  mgmt      = "10.41.250.0/24"
}

onprem_cidr_blocks  = ["10.10.0.0/16"]
mgmt_allowed_cidrs  = ["10.10.99.0/24", "10.41.250.0/24"]
zabbix_server_cidrs = ["10.10.50.10/32"]
custom_dns_servers  = ["10.41.1.10", "10.10.1.10"]

linux_vms = {
  "app-api-01" = {
    role            = "api-backend"
    migration_wave  = "wave-2-linux-apps"
    size            = "Standard_D2s_v5"
    zone            = "1"
    private_ip      = "10.41.2.10"
    os_disk_size_gb = 64
    backup_tier     = "standard"
    data_disks = [
      {
        name                 = "data"
        size_gb              = 128
        storage_account_type = "Premium_LRS"
        lun                  = 0
        caching              = "ReadOnly"
      }
    ]
  }
}

windows_vms = {
  "dc-test-01" = {
    role            = "adds-dc"
    migration_wave  = "wave-1-core-infra"
    subnet_key      = "adds"
    size            = "Standard_D2s_v5"
    zone            = "1"
    private_ip      = "10.41.1.10"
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
  "erp-iis-01" = {
    role            = "legacy-iis-app"
    migration_wave  = "wave-2-windows-apps"
    subnet_key      = "app_win"
    size            = "Standard_D4s_v5"
    zone            = "2"
    private_ip      = "10.41.3.10"
    os_disk_size_gb = 128
    backup_tier     = "standard"
    data_disks = [
      {
        name                 = "appdata"
        size_gb              = 256
        storage_account_type = "Premium_LRS"
        lun                  = 0
        caching              = "ReadOnly"
      }
    ]
  }
}

aks_enabled                 = true
aks_kubernetes_version      = "1.30"
aks_sku_tier                = "Free"
aks_private_cluster_enabled = true

aks_system_node_pool = {
  vm_size   = "Standard_D4s_v5"
  min_count = 2
  max_count = 3
  zones     = ["1", "2"]
}

aks_user_node_pool = {
  enabled   = true
  vm_size   = "Standard_D4s_v5"
  min_count = 2
  max_count = 4
  zones     = ["1", "2"]
}

backup_vault_redundancy   = "LocallyRedundant"
backup_immutability_state = "Unlocked"

environment = "prod"
location    = "westeurope"
cost_center = "cc-infra-4012"
owner_team  = "platform-eng"

vnet_address_space = ["10.42.0.0/16"]

subnet_prefixes = {
  adds      = "10.42.1.0/24"
  app_linux = "10.42.2.0/24"
  app_win   = "10.42.3.0/24"
  aks_nodes = "10.42.16.0/20"
  mgmt      = "10.42.250.0/24"
}

onprem_cidr_blocks  = ["10.10.0.0/16"]
mgmt_allowed_cidrs  = ["10.10.99.0/24", "10.42.250.0/24"]
zabbix_server_cidrs = ["10.10.50.10/32", "10.42.250.10/32"]
custom_dns_servers  = ["10.42.1.10", "10.42.1.11"]

linux_vms = {
  "app-api-01" = {
    role            = "api-backend"
    migration_wave  = "wave-2-linux-apps"
    size            = "Standard_D4s_v5"
    zone            = "1"
    private_ip      = "10.42.2.10"
    os_disk_size_gb = 64
    backup_tier     = "critical"
    data_disks = [
      {
        name                 = "data"
        size_gb              = 256
        storage_account_type = "Premium_LRS"
        lun                  = 0
        caching              = "ReadOnly"
      }
    ]
  }
  "app-api-02" = {
    role            = "api-backend"
    migration_wave  = "wave-2-linux-apps"
    size            = "Standard_D4s_v5"
    zone            = "2"
    private_ip      = "10.42.2.11"
    os_disk_size_gb = 64
    backup_tier     = "critical"
    data_disks = [
      {
        name                 = "data"
        size_gb              = 256
        storage_account_type = "Premium_LRS"
        lun                  = 0
        caching              = "ReadOnly"
      }
    ]
  }
}

windows_vms = {
  "dc-prod-01" = {
    role            = "adds-dc"
    migration_wave  = "wave-1-core-infra"
    subnet_key      = "adds"
    size            = "Standard_D4s_v5"
    zone            = "1"
    private_ip      = "10.42.1.10"
    os_disk_size_gb = 128
    backup_tier     = "critical"
    data_disks = [
      {
        name                 = "ntds"
        size_gb              = 128
        storage_account_type = "Premium_LRS"
        lun                  = 0
        caching              = "None"
      }
    ]
  }
  "dc-prod-02" = {
    role            = "adds-dc"
    migration_wave  = "wave-1-core-infra"
    subnet_key      = "adds"
    size            = "Standard_D4s_v5"
    zone            = "2"
    private_ip      = "10.42.1.11"
    os_disk_size_gb = 128
    backup_tier     = "critical"
    data_disks = [
      {
        name                 = "ntds"
        size_gb              = 128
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
    size            = "Standard_E4s_v5"
    zone            = "1"
    private_ip      = "10.42.3.10"
    os_disk_size_gb = 128
    backup_tier     = "critical"
    data_disks = [
      {
        name                 = "appdata"
        size_gb              = 512
        storage_account_type = "Premium_LRS"
        lun                  = 0
        caching              = "ReadOnly"
      }
    ]
  }
}

aks_enabled                 = true
aks_kubernetes_version      = "1.30"
aks_sku_tier                = "Standard"
aks_private_cluster_enabled = true

aks_system_node_pool = {
  vm_size   = "Standard_D4s_v5"
  min_count = 3
  max_count = 5
  zones     = ["1", "2", "3"]
}

aks_user_node_pool = {
  enabled   = true
  vm_size   = "Standard_D8s_v5"
  min_count = 3
  max_count = 10
  zones     = ["1", "2", "3"]
}

backup_vault_redundancy   = "GeoRedundant"
backup_immutability_state = "Locked"

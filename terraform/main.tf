resource "azurerm_resource_group" "network" {
  name     = "rg-${local.name_prefix}-network"
  location = var.location
  tags     = merge(local.common_tags, { layer = "network" })
}

resource "azurerm_resource_group" "compute" {
  name     = "rg-${local.name_prefix}-compute"
  location = var.location
  tags     = merge(local.common_tags, { layer = "compute" })
}

resource "azurerm_resource_group" "aks" {
  count = var.aks_enabled ? 1 : 0

  name     = "rg-${local.name_prefix}-aks"
  location = var.location
  tags     = merge(local.common_tags, { layer = "aks" })
}

resource "azurerm_resource_group" "backup" {
  name     = "rg-${local.name_prefix}-backup"
  location = var.location
  tags     = merge(local.common_tags, { layer = "backup" })
}

module "network" {
  source = "./modules/network"

  name_prefix             = local.name_prefix
  location                = var.location
  resource_group_name     = azurerm_resource_group.network.name
  vnet_address_space      = var.vnet_address_space
  subnet_prefixes         = var.subnet_prefixes
  onprem_cidr_blocks      = var.onprem_cidr_blocks
  mgmt_allowed_cidrs      = var.mgmt_allowed_cidrs
  zabbix_server_cidrs     = var.zabbix_server_cidrs
  custom_dns_servers      = var.custom_dns_servers
  hub_vnet_id             = var.hub_vnet_id
  hub_firewall_private_ip = var.hub_firewall_private_ip
  tags                    = local.common_tags
}

module "compute" {
  source = "./modules/compute"

  name_prefix            = local.name_prefix
  environment            = var.environment
  location               = var.location
  resource_group_name    = azurerm_resource_group.compute.name
  subnet_ids             = module.network.subnet_ids
  linux_admin_username   = var.linux_admin_username
  linux_ssh_public_key   = var.linux_ssh_public_key
  windows_admin_username = var.windows_admin_username
  windows_admin_password = var.windows_admin_password
  linux_vms              = var.linux_vms
  windows_vms            = var.windows_vms
  tags                   = local.common_tags
}

module "aks" {
  count  = var.aks_enabled ? 1 : 0
  source = "./modules/aks"

  name_prefix               = local.name_prefix
  environment               = var.environment
  location                  = var.location
  resource_group_name       = azurerm_resource_group.aks[0].name
  node_resource_group_name  = "rg-${local.name_prefix}-aks-nodes"
  subnet_id                 = module.network.subnet_ids["aks_nodes"]
  kubernetes_version        = var.aks_kubernetes_version
  sku_tier                  = var.aks_sku_tier
  private_cluster_enabled   = var.aks_private_cluster_enabled
  api_authorized_ip_ranges  = var.aks_api_authorized_ip_ranges
  system_node_pool          = var.aks_system_node_pool
  user_node_pool            = var.aks_user_node_pool
  acr_id                    = var.acr_id
  tags                      = local.common_tags
}

module "backup" {
  source = "./modules/backup"

  name_prefix         = local.name_prefix
  environment         = var.environment
  location            = var.location
  resource_group_name = azurerm_resource_group.backup.name
  vault_redundancy    = var.backup_vault_redundancy
  immutability_state  = var.backup_immutability_state
  protected_vms       = local.backup_vm_targets
  tags                = local.common_tags
}

resource "azurerm_kubernetes_cluster" "this" {
  name                      = "aks-${var.name_prefix}"
  location                  = var.location
  resource_group_name       = var.resource_group_name
  node_resource_group       = var.node_resource_group_name
  dns_prefix                = "aks-${var.name_prefix}"
  kubernetes_version        = var.kubernetes_version
  sku_tier                  = var.sku_tier
  private_cluster_enabled   = var.private_cluster_enabled
  oidc_issuer_enabled       = true
  workload_identity_enabled = true
  local_account_disabled    = true

  default_node_pool {
    name                         = "system"
    vm_size                      = var.system_node_pool.vm_size
    vnet_subnet_id               = var.subnet_id
    enable_auto_scaling          = true
    min_count                    = var.system_node_pool.min_count
    max_count                    = var.system_node_pool.max_count
    zones                        = var.system_node_pool.zones
    os_disk_size_gb              = 64
    os_disk_type                 = "Managed"
    only_critical_addons_enabled = var.user_node_pool.enabled

    upgrade_settings {
      max_surge = "10%"
    }
  }

  identity {
    type = "SystemAssigned"
  }

  azure_active_directory_role_based_access_control {
    managed            = true
    azure_rbac_enabled = true
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    pod_cidr            = "192.168.0.0/16"
    service_cidr        = "172.16.0.0/16"
    dns_service_ip      = "172.16.0.10"
    load_balancer_sku   = "standard"
  }

  dynamic "api_server_access_profile" {
    for_each = !var.private_cluster_enabled && length(var.api_authorized_ip_ranges) > 0 ? [1] : []
    content {
      authorized_ip_ranges = var.api_authorized_ip_ranges
    }
  }

  tags = merge(var.tags, {
    role           = "aks-platform"
    migration_wave = "wave-3-modernization"
  })
}

resource "azurerm_kubernetes_cluster_node_pool" "workloads" {
  count = var.user_node_pool.enabled ? 1 : 0

  name                  = "workloads"
  kubernetes_cluster_id = azurerm_kubernetes_cluster.this.id
  vm_size               = var.user_node_pool.vm_size
  vnet_subnet_id        = var.subnet_id
  mode                  = "User"
  enable_auto_scaling   = true
  min_count             = var.user_node_pool.min_count
  max_count             = var.user_node_pool.max_count
  zones                 = var.user_node_pool.zones
  os_disk_size_gb       = 128

  node_labels = {
    "workload-tier" = "migrated-apps"
  }

  upgrade_settings {
    max_surge = "25%"
  }

  tags = var.tags
}

# Least-privilege RBAC: allow cluster identity to manage internal LB/IPs only in its dedicated subnet.
resource "azurerm_role_assignment" "aks_subnet_network_contributor" {
  scope                = var.subnet_id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_kubernetes_cluster.this.identity[0].principal_id
}

# Optional AcrPull grant for kubelet identity when pulling container images from enterprise ACR.
resource "azurerm_role_assignment" "kubelet_acr_pull" {
  count = var.acr_id != null ? 1 : 0

  scope                = var.acr_id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
}

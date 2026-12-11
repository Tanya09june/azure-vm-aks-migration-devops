output "resource_groups" {
  description = "Provisioned resource group names by platform layer."
  value = {
    network = azurerm_resource_group.network.name
    compute = azurerm_resource_group.compute.name
    aks     = var.aks_enabled ? azurerm_resource_group.aks[0].name : null
    backup  = azurerm_resource_group.backup.name
  }
}

output "vnet_id" {
  description = "Resource ID of the spoke VNet."
  value       = module.network.vnet_id
}

output "subnet_ids" {
  description = "Map of subnet names to resource IDs."
  value       = module.network.subnet_ids
}

output "linux_vm_private_ips" {
  description = "Private IP addresses of migrated Linux VMs."
  value       = { for k, v in module.compute.linux_vms : k => v.private_ip }
}

output "windows_vm_private_ips" {
  description = "Private IP addresses of migrated Windows VMs."
  value       = { for k, v in module.compute.windows_vms : k => v.private_ip }
}

output "aks_cluster_name" {
  description = "Name of the AKS cluster when enabled."
  value       = var.aks_enabled ? module.aks[0].cluster_name : null
}

output "aks_oidc_issuer_url" {
  description = "AKS OIDC issuer URL for Workload Identity federation."
  value       = var.aks_enabled ? module.aks[0].oidc_issuer_url : null
}

output "recovery_vault_id" {
  description = "Resource ID of the Recovery Services Vault."
  value       = module.backup.vault_id
}

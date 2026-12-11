locals {
  name_prefix = "${var.project}-${var.environment}"

  common_tags = {
    environment = var.environment
    project     = var.project
    cost_center = var.cost_center
    owner       = var.owner_team
    managed_by  = "terraform"
  }

  # Flatten all VM IDs and tiers for the backup module without duplicating resource lookups.
  backup_vm_targets = merge(
    {
      for name, vm in module.compute.linux_vms :
      name => {
        vm_id       = vm.id
        backup_tier = var.linux_vms[name].backup_tier
      }
      if var.linux_vms[name].backup_tier != "none"
    },
    {
      for name, vm in module.compute.windows_vms :
      name => {
        vm_id       = vm.id
        backup_tier = var.windows_vms[name].backup_tier
      }
      if var.windows_vms[name].backup_tier != "none"
    }
  )
}

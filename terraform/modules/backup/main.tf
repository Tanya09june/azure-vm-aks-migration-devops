locals {
  policy_definitions = {
    critical = {
      name                           = "pol-${var.name_prefix}-vm-critical"
      backup_time                    = "02:00"
      instant_restore_retention_days = 5
      daily_retention_count          = 30
      weekly_retention_count         = 12
      monthly_retention_count        = 12
    }
    standard = {
      name                           = "pol-${var.name_prefix}-vm-standard"
      backup_time                    = "03:00"
      instant_restore_retention_days = 2
      daily_retention_count          = 14
      weekly_retention_count         = 4
      monthly_retention_count        = null
    }
  }
}

resource "azurerm_recovery_services_vault" "this" {
  name                = "rsv-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "Standard"
  storage_mode_type   = var.vault_redundancy
  immutability        = var.immutability_state
  soft_delete_enabled = true

  tags = var.tags
}

resource "azurerm_backup_policy_vm" "policies" {
  for_each = local.policy_definitions

  name                           = each.value.name
  resource_group_name            = var.resource_group_name
  recovery_vault_name            = azurerm_recovery_services_vault.this.name
  policy_type                    = "V2"
  timezone                       = "UTC"
  instant_restore_retention_days = each.value.instant_restore_retention_days

  backup {
    frequency = "Daily"
    time      = each.value.backup_time
  }

  retention_daily {
    count = each.value.daily_retention_count
  }

  retention_weekly {
    count    = each.value.weekly_retention_count
    weekdays = ["Sunday"]
  }

  dynamic "retention_monthly" {
    for_each = each.value.monthly_retention_count != null ? [each.value.monthly_retention_count] : []
    content {
      count    = retention_monthly.value
      weekdays = ["Sunday"]
      weeks    = ["First"]
    }
  }
}

resource "azurerm_backup_protected_vm" "this" {
  for_each = var.protected_vms

  resource_group_name = var.resource_group_name
  recovery_vault_name = azurerm_recovery_services_vault.this.name
  source_vm_id        = each.value.vm_id
  backup_policy_id    = azurerm_backup_policy_vm.policies[each.value.backup_tier].id
}

locals {
  linux_data_disks = merge([
    for vm_key, vm in var.linux_vms : {
      for d in vm.data_disks :
      "${vm_key}-${d.name}" => {
        vm_key               = vm_key
        vm_id                = azurerm_linux_virtual_machine.this[vm_key].id
        disk_name            = "disk-${var.name_prefix}-${vm_key}-${d.name}"
        size_gb              = d.size_gb
        storage_account_type = d.storage_account_type
        lun                  = d.lun
        caching              = d.caching
        zone                 = vm.zone
        tags                 = merge(var.tags, { os = "linux", role = vm.role, migration_wave = vm.migration_wave })
      }
    }
  ]...)

  windows_data_disks = merge([
    for vm_key, vm in var.windows_vms : {
      for d in vm.data_disks :
      "${vm_key}-${d.name}" => {
        vm_key               = vm_key
        vm_id                = azurerm_windows_virtual_machine.this[vm_key].id
        disk_name            = "disk-${var.name_prefix}-${vm_key}-${d.name}"
        size_gb              = d.size_gb
        storage_account_type = d.storage_account_type
        lun                  = d.lun
        caching              = d.caching
        zone                 = vm.zone
        tags                 = merge(var.tags, { os = "windows", role = vm.role, migration_wave = vm.migration_wave })
      }
    }
  ]...)

  all_data_disks = merge(local.linux_data_disks, local.windows_data_disks)
}

# -----------------------------------------------------------------------------
# Linux Workloads
# -----------------------------------------------------------------------------

resource "azurerm_network_interface" "linux" {
  for_each = var.linux_vms

  name                = "nic-${var.name_prefix}-${each.key}"
  location            = var.location
  resource_group_name = var.resource_group_name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.subnet_ids["app_linux"]
    private_ip_address_allocation = each.value.private_ip != null ? "Static" : "Dynamic"
    private_ip_address            = each.value.private_ip
  }

  tags = merge(var.tags, {
    os             = "linux"
    role           = each.value.role
    migration_wave = each.value.migration_wave
  })
}

resource "azurerm_linux_virtual_machine" "this" {
  for_each = var.linux_vms

  name                = "vm-${var.name_prefix}-${each.key}"
  computer_name       = each.key
  location            = var.location
  resource_group_name = var.resource_group_name
  size                = each.value.size
  zone                = each.value.zone
  admin_username      = var.linux_admin_username

  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.linux[each.key].id]

  admin_ssh_key {
    username   = var.linux_admin_username
    public_key = var.linux_ssh_public_key
  }

  os_disk {
    name                 = "osdisk-${var.name_prefix}-${each.key}"
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = each.value.os_disk_size_gb
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  identity {
    type = "SystemAssigned"
  }

  boot_diagnostics {}

  tags = merge(var.tags, {
    os             = "linux"
    role           = each.value.role
    migration_wave = each.value.migration_wave
  })
}

# -----------------------------------------------------------------------------
# Windows Workloads (AD DS Domain Controllers & Legacy App VMs)
# -----------------------------------------------------------------------------

resource "azurerm_network_interface" "windows" {
  for_each = var.windows_vms

  name                = "nic-${var.name_prefix}-${each.key}"
  location            = var.location
  resource_group_name = var.resource_group_name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.subnet_ids[each.value.subnet_key]
    private_ip_address_allocation = each.value.private_ip != null ? "Static" : "Dynamic"
    private_ip_address            = each.value.private_ip
  }

  tags = merge(var.tags, {
    os             = "windows"
    role           = each.value.role
    migration_wave = each.value.migration_wave
  })
}

resource "azurerm_windows_virtual_machine" "this" {
  for_each = var.windows_vms

  name                = "vm-${var.name_prefix}-${each.key}"
  computer_name       = substr(replace(each.key, "-", ""), 0, 15)
  location            = var.location
  resource_group_name = var.resource_group_name
  size                = each.value.size
  zone                = each.value.zone
  admin_username      = var.windows_admin_username
  admin_password      = var.windows_admin_password
  license_type        = each.value.license_type

  enable_automatic_updates = each.value.role == "adds-dc" ? false : true
  patch_mode               = each.value.role == "adds-dc" ? "Manual" : "AutomaticByOS"
  timezone                 = "UTC"
  network_interface_ids    = [azurerm_network_interface.windows[each.key].id]

  os_disk {
    name                 = "osdisk-${var.name_prefix}-${each.key}"
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = each.value.os_disk_size_gb
  }

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = each.value.image_sku
    version   = "latest"
  }

  identity {
    type = "SystemAssigned"
  }

  boot_diagnostics {}

  tags = merge(var.tags, {
    os             = "windows"
    role           = each.value.role
    migration_wave = each.value.migration_wave
  })
}

# -----------------------------------------------------------------------------
# Managed Data Disks & Attachments (Shared across Linux and Windows)
# -----------------------------------------------------------------------------

resource "azurerm_managed_disk" "data" {
  for_each = local.all_data_disks

  name                 = each.value.disk_name
  location             = var.location
  resource_group_name  = var.resource_group_name
  storage_account_type = each.value.storage_account_type
  create_option        = "Empty"
  disk_size_gb         = each.value.size_gb
  zone                 = each.value.zone
  tags                 = each.value.tags
}

resource "azurerm_virtual_machine_data_disk_attachment" "data" {
  for_each = local.all_data_disks

  managed_disk_id    = azurerm_managed_disk.data[each.key].id
  virtual_machine_id = each.value.vm_id
  lun                = each.value.lun
  caching            = each.value.caching
}

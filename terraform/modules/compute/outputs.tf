output "linux_vms" {
  value = {
    for k, vm in azurerm_linux_virtual_machine.this : k => {
      id         = vm.id
      name       = vm.name
      private_ip = azurerm_network_interface.linux[k].private_ip_address
      principal_id = vm.identity[0].principal_id
    }
  }
}

output "windows_vms" {
  value = {
    for k, vm in azurerm_windows_virtual_machine.this : k => {
      id           = vm.id
      name         = vm.name
      private_ip   = azurerm_network_interface.windows[k].private_ip_address
      principal_id = vm.identity[0].principal_id
    }
  }
}

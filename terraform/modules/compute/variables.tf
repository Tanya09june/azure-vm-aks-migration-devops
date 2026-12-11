variable "name_prefix" {
  type = string
}

variable "environment" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "subnet_ids" {
  type = map(string)
}

variable "linux_admin_username" {
  type = string
}

variable "linux_ssh_public_key" {
  type      = string
  sensitive = true
}

variable "windows_admin_username" {
  type = string
}

variable "windows_admin_password" {
  type      = string
  sensitive = true
}

variable "linux_vms" {
  type = map(object({
    role            = string
    migration_wave  = string
    size            = string
    zone            = optional(string)
    private_ip      = optional(string)
    os_disk_size_gb = optional(number, 64)
    data_disks = optional(list(object({
      name                 = string
      size_gb              = number
      storage_account_type = optional(string, "Premium_LRS")
      lun                  = number
      caching              = optional(string, "ReadOnly")
    })), [])
    backup_tier = optional(string, "standard")
  }))
}

variable "windows_vms" {
  type = map(object({
    role            = string
    migration_wave  = string
    subnet_key      = string
    size            = string
    zone            = optional(string)
    private_ip      = optional(string)
    os_disk_size_gb = optional(number, 128)
    image_sku       = optional(string, "2022-datacenter-azure-edition")
    license_type    = optional(string, "Windows_Server")
    data_disks = optional(list(object({
      name                 = string
      size_gb              = number
      storage_account_type = optional(string, "Premium_LRS")
      lun                  = number
      caching              = optional(string, "None")
    })), [])
    backup_tier = optional(string, "critical")
  }))
}

variable "tags" {
  type = map(string)
}

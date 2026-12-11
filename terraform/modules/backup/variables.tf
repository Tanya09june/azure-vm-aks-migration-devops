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

variable "vault_redundancy" {
  type = string
}

variable "immutability_state" {
  type = string
}

variable "protected_vms" {
  type = map(object({
    vm_id       = string
    backup_tier = string
  }))
}

variable "tags" {
  type = map(string)
}

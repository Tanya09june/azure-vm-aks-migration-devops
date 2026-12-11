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

variable "node_resource_group_name" {
  type = string
}

variable "subnet_id" {
  type = string
}

variable "kubernetes_version" {
  type = string
}

variable "sku_tier" {
  type = string
}

variable "private_cluster_enabled" {
  type = bool
}

variable "api_authorized_ip_ranges" {
  type    = list(string)
  default = []
}

variable "system_node_pool" {
  type = object({
    vm_size   = string
    min_count = number
    max_count = number
    zones     = list(string)
  })
}

variable "user_node_pool" {
  type = object({
    enabled   = bool
    vm_size   = string
    min_count = number
    max_count = number
    zones     = list(string)
  })
}

variable "acr_id" {
  type    = string
  default = null
}

variable "tags" {
  type = map(string)
}

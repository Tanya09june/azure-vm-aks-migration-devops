variable "name_prefix" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "vnet_address_space" {
  type = list(string)
}

variable "subnet_prefixes" {
  type = object({
    adds      = string
    app_linux = string
    app_win   = string
    aks_nodes = string
    mgmt      = string
  })
}

variable "onprem_cidr_blocks" {
  type = list(string)
}

variable "mgmt_allowed_cidrs" {
  type = list(string)
}

variable "zabbix_server_cidrs" {
  type = list(string)
}

variable "custom_dns_servers" {
  type    = list(string)
  default = []
}

variable "hub_vnet_id" {
  type    = string
  default = null
}

variable "hub_firewall_private_ip" {
  type    = string
  default = null
}

variable "tags" {
  type = map(string)
}

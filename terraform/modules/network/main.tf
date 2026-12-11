locals {
  subnets = {
    adds = {
      name           = "snet-${var.name_prefix}-adds"
      address_prefix = var.subnet_prefixes.adds
    }
    app_linux = {
      name           = "snet-${var.name_prefix}-app-linux"
      address_prefix = var.subnet_prefixes.app_linux
    }
    app_win = {
      name           = "snet-${var.name_prefix}-app-win"
      address_prefix = var.subnet_prefixes.app_win
    }
    aks_nodes = {
      name           = "snet-${var.name_prefix}-aks-nodes"
      address_prefix = var.subnet_prefixes.aks_nodes
    }
    mgmt = {
      name           = "snet-${var.name_prefix}-mgmt"
      address_prefix = var.subnet_prefixes.mgmt
    }
  }

  # Combined trusted internal CIDR ranges (spoke VNet + on-premises).
  internal_trusted_cidrs = concat(var.vnet_address_space, var.onprem_cidr_blocks)

  # Subnets that route egress through the central Azure Firewall when configured.
  firewall_routed_subnets = toset(["adds", "app_linux", "app_win", "mgmt"])

  # Shared NSG baseline rules parameterized per subnet role.
  nsg_definitions = {
    adds = [
      {
        name                         = "AllowADReplicationAndAuthInbound"
        priority                     = 100
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "*"
        source_port_range            = "*"
        destination_port_ranges      = ["53", "88", "135", "389", "445", "636", "3268", "3269", "49152-65535"]
        source_address_prefixes      = local.internal_trusted_cidrs
        destination_address_prefixes = [var.subnet_prefixes.adds]
      },
      {
        name                         = "AllowMgmtRDPWinRMInbound"
        priority                     = 110
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "Tcp"
        source_port_range            = "*"
        destination_port_ranges      = ["3389", "5986"]
        source_address_prefixes      = var.mgmt_allowed_cidrs
        destination_address_prefixes = [var.subnet_prefixes.adds]
      },
      {
        name                         = "AllowZabbixAgentInbound"
        priority                     = 120
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "Tcp"
        source_port_range            = "*"
        destination_port_ranges      = ["10050"]
        source_address_prefixes      = var.zabbix_server_cidrs
        destination_address_prefixes = [var.subnet_prefixes.adds]
      }
    ]

    app_linux = [
      {
        name                         = "AllowInternalAppHTTPInbound"
        priority                     = 100
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "Tcp"
        source_port_range            = "*"
        destination_port_ranges      = ["80", "443", "8080", "8443"]
        source_address_prefixes      = local.internal_trusted_cidrs
        destination_address_prefixes = [var.subnet_prefixes.app_linux]
      },
      {
        name                         = "AllowMgmtSSHInbound"
        priority                     = 110
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "Tcp"
        source_port_range            = "*"
        destination_port_ranges      = ["22"]
        source_address_prefixes      = var.mgmt_allowed_cidrs
        destination_address_prefixes = [var.subnet_prefixes.app_linux]
      },
      {
        name                         = "AllowZabbixAgentInbound"
        priority                     = 120
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "Tcp"
        source_port_range            = "*"
        destination_port_ranges      = ["10050"]
        source_address_prefixes      = var.zabbix_server_cidrs
        destination_address_prefixes = [var.subnet_prefixes.app_linux]
      }
    ]

    app_win = [
      {
        name                         = "AllowInternalAppHTTPInbound"
        priority                     = 100
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "Tcp"
        source_port_range            = "*"
        destination_port_ranges      = ["80", "443", "1433"]
        source_address_prefixes      = local.internal_trusted_cidrs
        destination_address_prefixes = [var.subnet_prefixes.app_win]
      },
      {
        name                         = "AllowMgmtRDPWinRMInbound"
        priority                     = 110
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "Tcp"
        source_port_range            = "*"
        destination_port_ranges      = ["3389", "5986"]
        source_address_prefixes      = var.mgmt_allowed_cidrs
        destination_address_prefixes = [var.subnet_prefixes.app_win]
      },
      {
        name                         = "AllowZabbixAgentInbound"
        priority                     = 120
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "Tcp"
        source_port_range            = "*"
        destination_port_ranges      = ["10050"]
        source_address_prefixes      = var.zabbix_server_cidrs
        destination_address_prefixes = [var.subnet_prefixes.app_win]
      }
    ]

    aks_nodes = [
      {
        name                         = "AllowInternalIngressToAKS"
        priority                     = 100
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "Tcp"
        source_port_range            = "*"
        destination_port_ranges      = ["80", "443", "10250"]
        source_address_prefixes      = local.internal_trusted_cidrs
        destination_address_prefixes = [var.subnet_prefixes.aks_nodes]
      },
      {
        name                         = "AllowZabbixAgentInbound"
        priority                     = 120
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "Tcp"
        source_port_range            = "*"
        destination_port_ranges      = ["10050"]
        source_address_prefixes      = var.zabbix_server_cidrs
        destination_address_prefixes = [var.subnet_prefixes.aks_nodes]
      }
    ]

    mgmt = [
      {
        name                         = "AllowBastionAndCorpMgmtInbound"
        priority                     = 100
        direction                    = "Inbound"
        access                       = "Allow"
        protocol                     = "Tcp"
        source_port_range            = "*"
        destination_port_ranges      = ["22", "3389"]
        source_address_prefixes      = var.mgmt_allowed_cidrs
        destination_address_prefixes = [var.subnet_prefixes.mgmt]
      }
    ]
  }
}

resource "azurerm_virtual_network" "this" {
  name                = "vnet-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  address_space       = var.vnet_address_space
  dns_servers         = length(var.custom_dns_servers) > 0 ? var.custom_dns_servers : null
  tags                = var.tags
}

resource "azurerm_subnet" "this" {
  for_each = local.subnets

  name                 = each.value.name
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [each.value.address_prefix]
}

resource "azurerm_network_security_group" "this" {
  for_each = local.subnets

  name                = "nsg-${each.value.name}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  dynamic "security_rule" {
    for_each = local.nsg_definitions[each.key]
    content {
      name                         = security_rule.value.name
      priority                     = security_rule.value.priority
      direction                    = security_rule.value.direction
      access                       = security_rule.value.access
      protocol                     = security_rule.value.protocol
      source_port_range            = security_rule.value.source_port_range
      destination_port_ranges      = security_rule.value.destination_port_ranges
      source_address_prefixes      = security_rule.value.source_address_prefixes
      destination_address_prefixes = security_rule.value.destination_address_prefixes
    }
  }

  # Explicit deny-all inbound safeguard below AzureLoadBalancer default probe allowance.
  security_rule {
    name                       = "DenyAllOtherInbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "this" {
  for_each = local.subnets

  subnet_id                 = azurerm_subnet.this[each.key].id
  network_security_group_id = azurerm_network_security_group.this[each.key].id
}

# Optional forced-tunneling route table via hub Azure Firewall
resource "azurerm_route_table" "hub_egress" {
  count = var.hub_firewall_private_ip != null ? 1 : 0

  name                          = "rt-${var.name_prefix}-hub-egress"
  location                      = var.location
  resource_group_name           = var.resource_group_name
  disable_bgp_route_propagation = true
  tags                          = var.tags

  route {
    name                   = "default-via-hub-fw"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = var.hub_firewall_private_ip
  }
}

resource "azurerm_subnet_route_table_association" "hub_egress" {
  for_each = var.hub_firewall_private_ip != null ? local.firewall_routed_subnets : toset([])

  subnet_id      = azurerm_subnet.this[each.key].id
  route_table_id = azurerm_route_table.hub_egress[0].id
}

# Optional spoke-to-hub VNet peering (hub-to-spoke side managed in central connectivity repo)
resource "azurerm_virtual_network_peering" "to_hub" {
  count = var.hub_vnet_id != null ? 1 : 0

  name                         = "peer-${var.name_prefix}-to-hub"
  resource_group_name          = var.resource_group_name
  virtual_network_name         = azurerm_virtual_network.this.name
  remote_virtual_network_id    = var.hub_vnet_id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
  use_remote_gateways          = true
}

locals {
  # terraform/VERSION via the generated version.tf; var.module_version overrides.
  module_version = coalesce(var.module_version, local.tree_version)

  is_confidential = var.security_type == "ConfidentialVM"
  is_trusted      = var.security_type == "TrustedLaunch"
  # Azure grants a vTPM only with TrustedLaunch or ConfidentialVM, so a Standard VM has neither
  # Secure Boot nor a vTPM.
  is_standard = var.security_type == "Standard"

  # Secure Boot: the caller's value, else on for a gallery version and a Marketplace image and
  # off for a managed image. Outside Standard the vTPM is always on (variables.tf).
  secure_boot = local.is_standard ? false : coalesce(var.secure_boot_enabled, var.managed_image_id == null)
  vtpm        = local.is_standard ? false : var.vtpm_enabled

  # ConfidentialVM OS disks carry the guest-state encryption profile, or with
  # DiskWithVMGuestState also have the platform encrypt the OS disk.
  disk_encrypted           = var.os_disk_security_encryption_type == "DiskWithVMGuestState"
  security_encryption_type = local.is_confidential ? var.os_disk_security_encryption_type : null

  # WAN and LAN accelerated networking: the caller's value, else on except for a ConfidentialVM,
  # which Azure does not offer it for.
  dataplane_accelerated_networking = coalesce(var.dataplane_accelerated_networking, !local.is_confidential)

  # Exactly one image source; counted here and enforced by a VM precondition.
  image_sources = compact([
    var.gallery_image_id,
    var.managed_image_id,
    var.marketplace_image == null ? "" : "marketplace",
  ])
  source_image_id = coalesce(var.gallery_image_id, var.managed_image_id, "unset") == "unset" ? null : coalesce(var.gallery_image_id, var.managed_image_id)

  # The eShield-Q Gateway listing is a plan-bearing offer, so the plan block is on
  # unless the caller says the image has none (a third-party, plan-less image).
  needs_plan = var.marketplace_image != null && try(var.marketplace_image.plan, true)

  resource_group_name = var.create_resource_group ? azurerm_resource_group.rg[0].name : var.resource_group_name

  mgmt_subnet_id = var.create_network ? azurerm_subnet.mgmt[0].id : var.mgmt_subnet_id
  wan_subnet_id  = var.create_network ? azurerm_subnet.wan[0].id : var.wan_subnet_id
  lan_subnet_id  = var.create_network ? azurerm_subnet.lan[0].id : var.lan_subnet_id

  mgmt_nsg_id = var.create_mgmt_nsg ? azurerm_network_security_group.mgmt[0].id : var.mgmt_nsg_id
  wan_nsg_id  = var.create_wan_nsg ? azurerm_network_security_group.wan[0].id : var.wan_nsg_id

  # A subnet id encodes both the subnet name and its VNet's, in BOTH modes, so
  # these need no data source (which would add a read permission for nothing).
  # A NIC is placed by subnet NAME, not by id.
  subnet_names = {
    for role, id in {
      mgmt = local.mgmt_subnet_id
      wan  = local.wan_subnet_id
      lan  = local.lan_subnet_id
    } : role => element(reverse(split("/", id)), 0)
  }
  vnet_name = element(reverse(split("/", split("/subnets/", local.lan_subnet_id)[0])), 0)

  lan_route_table_name = coalesce(var.lan_route_table_name, "${var.name_prefix}-lan-rt")

  zones = var.availability_zone == null ? null : [var.availability_zone]

  ssh_public_key = var.generate_ssh_key ? tls_private_key.ssh[0].public_key_openssh : var.admin_ssh_public_key

  tags = merge(
    # var.tags FIRST: everything after it is module-owned identity, and a
    # caller must not be able to overwrite the provenance the module
    # and its release rely on. merge() lets later keys win, so ordering IS the rule.
    var.tags,
    {
      sk_managed_by     = "terraform"
      sk_module         = "eshieldq_gateway_azure"
      sk_module_version = local.module_version
      sk_image_variant  = var.image_variant
      sk_security_type  = var.security_type
    },
    var.run_id == null ? {} : { sk_run_id = var.run_id },
    var.owner == null ? {} : { sk_owner = var.owner },
    var.expires_at == null ? {} : { sk_expires_at = var.expires_at },
  )
}

# The VM alone also carries sk_wan_ip / sk_lan_ip: how the appliance tells WAN from
# LAN on Azure. IMDS lists the primary NIC first and the others in no fixed order
# (not the order of network_interface_ids), so the appliance matches these
# addresses against IMDS's interface list instead. Without them its data plane does
# not start. After local.tags, so a caller's var.tags cannot override them.
locals {
  vm_tags = merge(local.tags, {
    sk_wan_ip = azurerm_network_interface.wan.private_ip_address
    sk_lan_ip = azurerm_network_interface.lan.private_ip_address
  })
}

## Resource group

resource "azurerm_resource_group" "rg" {
  count = var.create_resource_group ? 1 : 0

  name     = var.resource_group_name
  location = var.location
  tags     = local.tags
}

## SSH key (dev/test only -- private key lands in state)

resource "tls_private_key" "ssh" {
  count = var.generate_ssh_key ? 1 : 0

  algorithm = "RSA"
  rsa_bits  = 4096
}

## Network

resource "azurerm_virtual_network" "vnet" {
  count = var.create_network ? 1 : 0

  name                = "${var.name_prefix}-vnet"
  location            = var.location
  resource_group_name = local.resource_group_name
  address_space       = var.vnet_address_space
  tags                = local.tags
}

resource "azurerm_subnet" "mgmt" {
  count = var.create_network ? 1 : 0
  # checkov:skip=CKV2_AZURE_31: the NSG is attached to the NIC, not the subnet -- the
  # appliance owns three interfaces with different postures in one VNet.

  name                            = "${var.name_prefix}-mgmt-subnet"
  resource_group_name             = local.resource_group_name
  virtual_network_name            = azurerm_virtual_network.vnet[0].name
  address_prefixes                = [var.mgmt_subnet_cidr]
  default_outbound_access_enabled = var.default_outbound_access_enabled
}

resource "azurerm_subnet" "wan" {
  count = var.create_network ? 1 : 0
  # checkov:skip=CKV2_AZURE_31: NSG attached to the WAN NIC (IKE/ESP only by default).

  name                            = "${var.name_prefix}-wan-subnet"
  resource_group_name             = local.resource_group_name
  virtual_network_name            = azurerm_virtual_network.vnet[0].name
  address_prefixes                = [var.wan_subnet_cidr]
  default_outbound_access_enabled = var.default_outbound_access_enabled
}

resource "azurerm_subnet" "lan" {
  count = var.create_network ? 1 : 0
  # checkov:skip=CKV2_AZURE_31: the LAN side is the inside interface and is filtered by
  # the appliance itself; an optional lan_nsg_id exists for defense in depth.

  name                            = "${var.name_prefix}-lan-subnet"
  resource_group_name             = local.resource_group_name
  virtual_network_name            = azurerm_virtual_network.vnet[0].name
  address_prefixes                = [var.lan_subnet_cidr]
  default_outbound_access_enabled = var.default_outbound_access_enabled
}

## Security groups

resource "azurerm_network_security_group" "mgmt" {
  count = var.create_mgmt_nsg ? 1 : 0

  name                = "${var.name_prefix}-mgmt-nsg"
  location            = var.location
  resource_group_name = local.resource_group_name
  tags                = local.tags

  security_rule {
    name                       = "AllowMgmtInbound"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_ranges    = var.mgmt_ports
    source_address_prefixes    = var.mgmt_allowed_cidrs
    destination_address_prefix = "*"
  }
}

resource "azurerm_network_security_group" "wan" {
  count = var.create_wan_nsg ? 1 : 0

  name                = "${var.name_prefix}-wan-nsg"
  location            = var.location
  resource_group_name = local.resource_group_name
  tags                = local.tags

  # Test-only escape hatch: opens the WAN NSG for traffic-generator flows.
  dynamic "security_rule" {
    for_each = var.wan_allow_all_inbound ? [1] : []
    content {
      name                       = "AllowAllInbound"
      priority                   = 100
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "*"
      source_port_range          = "*"
      destination_port_range     = "*"
      source_address_prefix      = "*"
      destination_address_prefix = "*"
    }
  }

  dynamic "security_rule" {
    for_each = var.wan_allow_all_inbound ? [] : [1]
    content {
      name                       = "AllowIkeInbound"
      priority                   = 100
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Udp"
      source_port_range          = "*"
      destination_port_ranges    = ["500", "4500"]
      source_address_prefixes    = var.wan_allowed_cidrs
      destination_address_prefix = "*"
    }
  }

  dynamic "security_rule" {
    for_each = var.wan_allow_all_inbound ? [] : [1]
    content {
      name                       = "AllowEspInbound"
      priority                   = 110
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Esp"
      source_port_range          = "*"
      destination_port_range     = "*"
      source_address_prefixes    = var.wan_allowed_cidrs
      destination_address_prefix = "*"
    }
  }
}

## Public IPs

resource "azurerm_public_ip" "mgmt" {
  count = var.create_mgmt_public_ip ? 1 : 0

  name                = "${var.name_prefix}-mgmt-ip"
  location            = var.location
  resource_group_name = local.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  ip_version          = "IPv4"
  zones               = local.zones
  tags                = local.tags
}

resource "azurerm_public_ip" "wan" {
  count = var.create_wan_public_ip ? 1 : 0

  name                = "${var.name_prefix}-wan-ip"
  location            = var.location
  resource_group_name = local.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  ip_version          = "IPv4"
  zones               = local.zones
  tags                = local.tags
}

## NICs -- mgmt is primary (first in network_interface_ids)

resource "azurerm_network_interface" "mgmt" {
  name                           = "${var.name_prefix}-mgmt-nic"
  location                       = var.location
  resource_group_name            = local.resource_group_name
  accelerated_networking_enabled = var.mgmt_accelerated_networking
  ip_forwarding_enabled          = false
  tags                           = local.tags

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = local.mgmt_subnet_id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = var.create_mgmt_public_ip ? azurerm_public_ip.mgmt[0].id : null
    primary                       = true
  }
}

resource "azurerm_network_interface" "wan" {
  name                           = "${var.name_prefix}-wan-nic"
  location                       = var.location
  resource_group_name            = local.resource_group_name
  accelerated_networking_enabled = local.dataplane_accelerated_networking
  ip_forwarding_enabled          = true
  tags                           = local.tags

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = local.wan_subnet_id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = var.create_wan_public_ip ? azurerm_public_ip.wan[0].id : null
    primary                       = true
  }
}

resource "azurerm_network_interface" "lan" {
  name                           = "${var.name_prefix}-lan-nic"
  location                       = var.location
  resource_group_name            = local.resource_group_name
  accelerated_networking_enabled = local.dataplane_accelerated_networking
  ip_forwarding_enabled          = true
  tags                           = local.tags

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = local.lan_subnet_id
    private_ip_address_allocation = "Dynamic"
    primary                       = true
  }
}

# count keys off the inputs, not the resolved id: a created NSG's id is unknown
# until apply, which makes a count derived from it unplannable.
resource "azurerm_network_interface_security_group_association" "mgmt" {
  count = var.create_mgmt_nsg || var.mgmt_nsg_id != null ? 1 : 0

  network_interface_id      = azurerm_network_interface.mgmt.id
  network_security_group_id = local.mgmt_nsg_id
}

resource "azurerm_network_interface_security_group_association" "wan" {
  count = var.create_wan_nsg || var.wan_nsg_id != null ? 1 : 0

  network_interface_id      = azurerm_network_interface.wan.id
  network_security_group_id = local.wan_nsg_id
}

resource "azurerm_network_interface_security_group_association" "lan" {
  count = var.lan_nsg_id == null ? 0 : 1

  network_interface_id      = azurerm_network_interface.lan.id
  network_security_group_id = var.lan_nsg_id
}

## Route table -- steers workload traffic at the appliance (NVA insertion)

resource "azurerm_route_table" "lan" {
  count = var.create_lan_route_table ? 1 : 0

  name                          = local.lan_route_table_name
  location                      = var.location
  resource_group_name           = local.resource_group_name
  bgp_route_propagation_enabled = var.lan_route_bgp_propagation_enabled
  tags                          = local.tags

  lifecycle {
    precondition {
      condition     = length(var.lan_routes) > 0
      error_message = "create_lan_route_table = true requires at least one entry in lan_routes."
    }
  }
}

resource "azurerm_route" "lan" {
  for_each = var.create_lan_route_table ? { for route in var.lan_routes : route.name => route } : {}

  name                = each.key
  resource_group_name = local.resource_group_name
  route_table_name    = azurerm_route_table.lan[0].name
  address_prefix      = each.value.address_prefix
  next_hop_type       = "VirtualAppliance"
  # the appliance's LAN address: the fabric delivers the packet here instead of
  # following its own system routes
  next_hop_in_ip_address = azurerm_network_interface.lan.private_ip_address
}

# Same reason the NSG associations use count: a created subnet's id is unknown at
# plan time, so a for_each over it is unplannable.
resource "azurerm_subnet_route_table_association" "lan" {
  count = var.create_lan_route_table && var.associate_lan_subnet ? 1 : 0

  subnet_id      = local.lan_subnet_id
  route_table_id = azurerm_route_table.lan[0].id
}

resource "azurerm_subnet_route_table_association" "workload" {
  for_each = var.create_lan_route_table ? toset(var.lan_route_table_subnet_ids) : toset([])

  subnet_id      = each.value
  route_table_id = azurerm_route_table.lan[0].id
}

## Marketplace terms (per-subscription, one-time)

resource "azurerm_marketplace_agreement" "eshieldq_gateway" {
  count = var.marketplace_image != null && var.accept_marketplace_terms ? 1 : 0

  publisher = var.marketplace_image.publisher
  offer     = var.marketplace_image.offer
  plan      = var.marketplace_image.sku
}

## VM

resource "azurerm_linux_virtual_machine" "vpn" {
  # checkov:skip=CKV_AZURE_50: extensions are required -- the VM agent carries enrollment
  # and the ApplicationHealthLinux probe is how a load balancer sees appliance health.
  name                = var.vm_name
  computer_name       = var.vm_name
  location            = var.location
  resource_group_name = local.resource_group_name
  size                = var.vm_size
  zone                = var.availability_zone
  tags                = local.vm_tags

  admin_username                  = var.admin_username
  disable_password_authentication = true
  provision_vm_agent              = var.provision_vm_agent
  allow_extension_operations      = true

  admin_ssh_key {
    username   = var.admin_username
    public_key = local.ssh_public_key
  }

  # mgmt first: it is the primary NIC and carries the management address.
  network_interface_ids = [
    azurerm_network_interface.mgmt.id,
    azurerm_network_interface.wan.id,
    azurerm_network_interface.lan.id,
  ]

  secure_boot_enabled = local.secure_boot
  vtpm_enabled        = local.vtpm

  source_image_id = local.source_image_id

  dynamic "source_image_reference" {
    for_each = var.marketplace_image == null ? [] : [var.marketplace_image]
    content {
      publisher = source_image_reference.value.publisher
      offer     = source_image_reference.value.offer
      sku       = source_image_reference.value.sku
      version   = source_image_reference.value.version
    }
  }

  dynamic "plan" {
    for_each = local.needs_plan ? [var.marketplace_image] : []
    content {
      name      = plan.value.sku
      publisher = plan.value.publisher
      product   = plan.value.offer
    }
  }

  os_disk {
    caching                  = "ReadWrite"
    storage_account_type     = var.os_disk_type
    disk_size_gb             = var.os_disk_size_gb
    disk_encryption_set_id   = var.disk_encryption_set_id
    security_encryption_type = local.security_encryption_type
  }

  dynamic "boot_diagnostics" {
    for_each = var.enable_boot_diagnostics ? [1] : []
    content {
      storage_account_uri = var.boot_diagnostics_storage_uri
    }
  }

  dynamic "identity" {
    for_each = var.identity_type == null ? [] : [1]
    content {
      type         = var.identity_type
      identity_ids = var.identity_ids
    }
  }

  lifecycle {
    precondition {
      condition     = length(local.image_sources) == 1
      error_message = "Set exactly one image source: gallery_image_id, managed_image_id or marketplace_image."
    }

    precondition {
      condition     = local.ssh_public_key != null
      error_message = "admin_ssh_public_key is required (or set generate_ssh_key = true for dev/test)."
    }

    precondition {
      condition     = var.create_network || (var.mgmt_subnet_id != null && var.wan_subnet_id != null && var.lan_subnet_id != null)
      error_message = "create_network = false requires mgmt_subnet_id, wan_subnet_id and lan_subnet_id."
    }

    precondition {
      # Secure Boot needs a gallery image; a plain managed image cannot carry the EFI vars.
      condition     = !(local.secure_boot && var.managed_image_id != null)
      error_message = "Secure Boot requires gallery_image_id; a managed_image_id cannot carry the custom EFI database."
    }

    precondition {
      # Standard has no Secure Boot: refuse an explicit request for it rather than drop it.
      condition     = !(local.is_standard && var.secure_boot_enabled == true)
      error_message = "security_type = Standard has no Secure Boot: leave secure_boot_enabled unset or false, or use TrustedLaunch / ConfidentialVM for an image that supports them."
    }

    precondition {
      # A ConfidentialVM has no accelerated networking: refuse an explicit request for it rather than drop it.
      condition     = !(local.is_confidential && (var.dataplane_accelerated_networking == true || var.mgmt_accelerated_networking == true))
      error_message = "security_type = ConfidentialVM has no accelerated networking: leave dataplane_accelerated_networking unset or false, and mgmt_accelerated_networking false."
    }

    precondition {
      # SEV-SNP is only on the AMD DC*as / EC*as families (v5 and later).
      condition     = !local.is_confidential || can(regex("^Standard_(DC|EC)[0-9]+a(d)?s_v[5-9]$", var.vm_size))
      error_message = "ConfidentialVM requires an AMD SEV-SNP size (Standard_DC*as_v5+ / Standard_EC*as_v5+ family)."
    }

    precondition {
      condition     = !local.disk_encrypted || local.is_confidential
      error_message = "os_disk_security_encryption_type = DiskWithVMGuestState requires security_type = ConfidentialVM."
    }

    precondition {
      # Confidential OS disk encryption needs Secure Boot on.
      condition     = !local.disk_encrypted || local.secure_boot
      error_message = "os_disk_security_encryption_type = DiskWithVMGuestState requires Secure Boot on (gallery_image_id or the Marketplace image)."
    }

    precondition {
      # Not available for the production image.
      condition     = !local.disk_encrypted || var.image_variant != "prod"
      error_message = "os_disk_security_encryption_type = DiskWithVMGuestState is not available for the production image in this release (image_variant = prod)."
    }

    precondition {
      # A customer key for a confidential OS disk goes in a different setting, which this
      # module does not expose; disk_encryption_set_id would be refused by Azure.
      condition     = !local.disk_encrypted || var.disk_encryption_set_id == null
      error_message = "os_disk_security_encryption_type = DiskWithVMGuestState does not take disk_encryption_set_id."
    }

    precondition {
      # DC*/EC* sizes offer ConfidentialVM, never TrustedLaunch.
      condition     = !local.is_trusted || !can(regex("^Standard_(DC|EC)", var.vm_size))
      error_message = "Confidential-capable sizes (Standard_DC*/EC*) do not support TrustedLaunch: use security_type = ConfidentialVM."
    }
  }
}

## Health extension (opt-in -- TCP probe, not HTTPS)

resource "azurerm_virtual_machine_extension" "health" {
  count = var.enable_health_extension ? 1 : 0

  name                       = "HealthExtension"
  virtual_machine_id         = azurerm_linux_virtual_machine.vpn.id
  publisher                  = "Microsoft.ManagedServices"
  type                       = "ApplicationHealthLinux"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = false
  tags                       = local.tags

  settings = jsonencode({
    protocol = "tcp"
    port     = var.health_extension_port
  })
}

output "admin_url" {
  description = "Management URL of the appliance."
  value       = var.create_mgmt_public_ip ? "https://${azurerm_public_ip.mgmt[0].ip_address}/" : "https://${azurerm_network_interface.mgmt.private_ip_address}/"
}

output "vm_id" {
  description = "Resource id of the VM."
  value       = azurerm_linux_virtual_machine.vpn.id
}

output "vm_name" {
  description = "Name of the VM."
  value       = azurerm_linux_virtual_machine.vpn.name
}

output "resource_group_name" {
  description = "Resource group holding the deployment."
  value       = local.resource_group_name
}

output "location" {
  description = "Region of the deployment."
  value       = var.location
}

output "vm_size" {
  description = "Size the VM was created with."
  value       = azurerm_linux_virtual_machine.vpn.size
}

output "security_type" {
  description = "Requested security posture."
  value       = var.security_type
}

output "os_disk_security_encryption_type" {
  description = "The OS disk's security encryption type: VMGuestStateOnly or DiskWithVMGuestState for a ConfidentialVM, null otherwise."
  value       = local.security_encryption_type
}

output "image_variant" {
  description = "eShield-Q Gateway build variant this deployment carries."
  value       = var.image_variant
}

output "image_reference" {
  description = "Image the VM booted from (gallery/managed id, or publisher:offer:sku:version)."
  value = local.source_image_id != null ? local.source_image_id : join(":", [
    var.marketplace_image.publisher,
    var.marketplace_image.offer,
    var.marketplace_image.sku,
    var.marketplace_image.version,
  ])
}

output "mgmt_public_ip" {
  description = "Public IP of the management interface."
  value       = var.create_mgmt_public_ip ? azurerm_public_ip.mgmt[0].ip_address : null
}

output "wan_public_ip" {
  description = "Public IP of the WAN interface (the IPsec peer address)."
  value       = var.create_wan_public_ip ? azurerm_public_ip.wan[0].ip_address : null
}

output "mgmt_private_ip" {
  description = "Private IP of the management interface."
  value       = azurerm_network_interface.mgmt.private_ip_address
}

output "wan_private_ip" {
  description = "Private IP of the WAN interface."
  value       = azurerm_network_interface.wan.private_ip_address
}

output "lan_private_ip" {
  description = "Private IP of the LAN interface."
  value       = azurerm_network_interface.lan.private_ip_address
}

output "nic_ids" {
  description = "NIC resource ids in attachment order (mgmt, wan, lan)."
  value = [
    azurerm_network_interface.mgmt.id,
    azurerm_network_interface.wan.id,
    azurerm_network_interface.lan.id,
  ]
}

output "vnet_id" {
  description = "VNet id when the module created it, else null."
  value       = var.create_network ? azurerm_virtual_network.vnet[0].id : null
}

output "subnet_ids" {
  description = "Subnet ids in use, keyed by role."
  value = {
    mgmt = local.mgmt_subnet_id
    wan  = local.wan_subnet_id
    lan  = local.lan_subnet_id
  }
}

output "vnet_name" {
  description = "Name of the VNet the appliance sits in, whether the module created it or a BYO subnet id supplied it. Tooling that places a NIC does so by name, so an id alone is not enough."
  value       = local.vnet_name
}

output "subnet_names" {
  description = "Subnet names in use, keyed by role. Companion to subnet_ids, for tooling that resolves a subnet by name rather than id."
  value       = local.subnet_names
}

output "lan_route_table_id" {
  description = "Route table steering traffic at the appliance's LAN interface, when created. Associate additional workload subnets with it to insert the appliance in front of them."
  value       = var.create_lan_route_table ? azurerm_route_table.lan[0].id : null
}

output "admin_username" {
  description = "Admin user provisioned on the appliance."
  value       = var.admin_username
}

output "ssh_public_key" {
  description = "Public key authorized for admin_username."
  value       = local.ssh_public_key
}

output "ssh_private_key" {
  description = "Generated private key -- ONLY when generate_ssh_key is true (dev/test). Present in state; never use with shared state."
  value       = var.generate_ssh_key ? tls_private_key.ssh[0].private_key_openssh : null
  sensitive   = true
}

output "tags" {
  description = "Tags applied to every resource (includes the optional sk_run_id / sk_expires_at lifecycle tags)."
  value       = local.tags
}

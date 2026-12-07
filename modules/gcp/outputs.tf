output "admin_url" {
  description = "Management URL of the appliance."
  value       = var.create_mgmt_public_ip ? "https://${google_compute_address.mgmt[0].address}/" : "https://${google_compute_instance.vpn.network_interface[0].network_ip}/"
}

output "vm_id" {
  description = "Instance id."
  value       = google_compute_instance.vpn.instance_id
}

output "vm_name" {
  description = "Name of the instance."
  value       = google_compute_instance.vpn.name
}

output "resource_group_name" {
  description = "No GCP equivalent of a resource group; the project is the closest boundary."
  value       = var.project
}

output "location" {
  description = "Zone of the deployment."
  value       = var.zone
}

output "vm_size" {
  description = "Machine type the VM was created with."
  value       = google_compute_instance.vpn.machine_type
}

output "security_type" {
  description = "Requested security posture."
  value       = var.security_type
}

output "image_variant" {
  description = "eShield-Q Gateway build variant this deployment carries."
  value       = var.image_variant
}

output "image_reference" {
  description = "Image the instance booted from."
  value       = local.boot_image
}

output "mgmt_public_ip" {
  description = "External address of the management NIC."
  value       = var.create_mgmt_public_ip ? google_compute_address.mgmt[0].address : null
}

output "wan_public_ip" {
  description = "External address of the WAN NIC (the IPsec peer address)."
  value       = var.create_wan_public_ip ? google_compute_address.wan[0].address : null
}

output "mgmt_private_ip" {
  description = "Internal address of the management NIC."
  value       = google_compute_instance.vpn.network_interface[0].network_ip
}

output "wan_private_ip" {
  description = "Internal address of the WAN NIC."
  value       = google_compute_instance.vpn.network_interface[1].network_ip
}

output "lan_private_ip" {
  description = "Internal address of the LAN NIC."
  value       = google_compute_instance.vpn.network_interface[2].network_ip
}

output "vnet_id" {
  description = "LAN network self-link. GCP has three networks, so there is no single VNet id; the LAN one is what workload routes attach to."
  value       = local.lan_network
}

output "subnet_ids" {
  description = "Subnetwork self-links in use, keyed by role."
  value = {
    mgmt = local.mgmt_subnetwork
    wan  = local.wan_subnetwork
    lan  = local.lan_subnetwork
  }
}

output "vnet_name" {
  description = "Name of the LAN network (the GCP counterpart of vnet_id). Tooling that places a NIC does so by name, so a self-link alone is not enough."
  value       = local.vnet_name
}

output "subnet_names" {
  description = "Subnetwork names in use, keyed by role. Companion to subnet_ids, for tooling that resolves a subnet by name rather than id."
  value       = local.subnet_names
}

output "network_ids" {
  description = "Network self-links, keyed by role. GCP needs one VPC per NIC."
  value = {
    mgmt = local.mgmt_network
    wan  = local.wan_network
    lan  = local.lan_network
  }
}

output "lan_route_table_id" {
  description = "Insertion route(s) steering traffic at the appliance, when created. GCP routes are network-scoped, so this is the route name list rather than a table id -- the field name is kept for cross-cloud parity."
  value       = var.create_lan_route ? join(",", [for r in google_compute_route.lan : r.name]) : null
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
  description = "Labels applied to every labelable resource. Note networks/subnets/routes/firewalls accept no labels on GCP, so those are identified by name prefix instead."
  value       = local.labels
}

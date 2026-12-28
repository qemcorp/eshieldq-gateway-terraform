output "admin_url" {
  description = "Management URL of the appliance."
  value       = var.create_mgmt_public_ip ? "https://${aws_eip.mgmt[0].public_ip}/" : "https://${aws_network_interface.mgmt.private_ip}/"
}

output "vm_id" {
  description = "EC2 instance id."
  value       = aws_instance.vpn.id
}

output "vm_name" {
  description = "Name of the instance."
  value       = var.vm_name
}

output "resource_group_name" {
  description = "No AWS equivalent of a resource group; the VPC is the closest boundary."
  value       = local.vpc_id
}

output "location" {
  description = "Availability zone of the deployment."
  value       = var.availability_zone
}

output "vm_size" {
  description = "Instance type the VM was created with."
  value       = aws_instance.vpn.instance_type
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
  description = "AMI the instance booted from."
  value       = aws_instance.vpn.ami
}

output "mgmt_public_ip" {
  description = "Elastic IP of the management interface."
  value       = var.create_mgmt_public_ip ? aws_eip.mgmt[0].public_ip : null
}

output "wan_public_ip" {
  description = "Elastic IP of the WAN interface (the IPsec peer address)."
  value       = var.create_wan_public_ip ? aws_eip.wan[0].public_ip : null
}

output "mgmt_private_ip" {
  description = "Private IP of the management interface."
  value       = aws_network_interface.mgmt.private_ip
}

output "wan_private_ip" {
  description = "Private IP of the WAN interface."
  value       = aws_network_interface.wan.private_ip
}

output "lan_private_ip" {
  description = "Private IP of the LAN interface."
  value       = aws_network_interface.lan.private_ip
}

output "nic_ids" {
  description = "ENI ids in attachment order (mgmt, wan, lan)."
  value = [
    aws_network_interface.mgmt.id,
    aws_network_interface.wan.id,
    aws_network_interface.lan.id,
  ]
}

output "vnet_id" {
  description = "VPC id. Named vnet_id for cross-cloud parity with the Azure and GCP modules."
  value       = local.vpc_id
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
  description = "Name tag of the VPC the appliance sits in. AWS networks are commonly resolved by tag:Name, so the id alone is not enough. Empty when a BYO VPC carries no Name tag."
  value       = local.vnet_name
}

output "subnet_names" {
  description = "Name tags of the subnets in use, keyed by role. Companion to subnet_ids, for tooling that resolves a subnet by name rather than id. Empty per role when a BYO subnet carries no Name tag."
  value       = local.subnet_names
}

output "security_group_names" {
  description = "Names of the security groups this module created, keyed by role. A traffic generator sharing the appliance's LAN L2 must attach the SAME LAN group, or it is filtered differently from the appliance it is meant to test. Empty per role when the caller supplied its own group ids."
  value       = local.security_group_names
}

output "lan_route_table_id" {
  description = "Route table steering traffic at the appliance's LAN ENI, when created. Associate additional workload subnets with it to insert the appliance in front of them."
  value       = var.create_lan_route_table ? aws_route_table.lan[0].id : null
}

output "admin_username" {
  description = "Admin user provisioned on the appliance."
  value       = var.admin_username
}

output "ssh_key_name" {
  description = "EC2 key pair authorized on the instance."
  value       = local.key_name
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

## eShield-Q Gateway appliance inserted into an EXISTING VPC. This is how enterprises
## actually deploy: the module creates no network, only ENIs and the instance.

terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region
}

module "eshieldq_gateway" {
  source = "../../../modules/aws"

  vm_name           = var.vm_name
  name_prefix       = var.name_prefix
  availability_zone = var.availability_zone

  # a specific build: a private AMI you own
  ami_id        = var.ami_id
  image_variant = var.image_variant

  create_network = false
  mgmt_subnet_id = var.mgmt_subnet_id
  wan_subnet_id  = var.wan_subnet_id
  lan_subnet_id  = var.lan_subnet_id
  # ignored while create_network = false; declared so the recorded input is one
  # this config actually declares (an undeclared TF_VAR_* is silently dropped)
  lan_subnet_cidr = var.lan_subnet_cidr

  instance_type = var.instance_type
  security_type = var.security_type

  key_name             = var.key_name
  admin_ssh_public_key = var.ssh_public_key_file == null ? null : file(var.ssh_public_key_file)

  # required: your administrators' source ranges (no default)
  mgmt_allowed_cidrs    = var.mgmt_allowed_cidrs
  mgmt_allow_any_source = var.mgmt_allow_any_source
  lan_allowed_cidrs     = var.lan_allowed_cidrs
  wan_allow_all_inbound = var.wan_allow_all_inbound

  # Inserts the appliance in the data path. The VPC router forwards on the
  # subnet route table and ignores the guest's next hop, so without this the
  # fabric never delivers forwarded traffic to the appliance at all.
  # In a BYO network the subnets behind the appliance are the customer's, so the
  # route table usually attaches to those rather than to the LAN subnet itself.
  create_lan_route_table     = var.create_lan_route_table
  lan_routes                 = var.lan_routes
  associate_lan_subnet       = var.associate_lan_subnet
  lan_route_table_subnet_ids = var.lan_route_table_subnet_ids

  lock_down_default_security_group = var.lock_down_default_security_group

  tags = var.tags

  run_id     = var.run_id
  owner      = var.owner
  expires_at = var.expires_at
}

output "admin_url" {
  value = module.eshieldq_gateway.admin_url
}

output "vm_name" {
  value = module.eshieldq_gateway.vm_name
}

output "vm_id" {
  value = module.eshieldq_gateway.vm_id
}

output "resource_group_name" {
  value = module.eshieldq_gateway.resource_group_name
}

output "location" {
  value = module.eshieldq_gateway.location
}

output "vm_size" {
  value = module.eshieldq_gateway.vm_size
}

output "security_type" {
  value = module.eshieldq_gateway.security_type
}

output "image_variant" {
  value = module.eshieldq_gateway.image_variant
}

output "image_reference" {
  value = module.eshieldq_gateway.image_reference
}

output "mgmt_public_ip" {
  value = module.eshieldq_gateway.mgmt_public_ip
}

output "wan_public_ip" {
  value = module.eshieldq_gateway.wan_public_ip
}

output "mgmt_private_ip" {
  value = module.eshieldq_gateway.mgmt_private_ip
}

output "wan_private_ip" {
  value = module.eshieldq_gateway.wan_private_ip
}

output "lan_private_ip" {
  value = module.eshieldq_gateway.lan_private_ip
}

output "admin_username" {
  value = module.eshieldq_gateway.admin_username
}

output "tags" {
  value = module.eshieldq_gateway.tags
}

output "vnet_id" {
  value = module.eshieldq_gateway.vnet_id
}

output "subnet_ids" {
  value = module.eshieldq_gateway.subnet_ids
}

output "vnet_name" {
  value = module.eshieldq_gateway.vnet_name
}

output "subnet_names" {
  value = module.eshieldq_gateway.subnet_names
}

output "security_group_names" {
  value = module.eshieldq_gateway.security_group_names
}

output "lan_route_table_id" {
  value = module.eshieldq_gateway.lan_route_table_id
}

## eShield-Q Gateway appliance inserted into an EXISTING VNet. This is how enterprises
## actually deploy: the module creates no network, only NICs and the VM.

terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  subscription_id = var.subscription_id

  features {
    resource_group {
      # Refuse to delete a resource group that still holds resources Terraform
      # does not manage: the backstop against a destroy reaching into a shared
      # group. Provider default, made explicit because it is load-bearing here.
      prevent_deletion_if_contains_resources = true
    }
  }
}

data "azurerm_subnet" "mgmt" {
  name                 = var.mgmt_subnet_name
  virtual_network_name = var.vnet_name
  resource_group_name  = var.network_resource_group_name
}

data "azurerm_subnet" "wan" {
  name                 = var.wan_subnet_name
  virtual_network_name = var.vnet_name
  resource_group_name  = var.network_resource_group_name
}

data "azurerm_subnet" "lan" {
  name                 = var.lan_subnet_name
  virtual_network_name = var.vnet_name
  resource_group_name  = var.network_resource_group_name
}

module "eshieldq_gateway" {
  source = "../../../modules/azure"

  vm_name             = var.vm_name
  name_prefix         = var.name_prefix
  location            = var.location
  resource_group_name = var.resource_group_name

  gallery_image_id = var.gallery_image_id
  image_variant    = var.image_variant
  vm_size          = var.vm_size
  os_disk_size_gb  = var.os_disk_size_gb

  create_network = false
  mgmt_subnet_id = data.azurerm_subnet.mgmt.id
  wan_subnet_id  = data.azurerm_subnet.wan.id
  lan_subnet_id  = data.azurerm_subnet.lan.id
  # ignored while create_network = false, but passed so the value is one this config
  # actually declares -- an undeclared TF_VAR_* is silently dropped
  lan_subnet_cidr = var.lan_subnet_cidr

  security_type         = var.security_type
  create_resource_group = var.create_resource_group
  wan_allow_all_inbound = var.wan_allow_all_inbound

  admin_ssh_public_key  = file(var.ssh_public_key_file)
  mgmt_allowed_cidrs    = var.mgmt_allowed_cidrs
  mgmt_allow_any_source = var.mgmt_allow_any_source
  # In a BYO network the subnets behind the appliance are the customer's, so the
  # route table usually attaches to those rather than to the LAN subnet itself.
  create_lan_route_table     = var.create_lan_route_table
  lan_routes                 = var.lan_routes
  associate_lan_subnet       = var.associate_lan_subnet
  lan_route_table_subnet_ids = var.lan_route_table_subnet_ids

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

output "lan_route_table_id" {
  value = module.eshieldq_gateway.lan_route_table_id
}

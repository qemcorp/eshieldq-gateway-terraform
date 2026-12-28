## eShield-Q Gateway appliance inserted into EXISTING networks. The module creates no
## networking, only the instance and its addresses.
##
## GCP needs three separate VPCs (one per NIC), so BYO here means three existing
## subnetworks. lan_network is also required: GCP routes are network-scoped, so the
## insertion route needs the network, not just the subnet.

terraform {
  required_version = ">= 1.9"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }
}

provider "google" {
  project = var.project
  region  = var.region

  # The provider injects its own `goog-terraform-provisioned = true` label into
  # effective_labels on EVERY labelable resource, which makes it call setLabels on
  # create -- and compute.addresses.setLabels is a SEPARATE IAM permission from
  # compute.addresses.create. A least-privilege service account that can reserve an
  # address then fails with a 403 it cannot act on. Turning the attribution label
  # off removes the setLabels call entirely, so the module deploys under least
  # privilege.
  add_terraform_attribution_label = false
}

module "eshieldq_gateway" {
  source = "../../../modules/gcp"

  vm_name     = var.vm_name
  name_prefix = var.name_prefix
  project     = var.project
  region      = var.region
  zone        = var.zone

  # a specific build published as a project image
  source_image  = var.source_image
  image_variant = var.image_variant

  create_network  = false
  mgmt_subnetwork = var.mgmt_subnetwork
  wan_subnetwork  = var.wan_subnetwork
  lan_subnetwork  = var.lan_subnetwork
  # ignored while create_network = false; declared so the recorded input is one
  # this config actually declares (an undeclared TF_VAR_* is silently dropped)
  lan_subnet_cidr = var.lan_subnet_cidr
  lan_network     = var.lan_network

  machine_type  = var.machine_type
  security_type = var.security_type

  admin_ssh_public_key = file(var.ssh_public_key_file)

  # Required: the appliance enrolls by minting an instance identity token from its
  # ATTACHED service account. With none attached that endpoint 404s and enrollment is
  # impossible, so this is a deployment prerequisite, not a tuning knob. Role-less and
  # unscoped by design (see the module variable).
  service_account_email = var.service_account_email


  # required: your administrators' source ranges (no default)
  mgmt_allowed_cidrs    = var.mgmt_allowed_cidrs
  mgmt_allow_any_source = var.mgmt_allow_any_source
  lan_allowed_cidrs     = var.lan_allowed_cidrs
  wan_allow_all_inbound = var.wan_allow_all_inbound

  # Inserts the appliance in the data path. The fabric forwards on the destination
  # prefix and ignores the guest's next hop, so without this the appliance never
  # sees forwarded traffic.
  create_lan_route = var.create_lan_route
  lan_routes       = var.lan_routes

  labels          = var.labels
  label_resources = var.label_resources

  run_id           = var.run_id
  owner            = var.owner
  expires_at_epoch = var.expires_at_epoch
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

output "network_ids" {
  value = module.eshieldq_gateway.network_ids
}

output "lan_route_table_id" {
  value = module.eshieldq_gateway.lan_route_table_id
}

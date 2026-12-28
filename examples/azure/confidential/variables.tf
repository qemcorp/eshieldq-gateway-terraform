variable "subscription_id" {
  description = "Azure subscription to deploy into."
  type        = string
}

variable "vm_name" {
  description = "Name of the appliance VM."
  type        = string
  default     = "eshieldq-gw-conf-1"
}

variable "name_prefix" {
  description = "Prefix for generated resource names."
  type        = string
  default     = "eshieldq-gw-conf-1"
}

variable "location" {
  description = "Azure region offering SEV-SNP confidential sizes."
  type        = string
  default     = "westus"
}

variable "resource_group_name" {
  description = "Existing resource group to deploy into. Must be in a region that supports ConfidentialVM."
  type        = string
}

variable "gallery_image_id" {
  description = "Compute Gallery image VERSION id. The gallery image definition must be ConfidentialVM-capable."
  type        = string
}

variable "image_variant" {
  description = "debug | rel | prod: set it to match the image. It does not select the image; with prod, DiskWithVMGuestState is refused."
  type        = string
  default     = "rel"
}

variable "vm_size" {
  description = "SEV-SNP size (Standard_DC*as_v5 / Standard_EC*as_v5)."
  type        = string
  default     = "Standard_DC8as_v5"
}

variable "os_disk_size_gb" {
  description = "OS disk size in GB. The gateway's encrypted /var takes whatever the disk has beyond the image, so the default leaves it several GB; at least 5."
  type        = number
  default     = 8
}

variable "ssh_public_key_file" {
  description = "Path to the OpenSSH public key authorized for the admin user."
  type        = string
}

variable "mgmt_allowed_cidrs" {
  description = "Required. Source CIDRs allowed to reach management TCP 22/443 -- your administrators' ranges, e.g. [\"203.0.113.4/32\"]. 0.0.0.0/0 or any prefix shorter than /8 is refused unless mgmt_allow_any_source = true."
  type        = list(string)
}

variable "mgmt_allow_any_source" {
  description = "Allow mgmt_allowed_cidrs to admit the whole Internet. TEST ONLY."
  type        = bool
  default     = false
}

variable "boot_diagnostics_storage_uri" {
  description = "Blob endpoint for boot diagnostics; null uses managed storage."
  type        = string
  default     = null
}

variable "tags" {
  description = "Extra tags."
  type        = map(string)
  default     = {}
}

# Optional lifecycle identity, recorded as sk_* tags for your own inventory and
# cleanup tooling; the module does not act on it.
variable "run_id" {
  description = "Optional value (sk_run_id tag) that groups all resources of one deployment, for your own cleanup tooling."
  type        = string
  default     = null
}

variable "owner" {
  description = "Owner tag (sk_owner)."
  type        = string
  default     = null
}

variable "expires_at" {
  description = "RFC3339 time recorded in the sk_expires_at tag/label for your own cleanup tooling (the module does not act on it)."
  type        = string
  default     = null
}

# Data-path insertion. Azure routes on the destination IP and ignores the guest's
# next hop, so a workload's own route is not enough -- without a UDR the fabric
# never delivers forwarded traffic to the appliance.
variable "create_lan_route_table" {
  description = "Create the route table that steers lan_routes at the appliance's LAN interface."
  type        = bool
  default     = false
}

variable "lan_routes" {
  description = "Prefixes to steer at the appliance, e.g. the peer site's LAN behind an IPsec tunnel."
  type = list(object({
    name           = string
    address_prefix = string
  }))
  default = []
}

# Declared rather than hardcoded in the module block so a caller can select the size
# list that matches it; a config that does not accept the input silently gets the
# wrong one. The validation keeps the example's identity: this is the confidential
# example and cannot be used to deploy a non-confidential VM.
variable "security_type" {
  description = "Confidential posture to deploy. ConfidentialVM adds a vTPM and a VMGuestStateOnly OS disk."
  type        = string
  default     = "ConfidentialVM"

  validation {
    condition     = contains(["ConfidentialVM"], var.security_type)
    error_message = "The confidential example deploys ConfidentialVM only; use single-vm for a standard VM."
  }
}

variable "os_disk_security_encryption_type" {
  description = "VMGuestStateOnly (default) or DiskWithVMGuestState, which also has Azure encrypt the OS disk (confidential OS disk encryption; not available for the production image in this release)."
  type        = string
  default     = "VMGuestStateOnly"
}

variable "create_resource_group" {
  description = "Create the resource group. Leave false to deploy into an existing group: destroying a group the module created deletes everything left inside it."
  type        = bool
  default     = false
}

variable "vnet_address_space" {
  description = "Address space of the VNet this example creates."
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

variable "wan_subnet_cidr" {
  description = "WAN (untrusted) subnet."
  type        = string
  default     = "10.0.0.0/24"
}

variable "lan_subnet_cidr" {
  description = "LAN (trusted) subnet."
  type        = string
  default     = "10.0.1.0/24"
}

variable "mgmt_subnet_cidr" {
  description = "Management subnet."
  type        = string
  default     = "10.0.2.0/24"
}

variable "wan_allow_all_inbound" {
  description = "Test-only escape hatch. The peer's public IP is not known until both gateways are applied, so the WAN rule cannot be narrowed to it during validation."
  type        = bool
  default     = false
}

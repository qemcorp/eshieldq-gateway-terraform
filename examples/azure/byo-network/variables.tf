variable "subscription_id" {
  description = "Azure subscription to deploy into."
  type        = string
}

variable "vm_name" {
  description = "Name of the appliance VM."
  type        = string
  default     = "eshieldq-gw-byo-1"
}

variable "name_prefix" {
  description = "Prefix for generated resource names (NICs, NSGs, public IPs)."
  type        = string
  default     = "eshieldq-gw-byo-1"
}

variable "location" {
  description = "Azure region. Must match the existing VNet's region."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group for the appliance's own resources (NICs, NSGs, public IPs, VM)."
  type        = string
}

variable "network_resource_group_name" {
  description = "Resource group holding the existing VNet."
  type        = string
}

variable "vnet_name" {
  description = "Existing VNet to insert the appliance into."
  type        = string
}

variable "mgmt_subnet_name" {
  description = "Existing management subnet name."
  type        = string
}

variable "wan_subnet_name" {
  description = "Existing WAN (untrusted) subnet name."
  type        = string
}

variable "lan_subnet_name" {
  description = "Existing LAN (trusted) subnet name."
  type        = string
}

variable "gallery_image_id" {
  description = "Compute Gallery image VERSION id of the eShield-Q Gateway build to deploy."
  type        = string
}

variable "image_variant" {
  description = "debug | rel | prod -- tagging only."
  type        = string
  default     = "prod"
}

variable "vm_size" {
  description = "VM size (>= 8 vCPU, premium-storage capable)."
  type        = string
  default     = "Standard_D8as_v5"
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

variable "associate_lan_subnet" {
  description = "Also associate the route table with the LAN subnet the appliance sits in."
  type        = bool
  default     = false
}

variable "lan_route_table_subnet_ids" {
  description = "Workload/spoke subnet ids to place behind the appliance. A subnet can hold only one route table."
  type        = list(string)
  default     = []
}

variable "security_type" {
  description = "TrustedLaunch | ConfidentialVM. Both give the gateway the vTPM it seals its encrypted volume to."
  type        = string
  default     = "TrustedLaunch"
}

variable "create_resource_group" {
  description = "Create the resource group. Leave false to deploy into an existing group: destroying a group the module created deletes everything left inside it."
  type        = bool
  default     = false
}

variable "wan_allow_all_inbound" {
  description = "Test-only escape hatch. The peer's public IP is not known until both gateways are applied, so the WAN rule cannot be narrowed to it during validation."
  type        = bool
  default     = false
}

variable "lan_subnet_cidr" {
  description = "CIDR of the EXISTING LAN subnet. The module ignores it (it creates no subnet here); it is declared so that IPsec traffic selectors and peer routes can be derived from the recorded inputs, before an apply has produced an output to read."
  type        = string
  default     = "10.0.1.0/24"
}

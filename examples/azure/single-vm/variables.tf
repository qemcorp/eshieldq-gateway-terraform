variable "subscription_id" {
  description = "Azure subscription to deploy into."
  type        = string
}

variable "vm_name" {
  description = "Name of the appliance VM."
  type        = string
  default     = "eshieldq-gw-1"
}

variable "name_prefix" {
  description = "Prefix for generated resource names."
  type        = string
  default     = "eshieldq-gw-1"
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "westus2"
}

variable "resource_group_name" {
  description = "Existing resource group to deploy into."
  type        = string
}

variable "gallery_image_id" {
  description = "Compute Gallery image VERSION id of the eShield-Q Gateway build to deploy. Set this or marketplace_image."
  type        = string
  default     = null
}

variable "marketplace_image" {
  description = <<-EOT
    The eShield-Q Gateway Azure Marketplace image, instead of gallery_image_id:
    { publisher = "quantumemotionamerica", offer = "eshieldq-gateway", sku = "default-access",
    version = "latest" }. Accept its terms once per subscription first
    (az vm image terms accept --urn <publisher>:<offer>:<sku>:latest) and set
    security_type = "Standard", the only type Azure accepts for this image, and
    image_variant = "prod".
  EOT
  type = object({
    publisher = string
    offer     = string
    sku       = string
    version   = optional(string, "latest")
    plan      = optional(bool, true)
  })
  default = null
}

variable "image_variant" {
  description = "debug | rel | prod -- tagging only."
  type        = string
  default     = "rel"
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

variable "create_resource_group" {
  description = "Create the resource group instead of using an existing one."
  type        = bool
  default     = false
}

variable "security_type" {
  description = "TrustedLaunch | ConfidentialVM | Standard. DC*/EC* sizes require ConfidentialVM; Standard (no Secure Boot, no vTPM) only for a plan published without Trusted Launch support."
  type        = string
  default     = "TrustedLaunch"
}

variable "secure_boot_enabled" {
  description = "Secure Boot. Unset: on, except with security_type = Standard, which has none."
  type        = bool
  default     = null
}

variable "vtpm_enabled" {
  description = "vTPM. Must stay true: the gateway seals the key of its encrypted volume to it."
  type        = bool
  default     = true
}

variable "vnet_address_space" {
  description = "VNet address space."
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

variable "mgmt_subnet_cidr" {
  description = "Management subnet CIDR."
  type        = string
  default     = "10.0.2.0/24"
}

variable "wan_subnet_cidr" {
  description = "WAN subnet CIDR."
  type        = string
  default     = "10.0.0.0/24"
}

variable "lan_subnet_cidr" {
  description = "LAN subnet CIDR."
  type        = string
  default     = "10.0.1.0/24"
}

variable "wan_allow_all_inbound" {
  description = "TEST ONLY: allow all inbound on the WAN NSG, for traffic-generator flows."
  type        = bool
  default     = false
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

variable "mgmt_accelerated_networking" {
  description = "Accelerated networking on the mgmt NIC. Leave it off: on MANA-capable sizes a mixed accelerated-networking setting across NICs can strand the dataplane VFs."
  type        = bool
  default     = false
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

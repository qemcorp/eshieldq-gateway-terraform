variable "project" {
  description = "GCP project id."
  type        = string
}

variable "region" {
  description = "GCP region."
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "Zone for the instance."
  type        = string
  default     = "us-central1-a"
}

variable "vm_name" {
  description = "Name of the eShield-Q Gateway instance (RFC1035: lowercase)."
  type        = string
}

variable "name_prefix" {
  description = "Prefix for generated resource names."
  type        = string
  default     = "eshieldq-gw"
}

variable "source_image" {
  description = "Image self-link or projects/<p>/global/images/<name> of the build to deploy."
  type        = string
}

variable "image_variant" {
  description = "debug | rel | prod (labeling only)."
  type        = string
  default     = "debug"
}

variable "machine_type" {
  description = "GCE machine type (>= 8 vCPU)."
  type        = string
  default     = "n2d-standard-8"
}

variable "security_type" {
  description = "Standard | Sev | SevSnp | Tdx."
  type        = string
  default     = "Standard"
}

variable "ssh_public_key_file" {
  description = "Path to the public key authorized for the admin user."
  type        = string
}

variable "mgmt_allowed_cidrs" {
  description = "Required. Source ranges allowed to reach management TCP 22/443 -- your administrators' ranges, e.g. [\"203.0.113.4/32\"]. 0.0.0.0/0 or any prefix shorter than /8 is refused unless mgmt_allow_any_source = true."
  type        = list(string)
}

variable "mgmt_allow_any_source" {
  description = "Allow mgmt_allowed_cidrs to admit the whole Internet. TEST ONLY."
  type        = bool
  default     = false
}

variable "wan_allow_all_inbound" {
  description = "Open every protocol on the WAN network. TEST ONLY."
  type        = bool
  default     = false
}

# Data-path insertion. GCP routes are network-scoped and match on dest_range with
# next_hop_instance; without one the appliance never receives forwarded traffic.
variable "create_lan_route" {
  description = "Create routes steering lan_routes at the appliance's LAN NIC."
  type        = bool
  default     = false
}

variable "lan_routes" {
  description = "Prefixes to steer at the appliance, e.g. the peer site's LAN."
  type = list(object({
    name           = string
    address_prefix = string
  }))
  default = []
}

variable "labels" {
  description = "Extra labels. GCP label values are [a-z0-9_-] only."
  type        = map(string)
  default     = {}
}

# Optional lifecycle identity, recorded as sk_* labels for your own inventory and cleanup
# tooling; the module does not act on it. expires_at is EPOCH SECONDS here, not RFC3339: a colon
# is not a legal GCP label value.
variable "run_id" {
  description = "Optional value (sk_run_id label) that groups all resources of one deployment, for your own cleanup tooling."
  type        = string
  default     = null
}

variable "owner" {
  description = "Owner label (sk_owner)."
  type        = string
  default     = null
}

variable "expires_at_epoch" {
  description = "Unix epoch seconds recorded in the sk_expires_at tag/label for your own cleanup tooling (the module does not act on it)."
  type        = number
  default     = null
}

variable "mgmt_subnetwork" {
  description = "Existing management subnetwork self-link."
  type        = string
}

variable "wan_subnetwork" {
  description = "Existing WAN subnetwork self-link."
  type        = string
}

variable "lan_subnetwork" {
  description = "Existing LAN subnetwork self-link."
  type        = string
}

variable "lan_network" {
  description = "Existing LAN network self-link. Required for the insertion route (GCP routes are network-scoped)."
  type        = string
}

variable "label_resources" {
  description = "Apply sk_* labels to the instance and addresses. False when the deploying identity lacks compute.*.setLabels (the deployment is then reclaimable only by name prefix)."
  type        = bool
  default     = true
}

variable "lan_allowed_cidrs" {
  description = "Source ranges allowed on the LAN network. Must include every remote prefix the appliance decrypts for: a peer site's LAN arrives from outside this network, and the module's default (the LAN subnet alone) drops it. null = module default."
  type        = list(string)
  default     = null
}

variable "lan_subnet_cidr" {
  description = "CIDR of the EXISTING LAN subnet. The module creates no subnet here, but the value is declared so that peer routing and IPsec traffic selectors can be derived from the inputs before an apply has produced any output."
  type        = string
  default     = "10.0.1.0/24"
}

variable "service_account_email" {
  description = "REQUIRED: a role-less service account in this project. The appliance mints its GCE instance identity token from the attached account to enroll; with none attached the metadata endpoint 404s and the device can never enroll. Create one with no IAM bindings and no scopes -- minting the token needs neither."
  type        = string
}

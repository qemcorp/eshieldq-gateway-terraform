variable "region" {
  description = "AWS region. SEV-SNP is region-limited -- confirm availability for your account before applying."
  type        = string
  default     = "us-east-1"
}

variable "availability_zone" {
  description = "AZ for all three subnets. An ENI cannot cross AZs, so they must match."
  type        = string
  default     = "us-east-1a"
}

variable "vm_name" {
  description = "Name of the eShield-Q Gateway instance."
  type        = string
}

variable "name_prefix" {
  description = "Prefix for generated resource names."
  type        = string
  default     = "eshieldq-gw"
}

variable "ami_id" {
  description = "AMI id of the eShield-Q Gateway build to deploy."
  type        = string
}

variable "image_variant" {
  description = "debug | rel | prod (tagging only)."
  type        = string
  default     = "debug"
}

variable "instance_type" {
  description = "EC2 instance type (>= 8 vCPU, ENA)."
  type        = string
  default     = "c6in.2xlarge"
}

variable "security_type" {
  description = "Standard | SevSnp."
  type        = string
  default     = "Standard"
}

variable "key_name" {
  description = "Existing EC2 key pair to authorize. Leave null to register ssh_public_key_file instead."
  type        = string
  default     = null
}

variable "ssh_public_key_file" {
  description = "Path to a public key to register as a new key pair."
  type        = string
  default     = null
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

variable "wan_allow_all_inbound" {
  description = "Open every port on the WAN ENI. TEST ONLY."
  type        = bool
  default     = false
}

# Data-path insertion. The VPC router forwards on the subnet's route table and
# ignores the guest's next hop, so a workload's own route is not enough.
variable "create_lan_route_table" {
  description = "Create the route table that steers lan_routes at the appliance's LAN ENI."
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

variable "lock_down_default_security_group" {
  description = "Strip every rule from the default security group of the VPC the module creates. Set false only if your identity may not manage default security groups."
  type        = bool
  default     = true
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

variable "mgmt_subnet_id" {
  description = "Existing management subnet id."
  type        = string
}

variable "wan_subnet_id" {
  description = "Existing WAN subnet id."
  type        = string
}

variable "lan_subnet_id" {
  description = "Existing LAN subnet id."
  type        = string
}

variable "associate_lan_subnet" {
  description = "Also associate the route table with the LAN subnet the appliance sits in."
  type        = bool
  default     = false
}

variable "lan_route_table_subnet_ids" {
  description = "Workload subnet ids to place behind the appliance. A subnet can hold only one route table."
  type        = list(string)
  default     = []
}

variable "lan_allowed_cidrs" {
  description = "Source CIDRs allowed to reach the LAN ENI. Must include every remote prefix the appliance decrypts for: a peer site's LAN arrives from OUTSIDE this VPC, and the module's default (the VPC alone) drops it inbound. null = module default."
  type        = list(string)
  default     = null
}

variable "lan_subnet_cidr" {
  description = "CIDR of the EXISTING LAN subnet. The module creates no subnet here, but the value is declared so that peer routing and IPsec traffic selectors can be derived from the inputs before an apply has produced any output."
  type        = string
  default     = "10.0.1.0/24"
}

## Identity / placement

variable "vm_name" {
  description = "Name of the eShield-Q Gateway instance. Also the Name tag, which is how the instance is looked up."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{0,63}$", var.vm_name))
    error_message = "vm_name must be 1-64 chars, alphanumeric or '-', and start alphanumeric."
  }

  validation {
    # "sk-test" is a reserved prefix; a deployment using it can be adopted by
    # deployment using that prefix would be adopted (and terminated) by it.
    condition     = !can(regex("sk-test", var.vm_name))
    error_message = "vm_name must not contain 'sk-test': that prefix is reserved for automated test tooling."
  }
}

variable "name_prefix" {
  description = "Prefix for every generated resource name (VPC, subnets, ENIs, security groups)."
  type        = string
  default     = "eshieldq-gw"
}

variable "availability_zone" {
  description = "AZ for the subnets and the instance. All three subnets must share one AZ -- an ENI cannot cross AZs."
  type        = string
}

## Image source -- exactly one of the three must be set

variable "ami_id" {
  description = "AMI id to launch (a specific AMI you own). Mutually exclusive with the other two."
  type        = string
  default     = null
}

variable "ami_name_filter" {
  description = "Name filter for an AMI lookup, e.g. \"eshieldq-gateway-*\". Newest match wins. Requires ami_owners."
  type        = string
  default     = null
}

variable "ami_owners" {
  description = "Account ids (or \"self\") to trust for ami_name_filter. Never leave this open: an AMI name is not unique across accounts."
  type        = list(string)
  default     = ["self"]
}

variable "marketplace_product_code" {
  description = "Marketplace product code (production path). Mutually exclusive with ami_id / ami_name_filter."
  type        = string
  default     = null
}

variable "image_variant" {
  description = "Which eShield-Q Gateway build this deployment carries: debug | rel | prod (use prod for the production image). Tagging only -- it does not select the image."
  type        = string
  default     = "prod"

  validation {
    condition     = contains(["debug", "rel", "prod"], var.image_variant)
    error_message = "image_variant must be one of: debug, rel, prod."
  }
}

## Compute / security posture

variable "instance_type" {
  description = "EC2 instance type. eShield-Q Gateway needs >= 8 vCPUs and ENA. SevSnp requires an AMD EPYC type (c6a/m6a/r6a)."
  type        = string
  default     = "c6in.2xlarge"
}

variable "security_type" {
  description = "Standard | SevSnp. AWS has no Trusted-Launch equivalent; SevSnp is AMD SEV-SNP memory encryption (CpuOptions.AmdSevSnp) and is region- and family-limited."
  type        = string
  default     = "Standard"

  validation {
    condition     = contains(["Standard", "SevSnp"], var.security_type)
    error_message = "security_type must be one of: Standard, SevSnp."
  }
}

variable "cpu_core_count" {
  description = "Pin the core count with ThreadsPerCore=1 (vCPUs == cores, SMT off) for deterministic sizing. null = instance-type default."
  type        = number
  default     = null
}

variable "root_volume_size_gb" {
  description = "Root volume size. null inherits the AMI's snapshot size; a value below it fails the launch."
  type        = number
  default     = null
}

variable "root_volume_type" {
  description = "Root EBS volume type. gp3 is the current general-purpose default."
  type        = string
  default     = "gp3"
}

variable "root_volume_encrypted" {
  description = "Encrypt the root volume at rest."
  type        = bool
  default     = true
}

variable "kms_key_id" {
  description = "Customer-managed KMS key for the root volume. null = the account's EBS default key."
  type        = string
  default     = null
}

## Access

variable "admin_username" {
  # This default must track the account the appliance image's cloud-init actually
  # creates: a name the image does not create binds the key to a user that does
  # not exist. Override it when deploying an image whose default user differs.
  description = "Admin user the appliance provisions. Diagnostics/outputs only -- the AMI's cloud-init owns the actual account."
  type        = string
  default     = "ssh_admin"
}

variable "key_name" {
  description = "Existing EC2 key pair name to authorize. Mutually exclusive with generate_ssh_key."
  type        = string
  default     = null
}

variable "admin_ssh_public_key" {
  description = "Public key to register as a new EC2 key pair. Mutually exclusive with key_name/generate_ssh_key."
  type        = string
  default     = null
}

variable "generate_ssh_key" {
  description = "Generate a keypair in Terraform (dev/test ONLY -- the private key lands in state)."
  type        = bool
  default     = false
}

## Networking -- created, or BYO

variable "create_network" {
  description = "Create the VPC, three subnets, internet gateway and route tables. False = BYO subnets."
  type        = bool
  default     = true
}

variable "lock_down_default_security_group" {
  description = <<-EOT
    Strip every rule from the default security group AWS creates in the VPC this module
    builds (it otherwise allows all traffic between its members). Leave true unless the
    identity running Terraform is not permitted to manage default security groups; the
    gateway itself never uses that group. Ignored when create_network = false.
  EOT
  type        = bool
  default     = true
}

variable "vpc_cidr" {
  description = "CIDR of the created VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "wan_subnet_cidr" {
  description = "WAN (untrusted / internet-facing) subnet CIDR."
  type        = string
  default     = "10.0.0.0/24"
}

variable "associate_wan_public_route_table" {
  description = "Associate the module-created WAN subnet with the shared public route table. Set to false when the caller supplies its own WAN route table association."
  type        = bool
  default     = true
}

variable "lan_subnet_cidr" {
  description = "LAN (trusted / inside) subnet CIDR. This is the IPsec traffic selector for site-to-site."
  type        = string
  default     = "10.0.1.0/24"
}

variable "mgmt_subnet_cidr" {
  description = "Management subnet CIDR."
  type        = string
  default     = "10.0.2.0/24"
}

variable "mgmt_subnet_id" {
  description = "Existing management subnet id (BYO network)."
  type        = string
  default     = null
}

variable "wan_subnet_id" {
  description = "Existing WAN subnet id (BYO network)."
  type        = string
  default     = null
}

variable "lan_subnet_id" {
  description = "Existing LAN subnet id (BYO network)."
  type        = string
  default     = null
}

## Public addressing

variable "create_mgmt_public_ip" {
  description = "Allocate an Elastic IP on the management ENI."
  type        = bool
  default     = true
}

variable "create_wan_public_ip" {
  description = "Allocate an Elastic IP on the WAN ENI (the IPsec peer address)."
  type        = bool
  default     = true
}

## Security groups

variable "mgmt_allowed_cidrs" {
  description = "Required. Source IPv4 CIDRs allowed to reach management TCP 22/443 -- your administrators' ranges, e.g. [\"203.0.113.4/32\"]. A range that admits the whole Internet (0.0.0.0/0, ::/0, or any prefix shorter than /8) is refused unless mgmt_allow_any_source = true. Not applied when mgmt_security_group_ids supplies the group; that group must enforce the same range."
  type        = list(string)
  # No default: a management plane reachable from a range nobody chose is the defect
  # this input exists to prevent.

  validation {
    condition     = length(var.mgmt_allowed_cidrs) > 0
    error_message = "mgmt_allowed_cidrs must list at least one CIDR."
  }

  validation {
    # IPv4 only: the security group rule takes cidr_blocks, which AWS refuses for IPv6.
    condition     = alltrue([for cidr in var.mgmt_allowed_cidrs : can(cidrnetmask(cidr))])
    error_message = "Every mgmt_allowed_cidrs entry must be an IPv4 CIDR, e.g. 203.0.113.4/32 (a bare address needs /32)."
  }

  validation {
    # One rule for both families: no single entry may be wider than a /8. The list is
    # not summed, so this refuses the world range and its obvious equivalents
    # (::/0, x/0, two /1 halves), not a caller who deliberately lists every /8.
    condition = var.mgmt_allow_any_source || alltrue([
      for cidr in var.mgmt_allowed_cidrs : try(tonumber(split("/", cidr)[1]) >= 8, false)
    ])
    error_message = "mgmt_allowed_cidrs admits the whole Internet (0.0.0.0/0, ::/0 or a prefix shorter than /8). List your administrators' ranges, or set mgmt_allow_any_source = true for a short-lived test deployment."
  }
}

variable "mgmt_allow_any_source" {
  description = "Allow mgmt_allowed_cidrs to admit the whole Internet (0.0.0.0/0, ::/0 or any prefix shorter than /8). TEST ONLY -- for a short-lived deployment driven from a host with no fixed address; never in production."
  type        = bool
  default     = false
}

variable "mgmt_ports" {
  description = "Management TCP ports (SSH, HTTPS admin API/UI)."
  type        = list(number)
  default     = [22, 443]
}

variable "wan_allowed_cidrs" {
  description = "Source CIDRs allowed to reach IKE/ESP on the WAN ENI. Defaults to the Internet: IPsec peers are remote, so the restriction is by protocol, not source."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "wan_allow_all_inbound" {
  description = "Open every port/protocol on the WAN ENI, for throughput testing with a traffic generator. TEST ONLY."
  type        = bool
  default     = false
}

variable "lan_allowed_cidrs" {
  description = "Source CIDRs allowed to reach the LAN ENI. Defaults to the VPC only -- the inside interface should not be reachable from the Internet."
  type        = list(string)
  default     = null
}

variable "mgmt_security_group_ids" {
  description = "Existing security groups for the management ENI instead of the module's. Empty = create one."
  type        = list(string)
  default     = []
}

variable "dataplane_security_group_ids" {
  description = "Existing security groups for the WAN/LAN ENIs instead of the module's. Empty = create them."
  type        = list(string)
  default     = []
}

## Route table -- how the appliance is INSERTED, not just deployed
#
# Same requirement as Azure, different API: the VPC router forwards on the
# destination prefix in the subnet's route table and ignores what the guest thinks
# its next hop is. Without a route pointing at the appliance's LAN ENI, a packet
# addressed to the peer site never reaches the appliance at all.

variable "create_lan_route_table" {
  description = "Create a route table sending lan_routes to the appliance's LAN ENI. Required for the appliance to receive forwarded traffic."
  type        = bool
  default     = false
}

variable "lan_routes" {
  description = "Destination prefixes to steer at the appliance's LAN ENI, e.g. the peer site's LAN behind an IPsec tunnel."
  type = list(object({
    name           = string
    address_prefix = string
  }))
  default = []
}

variable "associate_lan_subnet" {
  description = "Associate the route table with the module's own LAN subnet."
  type        = bool
  default     = true
}

variable "lan_route_table_subnet_ids" {
  description = "Additional subnet ids to associate with the route table -- the workload subnets sitting behind the appliance."
  type        = list(string)
  default     = []
}

## Operations

variable "iam_instance_profile" {
  description = "IAM instance profile to attach (enrollment, license broker, log export). null = none."
  type        = string
  default     = null
}

variable "detailed_monitoring" {
  description = "EC2 detailed (1-minute) CloudWatch monitoring."
  type        = bool
  default     = false
}

variable "user_data" {
  description = "cloud-init user data. The appliance does NOT need it to boot; day-0 config injection is not wired yet."
  type        = string
  default     = null
}

## Tagging

variable "tags" {
  description = "Extra tags merged into every resource."
  type        = map(string)
  default     = {}
}

variable "run_id" {
  description = "Optional lifecycle tag (sk_run_id) that groups every resource of one deployment, for your own inventory and cleanup tooling."
  type        = string
  default     = null
}

variable "owner" {
  description = "Owner tag (sk_owner)."
  type        = string
  default     = null
}

variable "expires_at" {
  description = "Optional RFC3339 time recorded in the sk_expires_at tag, for your own cleanup tooling (the module does not act on it)."
  type        = string
  default     = null
}

variable "module_version" {
  description = "Overrides the version reported in the sk_module_version tag. Unset, the module reports terraform/VERSION."
  type        = string
  default     = null

  # A hand-passed version still has to survive the GCP label transform, which is
  # the tightest of the three CSPs: [a-z0-9_-]{1,63} after lower/replace.
  validation {
    condition     = var.module_version == null || can(regex("^[A-Za-z0-9._+-]{1,63}$", var.module_version))
    error_message = "module_version must be 1-63 chars of [A-Za-z0-9._+-]; it is transformed into a cloud label."
  }
}

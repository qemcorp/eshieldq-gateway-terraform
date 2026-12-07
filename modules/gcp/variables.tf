## Identity / placement

variable "vm_name" {
  description = "Name of the eShield-Q Gateway instance. Also the guest hostname."
  type        = string

  validation {
    # GCE names: lowercase, start with a letter, RFC1035.
    condition     = can(regex("^[a-z][a-z0-9-]{0,61}[a-z0-9]$", var.vm_name))
    error_message = "vm_name must be RFC1035: lowercase letters/digits/'-', starting with a letter."
  }

  validation {
    # "sk-test" is a reserved prefix; a deployment using it can be adopted by
    # deployment using that prefix would be adopted (and deleted) by it.
    condition     = !can(regex("sk-test", var.vm_name))
    error_message = "vm_name must not contain 'sk-test': that prefix is reserved for automated test tooling."
  }
}

variable "name_prefix" {
  description = "Prefix for every generated resource name (networks, subnets, firewall rules, addresses)."
  type        = string
  default     = "eshieldq-gw"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,40}$", var.name_prefix))
    error_message = "name_prefix must be RFC1035-safe: lowercase letters/digits/'-', starting with a letter."
  }
}

variable "project" {
  description = "GCP project id."
  type        = string
}

variable "region" {
  description = "GCP region for the subnetworks and addresses."
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "Zone for the instance, e.g. us-central1-a."
  type        = string
}

## Image source

variable "source_image" {
  description = "Image self-link or projects/<p>/global/images/<name> for a specific build (pins an exact build). Mutually exclusive with source_image_family."
  type        = string
  default     = null
}

variable "source_image_family" {
  description = "Image family to take the newest image from (production path). Mutually exclusive with source_image."
  type        = string
  default     = null
}

variable "source_image_project" {
  description = "Project holding source_image_family. Defaults to this deployment's project."
  type        = string
  default     = null
}

variable "image_variant" {
  description = "Which eShield-Q Gateway build this deployment carries: debug | rel | prod (use prod for the production image). Labeling only."
  type        = string
  default     = "prod"

  validation {
    condition     = contains(["debug", "rel", "prod"], var.image_variant)
    error_message = "image_variant must be one of: debug, rel, prod."
  }
}

## Compute / security posture

variable "machine_type" {
  description = "GCE machine type. eShield-Q Gateway needs >= 8 vCPUs. Confidential requires an AMD family (n2d/c3d)."
  type        = string
  default     = "n2d-standard-8"
}

variable "security_type" {
  description = "Standard | Sev | SevSnp | Tdx. Confidential types force on_host_maintenance = TERMINATE (live migration is not supported)."
  type        = string
  default     = "Standard"

  validation {
    condition     = contains(["Standard", "Sev", "SevSnp", "Tdx"], var.security_type)
    error_message = "security_type must be one of: Standard, Sev, SevSnp, Tdx."
  }
}

variable "secure_boot_enabled" {
  description = "Shielded-VM Secure Boot. On by default: the image's UEFI db carries the CA the gateway's shim is signed through."
  type        = bool
  default     = true
}

variable "vtpm_enabled" {
  description = "Shielded-VM vTPM. Must stay true: the gateway seals the key of its encrypted volume to the vTPM."
  type        = bool
  default     = true

  validation {
    condition     = var.vtpm_enabled == true
    error_message = "vtpm_enabled must be true: without a vTPM the key of the gateway's encrypted volume is kept on the VM's own disk."
  }
}

variable "integrity_monitoring_enabled" {
  description = "Shielded-VM integrity monitoring. Requires vTPM."
  type        = bool
  default     = true
}

variable "boot_disk_size_gb" {
  description = "Boot disk size. null inherits the image; a value below the image's fails the create."
  type        = number
  default     = null
}

variable "boot_disk_type" {
  description = "Boot disk type. pd-ssd for the data-plane build."
  type        = string
  default     = "pd-ssd"
}

variable "disk_encryption_key" {
  description = "Customer-managed KMS key self-link for the boot disk. null = Google-managed."
  type        = string
  default     = null
}

## Access

variable "admin_username" {
  # This default must track the account the appliance image's cloud-init actually
  # creates: a name the image does not create binds the key to a user that does
  # not exist. Override it when deploying an image whose default user differs.
  description = "Admin user the appliance provisions; also the user the SSH key is bound to in metadata."
  type        = string
  default     = "ssh_admin"
}

variable "admin_ssh_public_key" {
  description = "Public key authorized for admin_username (instance sshKeys metadata)."
  type        = string
  default     = null
}

variable "generate_ssh_key" {
  description = "Generate a keypair in Terraform (dev/test ONLY -- the private key lands in state)."
  type        = bool
  default     = false
}

variable "block_project_ssh_keys" {
  description = "Ignore project-wide SSH keys on this instance. Kept true: a project-level key is an unaudited path onto an appliance."
  type        = bool
  default     = true
}

## Networking -- created, or BYO
#
# GCP needs THREE networks, not one: a GCE instance cannot attach two NICs to the
# same VPC, so mgmt/wan/lan are separate VPCs with one subnetwork each. This is the
# structural difference from the Azure/AWS modules, where all three subnets share
# one VNet/VPC.

variable "create_network" {
  description = "Create the three VPC networks, their subnetworks and firewall rules. False = BYO."
  type        = bool
  default     = true
}

variable "wan_subnet_cidr" {
  description = "WAN (untrusted) subnetwork CIDR."
  type        = string
  default     = "10.0.0.0/24"
}

variable "lan_subnet_cidr" {
  description = "LAN (trusted / inside) subnetwork CIDR. The IPsec traffic selector for site-to-site."
  type        = string
  default     = "10.0.1.0/24"
}

variable "mgmt_subnet_cidr" {
  description = "Management subnetwork CIDR."
  type        = string
  default     = "10.0.2.0/24"
}

variable "mgmt_subnetwork" {
  description = "Existing management subnetwork self-link (BYO network)."
  type        = string
  default     = null
}

variable "wan_subnetwork" {
  description = "Existing WAN subnetwork self-link (BYO network)."
  type        = string
  default     = null
}

variable "lan_subnetwork" {
  description = "Existing LAN subnetwork self-link (BYO network)."
  type        = string
  default     = null
}

variable "lan_network" {
  description = "Existing LAN network self-link (BYO network). Needed for the insertion route, which is network-scoped on GCP."
  type        = string
  default     = null
}

## Public addressing

variable "create_mgmt_public_ip" {
  description = "Reserve a static external address for the management NIC."
  type        = bool
  default     = true
}

variable "create_wan_public_ip" {
  description = "Reserve a static external address for the WAN NIC (the IPsec peer address)."
  type        = bool
  default     = true
}

## Firewall

variable "mgmt_allowed_cidrs" {
  description = "Required. Source ranges allowed to reach management TCP 22/443 -- your administrators' ranges, e.g. [\"203.0.113.4/32\"]. A range that admits the whole Internet (0.0.0.0/0, ::/0, or any prefix shorter than /8) is refused unless mgmt_allow_any_source = true. Not applied when create_network = false (the module creates no firewall); your own firewall must enforce the same range."
  type        = list(string)
  # No default: a management plane reachable from a range nobody chose is the defect
  # this input exists to prevent.

  validation {
    # An empty list makes google_compute_firewall reject the rule, and
    # compact(split(",", "")) silently yields one -- the legacy module's bug.
    condition     = length(var.mgmt_allowed_cidrs) > 0
    error_message = "mgmt_allowed_cidrs must list at least one CIDR; an empty list is not a valid firewall rule."
  }

  validation {
    condition     = alltrue([for cidr in var.mgmt_allowed_cidrs : can(cidrhost(cidr, 0))])
    error_message = "Every mgmt_allowed_cidrs entry must be a CIDR, e.g. 203.0.113.4/32 (a bare address needs /32)."
  }

  # The world-range refusal cannot live here: this module must plan on Terraform
  # 1.5.7, where a validation cannot read mgmt_allow_any_source. It is a precondition
  # on the mgmt firewall and on the instance instead (main.tf, local.mgmt_open_ok).
}

variable "mgmt_allow_any_source" {
  description = "Allow mgmt_allowed_cidrs to admit the whole Internet (0.0.0.0/0, ::/0 or any prefix shorter than /8). TEST ONLY -- for a short-lived deployment driven from a host with no fixed address; never in production."
  type        = bool
  default     = false
}

variable "mgmt_ports" {
  description = "Management TCP ports (SSH, HTTPS admin API/UI)."
  type        = list(string)
  default     = ["22", "443"]
}

variable "wan_allowed_cidrs" {
  description = "Source ranges allowed to reach IKE/ESP on the WAN NIC. Defaults to the Internet: IPsec peers are remote, so the restriction is by protocol, not source."
  type        = list(string)
  default     = ["0.0.0.0/0"]

  validation {
    condition     = length(var.wan_allowed_cidrs) > 0
    error_message = "wan_allowed_cidrs must list at least one CIDR."
  }
}

variable "wan_allow_all_inbound" {
  description = "Open every protocol on the WAN network. For throughput testing with a traffic generator. TEST ONLY."
  type        = bool
  default     = false
}

variable "lan_allowed_cidrs" {
  description = "Source ranges allowed on the LAN network. Defaults to the LAN subnet itself -- the inside interface should not be reachable from the Internet."
  type        = list(string)
  default     = null
}

## Route -- how the appliance is INSERTED, not just deployed
#
# GCP routes are NETWORK-scoped (not subnet-scoped like Azure/AWS) and match on
# dest_range with next_hop_instance. Same requirement as the other two CSPs: the
# fabric forwards on the destination prefix and ignores what the guest believes its
# next hop to be, so without a route the appliance never sees forwarded traffic.

variable "create_lan_route" {
  description = "Create routes sending lan_routes to the appliance's LAN NIC. Required for the appliance to receive forwarded traffic."
  type        = bool
  default     = false
}

variable "lan_routes" {
  description = "Destination prefixes to steer at the appliance, e.g. the peer site's LAN behind an IPsec tunnel."
  type = list(object({
    name           = string
    address_prefix = string
  }))
  default = []
}

variable "lan_route_priority" {
  description = "Route priority. Lower wins; the default 1000 loses to a more specific subnet route, which is usually what you want."
  type        = number
  default     = 1000
}

variable "lan_route_tags" {
  description = "Instance tags the routes apply to. Empty = every instance in the LAN network."
  type        = list(string)
  default     = []
}

## Operations

variable "service_account_email" {
  description = <<-EOT
    REQUIRED. Service account attached to the appliance, in THIS project.

    The appliance mints a GCE instance identity token from
    `.../service-accounts/default/identity` to enroll with the License Authority. With no
    service account attached that endpoint returns 404 and the device can never enroll --
    so this is a deployment requirement, the GCE analog of Azure's managed identity.

    Attach a DEDICATED, ROLE-LESS account: no IAM role bindings and no scopes. Minting an
    identity token needs neither, so such an account can prove the instance's identity
    and do nothing else.

    Deliberately not defaulted: an account from another project needs a separate
    cross-project `actAs` grant, so a baked-in default would silently break every
    customer deployment.
  EOT
  type        = string

  validation {
    condition     = can(regex("^[^@]+@[^@]+\\.iam\\.gserviceaccount\\.com$", var.service_account_email))
    error_message = "service_account_email must be a service-account address in this project (x@<project>.iam.gserviceaccount.com); the appliance cannot enroll without one."
  }
}

variable "service_account_scopes" {
  description = <<-EOT
    OAuth scopes for the attached account. Empty is correct and is the default: the
    instance identity token needs no scopes, so granting any only widens what a
    compromised appliance could reach. Prefer IAM roles on a dedicated account if the
    deployment genuinely needs API access (log export, etc.).
  EOT
  type        = list(string)
  default     = []
}

variable "enable_gvnic" {
  description = "Use gVNIC instead of virtio. A functional requirement for data-plane throughput, not a tuning knob."
  type        = bool
  default     = true
}

variable "metadata" {
  description = "Extra instance metadata merged in."
  type        = map(string)
  default     = {}
}

variable "deletion_protection" {
  description = "Refuse to delete the instance. Leave false for test deployments or destroy cannot clean up."
  type        = bool
  default     = false
}

## Labeling
#
# GCP labels are NOT Azure/AWS tags: values must match [a-z0-9_-]{0,63}, so an
# RFC3339 timestamp (colons, '+') is INVALID. expires_at is therefore stored as
# epoch seconds. Worse, google_compute_network /
# subnetwork / route / firewall accept no labels at all, so only the instance,
# disk and addresses carry the lifecycle labels -- name-prefixing is what makes
# the rest reclaimable.

variable "labels" {
  description = "Extra labels merged into every labelable resource."
  type        = map(string)
  default     = {}
}

variable "label_resources" {
  description = <<-EOT
    Apply the sk_* labels to the instance and reserved addresses.

    ON by default, because labels let you find a deployment by label rather than by
    guessing at names.

    The cost is IAM: GCP gates setLabels behind a permission that is SEPARATE from
    create, PER RESOURCE TYPE -- compute.instances.setLabels,
    compute.addresses.setLabels, compute.disks.setLabels. A service account that can
    create a VM but not label it fails the whole create with a 403. Grant the three
    permissions to the deploying identity's role (roles/compute.instanceAdmin.v1
    covers instances + disks, roles/compute.networkAdmin covers addresses).

    Note google_compute_* resources also carry a provider-injected
    goog-terraform-provisioned label, which triggers setLabels even when this is
    false; the examples set add_terraform_attribution_label = false to suppress it.

    Set false where the deploying identity lacks those permissions. The deployment
    then has NO label-based handle at all and must be reclaimed by name prefix:
      gcloud compute instances list --project <p> --filter="name~^<prefix>"
  EOT
  type        = bool
  default     = true
}

variable "run_id" {
  description = "Optional lifecycle label (sk_run_id) that groups every resource of one deployment, for your own inventory and cleanup tooling. Must be label-safe: lowercase alphanumeric, '-' or '_'."
  type        = string
  default     = null

  validation {
    condition     = var.run_id == null || can(regex("^[a-z0-9_-]{1,63}$", coalesce(var.run_id, "x")))
    error_message = "run_id must be a valid GCP label value: lowercase letters, digits, '-' or '_', max 63 chars."
  }
}

variable "owner" {
  description = "Optional owner label (sk_owner), for your own inventory. Label-safe characters only."
  type        = string
  default     = null

  validation {
    condition     = var.owner == null || can(regex("^[a-z0-9_-]{1,63}$", coalesce(var.owner, "x")))
    error_message = "owner must be a valid GCP label value: lowercase letters, digits, '-' or '_', max 63 chars."
  }
}

variable "expires_at_epoch" {
  description = "Optional Unix epoch SECONDS recorded in the sk_expires_at label, for your own cleanup tooling (the module does not act on it). Not RFC3339: a colon is not a legal GCP label value."
  type        = number
  default     = null
}

variable "module_version" {
  description = "Overrides the version reported in the sk_module_version label. Unset, the module reports terraform/VERSION."
  type        = string
  default     = null

  # A hand-passed version still has to survive the GCP label transform, which is
  # the tightest of the three CSPs: [a-z0-9_-]{1,63} after lower/replace.
  validation {
    condition     = var.module_version == null || can(regex("^[A-Za-z0-9._+-]{1,63}$", var.module_version))
    error_message = "module_version must be 1-63 chars of [A-Za-z0-9._+-]; it is transformed into a cloud label."
  }
}

## Identity / placement

variable "vm_name" {
  description = "Name of the eShield-Q Gateway VM. Also the guest computer name (hostname)."
  type        = string

  validation {
    # Azure Linux computer_name limit is 64; hostname charset only.
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{0,63}$", var.vm_name))
    error_message = "vm_name must be 1-64 chars, alphanumeric or '-', and start alphanumeric."
  }

  validation {
    # "sk-test" is a reserved prefix; a deployment using it can be adopted by
    # deployment using that prefix would be adopted (and deleted) by it.
    condition     = !can(regex("sk-test", var.vm_name))
    error_message = "vm_name must not contain 'sk-test': that prefix is reserved for automated test tooling."
  }
}

variable "name_prefix" {
  description = "Prefix for every generated resource name (VNet, subnets, NICs, NSGs, public IPs)."
  type        = string
  default     = "eshieldq-gw"
}

variable "location" {
  description = "Azure region. Must support the requested security_type (ConfidentialVM is region-limited)."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group to deploy into. Created when create_resource_group is true, otherwise must exist."
  type        = string
}

variable "create_resource_group" {
  description = "Create the resource group. False = use an existing one (BYO)."
  type        = bool
  default     = false
}

variable "availability_zone" {
  description = "Availability zone ('1'|'2'|'3') for the VM and its public IPs. null = no zone (required for regions without zones, e.g. westus)."
  type        = string
  default     = null

  validation {
    condition     = var.availability_zone == null || contains(["1", "2", "3"], coalesce(var.availability_zone, "1"))
    error_message = "availability_zone must be null, \"1\", \"2\" or \"3\"."
  }
}

## Image source -- exactly one of the three must be set

variable "gallery_image_id" {
  description = "Compute Gallery image VERSION id (a specific build). Mutually exclusive with managed_image_id and marketplace_image."
  type        = string
  default     = null
}

variable "managed_image_id" {
  description = "Managed image id. Mutually exclusive with gallery_image_id and marketplace_image. Note: Secure Boot/vTPM need a gallery image."
  type        = string
  default     = null
}

variable "marketplace_image" {
  description = <<-EOT
    Marketplace image reference (production path). Mutually exclusive with the image-id
    inputs. eShield-Q Gateway: publisher "quantumemotionamerica", offer "eshieldq-gateway",
    sku (plan id) "default-access". Set security_type = "Standard" with it: Azure refuses this
    image as TrustedLaunch or ConfidentialVM. `plan` adds the purchase-plan block Azure requires
    for a plan-bearing offer; set it false only for a third-party image that has no plan.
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

variable "accept_marketplace_terms" {
  description = "Create the marketplace agreement for marketplace_image. Terms are per-subscription and only need accepting once; leave false if already accepted out-of-band."
  type        = bool
  default     = false
}

variable "image_variant" {
  description = "Which eShield-Q Gateway build this deployment carries: debug | rel | prod (use prod for the Marketplace image). It does not select the image; with prod, os_disk_security_encryption_type = DiskWithVMGuestState is refused."
  type        = string
  default     = "prod"

  validation {
    condition     = contains(["debug", "rel", "prod"], var.image_variant)
    error_message = "image_variant must be one of: debug, rel, prod."
  }
}

## Compute / security posture

variable "vm_size" {
  description = "VM size. eShield-Q Gateway requires >= 8 vCPUs and premium-storage capability. ConfidentialVM requires a DC*as_v5/EC*as_v5 (AMD SEV-SNP) size."
  type        = string
  default     = "Standard_D8as_v5"
}

variable "security_type" {
  description = "TrustedLaunch | ConfidentialVM | Standard. TrustedLaunch and ConfidentialVM run with a vTPM and, by secure_boot_enabled, Secure Boot; ConfidentialVM (AMD SEV-SNP) also encrypts memory and adds a VMGuestStateOnly OS disk by default. Standard has neither Secure Boot nor a vTPM: only for an image whose listing does not support TrustedLaunch."
  type        = string
  default     = "TrustedLaunch"

  validation {
    condition     = contains(["TrustedLaunch", "ConfidentialVM", "Standard"], var.security_type)
    error_message = "security_type must be TrustedLaunch, ConfidentialVM or Standard."
  }
}

variable "os_disk_security_encryption_type" {
  description = "ConfidentialVM only. VMGuestStateOnly (default) encrypts the VM guest state; DiskWithVMGuestState also has Azure encrypt the OS disk (confidential OS disk encryption). DiskWithVMGuestState needs Secure Boot on and is not available for the production image in this release."
  type        = string
  default     = "VMGuestStateOnly"

  validation {
    condition     = contains(["VMGuestStateOnly", "DiskWithVMGuestState"], var.os_disk_security_encryption_type)
    error_message = "os_disk_security_encryption_type must be VMGuestStateOnly or DiskWithVMGuestState."
  }
}

variable "secure_boot_enabled" {
  description = "Secure Boot. Unset (null): on for gallery_image_id and marketplace_image, off for managed_image_id (true is refused with it). security_type = Standard has no Secure Boot."
  type        = bool
  default     = null
}

variable "vtpm_enabled" {
  description = "vTPM. Must stay true: the gateway seals the key of its encrypted volume to the vTPM. security_type = Standard has no vTPM and ignores it."
  type        = bool
  default     = true

  validation {
    condition     = var.vtpm_enabled == true
    error_message = "vtpm_enabled must stay true: TrustedLaunch and ConfidentialVM always run with a vTPM. Standard has none whatever this input says, so leave it true there too."
  }
}

variable "os_disk_type" {
  description = "OS disk storage account type. Standard HDD OS disks are being retired, so this defaults to Premium SSD."
  type        = string
  default     = "Premium_LRS"
}

variable "os_disk_size_gb" {
  # Azure sizes an OS disk exactly as the image when nothing is set, and the
  # gateway grows its encrypted /var into whatever the disk has beyond the
  # image. The published image is 4 GiB plus the VHD alignment, so a disk that
  # small leaves /var under its 700 MB supported minimum and first boot hangs.
  # 5 is the smallest disk Azure accepts for that image.
  description = "OS disk size in GB. The gateway's encrypted /var takes whatever the disk has beyond the image, so the default leaves it several GB. Azure refuses a disk smaller than the image."
  type        = number
  default     = 8

  validation {
    condition     = var.os_disk_size_gb >= 5 && floor(var.os_disk_size_gb) == var.os_disk_size_gb
    error_message = "os_disk_size_gb must be a whole number of at least 5: the published image is just over 4 GB, and the disk must also leave /var its 700 MB supported minimum."
  }
}

variable "disk_encryption_set_id" {
  description = "Customer-managed-key disk encryption set id. null = platform-managed keys."
  type        = string
  default     = null
}

## Access

variable "admin_username" {
  # This default must track the account the appliance image's cloud-init actually
  # creates: a name the image does not create binds the key to a user that does
  # not exist. Override it when deploying an image whose default user differs.
  description = "Admin user provisioned by the platform agent. The appliance's own cloud-init default user is ssh_admin."
  type        = string
  default     = "ssh_admin"
}

variable "admin_ssh_public_key" {
  description = "OpenSSH public key for admin_username. Required unless generate_ssh_key is true."
  type        = string
  default     = null
}

variable "generate_ssh_key" {
  description = "DEV/TEST ONLY: generate an SSH keypair in Terraform. The PRIVATE KEY IS STORED IN STATE -- never use with committed or shared state."
  type        = bool
  default     = false
}

## Networking -- created, or BYO

variable "create_network" {
  description = "Create the VNet and the mgmt/wan/lan subnets. False = BYO: supply the three *_subnet_id inputs."
  type        = bool
  default     = true
}

variable "vnet_address_space" {
  description = "VNet address space (create_network only)."
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

variable "wan_subnet_cidr" {
  description = "WAN subnet CIDR (create_network only)."
  type        = string
  default     = "10.0.0.0/24"
}

variable "lan_subnet_cidr" {
  description = "LAN subnet CIDR (create_network only)."
  type        = string
  default     = "10.0.1.0/24"
}

variable "mgmt_subnet_cidr" {
  description = "Management subnet CIDR (create_network only)."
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

variable "default_outbound_access_enabled" {
  description = "Azure implicit outbound access on created subnets. Kept false: the appliance egresses via its own Standard public IPs (implicit access is retired)."
  type        = bool
  default     = false
}

## Route table -- how the appliance is INSERTED, not just deployed
#
# Azure's SDN routes on the destination IP and ignores the guest's next hop, so a
# workload's own route table entry ("via the appliance") is not enough: without a
# UDR the fabric matches the packet against the subnet's effective routes, finds
# no entry for the remote prefix, and sends it to the Internet default. The
# appliance then never sees the traffic at all -- measured as zero IPv4 arriving
# on its LAN interface while ESP counters stayed at zero. Every deployment that
# expects the appliance to forward anything needs this.

variable "create_lan_route_table" {
  description = "Create a route table sending lan_routes to the appliance's LAN interface (VirtualAppliance next hop). Required for the appliance to receive forwarded traffic on Azure."
  type        = bool
  default     = false
}

variable "lan_route_table_name" {
  description = "Name of the created route table. null = <name_prefix>-lan-rt."
  type        = string
  default     = null
}

variable "lan_routes" {
  description = "Prefixes to steer at the appliance's LAN interface, e.g. the peer site's LAN behind an IPsec tunnel. 0.0.0.0/0 is accepted but must never be associated with the management subnet (it would blackhole the management plane)."
  type = list(object({
    name           = string
    address_prefix = string
  }))
  default = []
}

variable "associate_lan_subnet" {
  description = "Associate the route table with the module's own LAN subnet. False when only external workload subnets should follow these routes."
  type        = bool
  default     = true
}

variable "lan_route_table_subnet_ids" {
  description = "Additional subnet ids to associate with the route table -- the workload/spoke subnets sitting behind the appliance. A subnet can hold only one route table."
  type        = list(string)
  default     = []
}

variable "lan_route_bgp_propagation_enabled" {
  description = "Propagate BGP routes learned from a VPN/ExpressRoute gateway into this table. Set false when such a gateway would advertise a more specific route than the appliance and steal the traffic."
  type        = bool
  default     = true
}

## Public IPs

variable "create_mgmt_public_ip" {
  description = "Allocate a static Standard public IP on the management NIC."
  type        = bool
  default     = true
}

variable "create_wan_public_ip" {
  description = "Allocate a static Standard public IP on the WAN NIC (the IPsec peer address)."
  type        = bool
  default     = true
}

## Security groups

variable "mgmt_allowed_cidrs" {
  description = "Required. Source CIDRs allowed to reach management TCP 22/443 -- your administrators' ranges, e.g. [\"203.0.113.4/32\"]. CIDRs only: service tags such as Internet or * are refused. A range that admits the whole Internet (0.0.0.0/0, ::/0, or any prefix shorter than /8) is refused unless mgmt_allow_any_source = true. Not applied when create_mgmt_nsg = false; the NSG you supply must enforce the same range."
  type        = list(string)
  # No default: a management plane reachable from a range nobody chose is the defect
  # this input exists to prevent.

  validation {
    condition     = length(var.mgmt_allowed_cidrs) > 0
    error_message = "mgmt_allowed_cidrs must list at least one CIDR."
  }

  validation {
    # Also refuses Azure service tags: "*", "Internet" and "Any" are the whole
    # Internet under another name, and the rest are not a reviewable source range.
    condition     = alltrue([for cidr in var.mgmt_allowed_cidrs : can(cidrhost(cidr, 0))])
    error_message = "Every mgmt_allowed_cidrs entry must be a CIDR, e.g. 203.0.113.4/32 (a bare address needs /32; service tags are not accepted)."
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
  description = "Management TCP ports to allow from mgmt_allowed_cidrs."
  type        = list(string)
  default     = ["22", "443"]
}

variable "create_mgmt_nsg" {
  description = "Create the management NSG. False = supply mgmt_nsg_id or run with no NSG."
  type        = bool
  default     = true
}

variable "mgmt_nsg_id" {
  description = "Existing NSG to associate with the management NIC (create_mgmt_nsg = false)."
  type        = string
  default     = null
}

variable "create_wan_nsg" {
  description = "Create the WAN NSG (IKE/ESP only by default)."
  type        = bool
  default     = true
}

variable "wan_nsg_id" {
  description = "Existing NSG to associate with the WAN NIC (create_wan_nsg = false)."
  type        = string
  default     = null
}

variable "wan_allowed_cidrs" {
  description = "Source CIDRs allowed to establish IPsec (UDP 500/4500 + ESP) on the WAN NIC. Peers are typically remote, so this defaults to the Internet -- the restriction is by protocol, not source."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "wan_allow_all_inbound" {
  description = "TEST ONLY: allow all inbound on the WAN NSG, for throughput testing with a traffic generator. Never enable in production."
  type        = bool
  default     = false
}

variable "lan_nsg_id" {
  description = "Existing NSG to associate with the LAN NIC. null = no NSG (Azure default rules: intra-VNet allowed, Internet inbound denied)."
  type        = string
  default     = null
}

## NIC tuning

variable "mgmt_accelerated_networking" {
  description = "Accelerated networking on the management NIC. Off by default: management is control-plane only. true is refused for security_type = ConfidentialVM."
  type        = bool
  default     = false
}

variable "dataplane_accelerated_networking" {
  description = "Accelerated networking on the WAN and LAN NICs. Required for VPP data-plane throughput -- treat as functional, not tuning. Unset: on, except off for security_type = ConfidentialVM (true is refused with it)."
  type        = bool
  default     = null
}

## Operations

variable "boot_diagnostics_storage_uri" {
  description = "Blob endpoint for boot diagnostics (e.g. https://<account>.blob.core.windows.net/). null = managed storage. This is the serial-console log used to triage early-boot failures."
  type        = string
  default     = null
}

variable "enable_boot_diagnostics" {
  description = "Enable boot diagnostics."
  type        = bool
  default     = true
}

variable "enable_health_extension" {
  description = "Install the Azure ApplicationHealth extension (TCP probe on 443). OFF by default: it has been an IMA-appraisal blocker on the enforcing image."
  type        = bool
  default     = false
}

variable "health_extension_port" {
  description = "TCP port for the ApplicationHealth probe. Must be a TCP probe -- the mgmt endpoint answers '/' with 401 and an HTTPS probe never goes healthy."
  type        = number
  default     = 443
}

variable "identity_type" {
  description = "Managed identity: SystemAssigned | UserAssigned | SystemAssigned, UserAssigned | null (none)."
  type        = string
  default     = "SystemAssigned"
}

variable "identity_ids" {
  description = "User-assigned identity ids (required when identity_type includes UserAssigned)."
  type        = list(string)
  default     = null
}

variable "provision_vm_agent" {
  description = "Provision the Azure Linux agent (waagent). Required for extensions and for platform-assisted enrollment."
  type        = bool
  default     = true
}

## Tagging

variable "tags" {
  description = "Extra tags merged into every taggable resource."
  type        = map(string)
  default     = {}
}

variable "run_id" {
  description = "Correlates all resources of one deployment/test run (sk_run_id tag), for your own inventory and cleanup tooling."
  type        = string
  default     = null
}

variable "owner" {
  description = "Owner tag (sk_owner)."
  type        = string
  default     = null
}

variable "expires_at" {
  description = "RFC3339 timestamp recorded in the sk_expires_at tag, for your own cleanup tooling (the module does not act on it). null = no TTL."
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

locals {
  # terraform/VERSION via the generated version.tf; var.module_version overrides.
  module_version = coalesce(var.module_version, local.tree_version)
  # Label values are [a-z0-9_-]{0,63}: dots are illegal, and an override could
  # carry '+' or uppercase, so transform rather than assume.
  module_version_label = substr(lower(replace(local.module_version, "/[^a-zA-Z0-9_-]/", "-")), 0, 63)

  confidential_types = {
    Sev    = "SEV"
    SevSnp = "SEV_SNP"
    Tdx    = "TDX"
  }
  is_confidential          = contains(keys(local.confidential_types), var.security_type)
  confidential_instance_ty = try(local.confidential_types[var.security_type], null)

  # Exactly one image source; enforced by an instance precondition.
  image_sources = compact([var.source_image, var.source_image_family])
  boot_image = var.source_image != null ? var.source_image : (
    var.source_image_family == null ? null :
    "projects/${coalesce(var.source_image_project, var.project)}/global/images/family/${var.source_image_family}"
  )

  mgmt_network    = var.create_network ? google_compute_network.mgmt[0].self_link : null
  wan_network     = var.create_network ? google_compute_network.wan[0].self_link : null
  lan_network     = var.create_network ? google_compute_network.lan[0].self_link : var.lan_network
  mgmt_subnetwork = var.create_network ? google_compute_subnetwork.mgmt[0].self_link : var.mgmt_subnetwork
  wan_subnetwork  = var.create_network ? google_compute_subnetwork.wan[0].self_link : var.wan_subnetwork
  lan_subnetwork  = var.create_network ? google_compute_subnetwork.lan[0].self_link : var.lan_subnetwork

  lan_allowed_cidrs = coalesce(var.lan_allowed_cidrs, [var.lan_subnet_cidr])

  # No single management range wider than a /8 (0.0.0.0/0, ::/0, x/0, two /1
  # halves...) unless the caller opted in. The list is not summed. Enforced by
  # preconditions on the mgmt firewall (so a targeted apply of it cannot skip the
  # check) and on the instance (which exists in BYO mode too).
  mgmt_open_ok = var.mgmt_allow_any_source || alltrue([
    for cidr in var.mgmt_allowed_cidrs : try(tonumber(split("/", cidr)[1]) >= 8, false)
  ])

  # Last path element of a self-link, which is also correct when a BYO input was
  # given as a bare name. Subnetwork names are unique per (project, region), so a
  # the name is all a caller needs -- it builds
  # regions/<region>/subnetworks/<name> and never references the network.
  subnet_names = {
    for role, link in {
      mgmt = local.mgmt_subnetwork
      wan  = local.wan_subnetwork
      lan  = local.lan_subnetwork
    } : role => link == null ? "" : element(reverse(split("/", link)), 0)
  }
  # No single VNet on GCP; the LAN network is the one workload routes attach to,
  # matching what vnet_id already reports.
  vnet_name = local.lan_network == null ? "" : element(reverse(split("/", local.lan_network)), 0)

  ssh_public_key = var.generate_ssh_key ? tls_private_key.ssh[0].public_key_openssh : var.admin_ssh_public_key

  nic_type = var.enable_gvnic ? "GVNIC" : "VIRTIO_NET"

  # Label values are [a-z0-9_-]{0,63}; see the note in variables.tf.
  labels = merge(
    # var.labels FIRST: everything after it is module-owned identity, and a
    # caller must not be able to overwrite the provenance the module
    # and its release rely on. merge() lets later keys win, so ordering IS the rule.
    var.labels,
    {
      sk_managed_by     = "terraform"
      sk_module         = "eshieldq_gateway_gcp"
      sk_module_version = local.module_version_label
      sk_image_variant  = var.image_variant
      sk_security_type  = lower(var.security_type)
    },
    var.run_id == null ? {} : { sk_run_id = var.run_id },
    var.owner == null ? {} : { sk_owner = var.owner },
    var.expires_at_epoch == null ? {} : { sk_expires_at = tostring(var.expires_at_epoch) },
  )
}

## SSH key (dev/test only -- private key lands in state)

resource "tls_private_key" "ssh" {
  count = var.generate_ssh_key ? 1 : 0

  algorithm = "RSA"
  rsa_bits  = 4096
}

## Networks -- one VPC per NIC (a GCE instance cannot put two NICs in one VPC)

resource "google_compute_network" "mgmt" {
  count = var.create_network ? 1 : 0
  # checkov:skip=CKV2_GCP_18: google_compute_firewall.mgmt below IS this network's
  # firewall; the check cannot follow the count-indexed reference.

  project                 = var.project
  name                    = "${var.name_prefix}-mgmt-vpc"
  auto_create_subnetworks = false
  description             = "eShield-Q Gateway management plane (run ${coalesce(var.run_id, "unset")})"
}

resource "google_compute_network" "wan" {
  count = var.create_network ? 1 : 0
  # checkov:skip=CKV2_GCP_18: google_compute_firewall.wan below is this network's.

  project                 = var.project
  name                    = "${var.name_prefix}-wan-vpc"
  auto_create_subnetworks = false
  description             = "eShield-Q Gateway WAN / untrusted (run ${coalesce(var.run_id, "unset")})"
}

resource "google_compute_network" "lan" {
  count = var.create_network ? 1 : 0
  # checkov:skip=CKV2_GCP_18: google_compute_firewall.lan below is this network's.

  project                 = var.project
  name                    = "${var.name_prefix}-lan-vpc"
  auto_create_subnetworks = false
  description             = "eShield-Q Gateway LAN / inside (run ${coalesce(var.run_id, "unset")})"
}

resource "google_compute_subnetwork" "mgmt" {
  count = var.create_network ? 1 : 0
  # checkov:skip=CKV_GCP_26: VPC flow logs need a sink and cost per GB; a production
  # hardening item (plan F1), not a default for a test/dev deployment.

  project       = var.project
  name          = "${var.name_prefix}-mgmt-subnet"
  ip_cidr_range = var.mgmt_subnet_cidr
  region        = var.region
  network       = google_compute_network.mgmt[0].self_link
  # reach Google APIs (enrollment, logging) without needing an external address
  private_ip_google_access = true
}

resource "google_compute_subnetwork" "wan" {
  count = var.create_network ? 1 : 0
  # checkov:skip=CKV_GCP_26: VPC flow logs need a sink and cost per GB; a production
  # hardening item (plan F1), not a default for a test/dev deployment.

  project       = var.project
  name          = "${var.name_prefix}-wan-subnet"
  ip_cidr_range = var.wan_subnet_cidr
  region        = var.region
  network       = google_compute_network.wan[0].self_link
  # reach Google APIs (enrollment, logging) without needing an external address
  private_ip_google_access = true
}

resource "google_compute_subnetwork" "lan" {
  count = var.create_network ? 1 : 0
  # checkov:skip=CKV_GCP_26: VPC flow logs need a sink and cost per GB; a production
  # hardening item (plan F1), not a default for a test/dev deployment.

  project       = var.project
  name          = "${var.name_prefix}-lan-subnet"
  ip_cidr_range = var.lan_subnet_cidr
  region        = var.region
  network       = google_compute_network.lan[0].self_link
  # reach Google APIs (enrollment, logging) without needing an external address
  private_ip_google_access = true
}

## Firewall -- network-scoped on GCP, so one rule set per network

resource "google_compute_firewall" "mgmt" {
  count = var.create_network ? 1 : 0

  project     = var.project
  name        = "${var.name_prefix}-mgmt-allow"
  network     = google_compute_network.mgmt[0].name
  description = "management SSH + HTTPS admin"
  direction   = "INGRESS"

  allow {
    protocol = "tcp"
    ports    = var.mgmt_ports
  }

  source_ranges = var.mgmt_allowed_cidrs

  lifecycle {
    precondition {
      condition     = local.mgmt_open_ok
      error_message = "mgmt_allowed_cidrs admits the whole Internet (0.0.0.0/0, ::/0 or a prefix shorter than /8). List your administrators' ranges, or set mgmt_allow_any_source = true for a short-lived test deployment."
    }
  }
}

resource "google_compute_firewall" "wan" {
  count = var.create_network ? 1 : 0

  project     = var.project
  name        = "${var.name_prefix}-wan-allow"
  network     = google_compute_network.wan[0].name
  description = var.wan_allow_all_inbound ? "ALL (test only)" : "IKE + ESP only"
  direction   = "INGRESS"

  # Test-only escape hatch: opens the WAN rule for traffic-generator flows.
  dynamic "allow" {
    for_each = var.wan_allow_all_inbound ? [1] : []
    content {
      protocol = "all"
    }
  }

  dynamic "allow" {
    for_each = var.wan_allow_all_inbound ? [] : [1]
    content {
      protocol = "udp"
      ports    = ["500", "4500"]
    }
  }

  dynamic "allow" {
    for_each = var.wan_allow_all_inbound ? [] : [1]
    content {
      # ESP; GCP takes the IP protocol number
      protocol = "50"
    }
  }

  source_ranges = var.wan_allowed_cidrs
}

resource "google_compute_firewall" "lan" {
  count = var.create_network ? 1 : 0

  project     = var.project
  name        = "${var.name_prefix}-lan-allow"
  network     = google_compute_network.lan[0].name
  description = "inside traffic to be forwarded/encrypted"
  direction   = "INGRESS"

  allow {
    protocol = "all"
  }

  source_ranges = local.lan_allowed_cidrs
}

## External addresses

resource "google_compute_address" "mgmt" {
  count = var.create_mgmt_public_ip ? 1 : 0

  project = var.project
  name    = "${var.name_prefix}-mgmt-ip"
  region  = var.region
  # see label_resources: setLabels is a separate IAM permission from create
  labels = var.label_resources ? local.labels : null
}

resource "google_compute_address" "wan" {
  count = var.create_wan_public_ip ? 1 : 0

  project = var.project
  name    = "${var.name_prefix}-wan-ip"
  region  = var.region
  labels  = var.label_resources ? local.labels : null
}

## Instance -- NIC order is mgmt, WAN, LAN

resource "google_compute_instance" "vpn" {
  # checkov:skip=CKV_GCP_36: the appliance is an NVA -- it MUST forward traffic that is
  # not addressed to it, which is what can_ip_forward grants.
  # checkov:skip=CKV_GCP_40: the WAN address is the IPsec peer address remote gateways
  # dial, and the mgmt address serves the admin API; both are opt-out
  # (create_wan_public_ip / create_mgmt_public_ip).
  project      = var.project
  name         = var.vm_name
  zone         = var.zone
  machine_type = var.machine_type
  # see label_resources: compute.instances.setLabels is a separate IAM permission
  labels = var.label_resources ? local.labels : null

  # the appliance forwards traffic that is not addressed to it
  can_ip_forward      = true
  deletion_protection = var.deletion_protection

  boot_disk {
    kms_key_self_link = var.disk_encryption_key
    # Dies with the instance, so it is never an orphan and needs no label.
    auto_delete = true

    initialize_params {
      image = local.boot_image
      size  = var.boot_disk_size_gb
      type  = var.boot_disk_type
    }
  }

  # mgmt first: it is nic0 and carries the management address. The appliance maps
  # interfaces by this order -- do not reorder.
  network_interface {
    subnetwork = local.mgmt_subnetwork
    nic_type   = local.nic_type

    dynamic "access_config" {
      for_each = var.create_mgmt_public_ip ? [1] : []
      content {
        nat_ip = google_compute_address.mgmt[0].address
      }
    }
  }

  network_interface {
    subnetwork = local.wan_subnetwork
    nic_type   = local.nic_type

    dynamic "access_config" {
      for_each = var.create_wan_public_ip ? [1] : []
      content {
        nat_ip = google_compute_address.wan[0].address
      }
    }
  }

  network_interface {
    subnetwork = local.lan_subnetwork
    nic_type   = local.nic_type
  }

  dynamic "confidential_instance_config" {
    for_each = local.is_confidential ? [1] : []
    content {
      enable_confidential_compute = true
      confidential_instance_type  = local.confidential_instance_ty
    }
  }

  shielded_instance_config {
    enable_secure_boot          = var.secure_boot_enabled
    enable_vtpm                 = var.vtpm_enabled
    enable_integrity_monitoring = var.integrity_monitoring_enabled
  }

  scheduling {
    # Confidential VMs cannot live-migrate, so the host-maintenance policy MUST be
    # TERMINATE or the create is rejected. Harmless for a standard VM, and it keeps
    # the two paths identical.
    on_host_maintenance = "TERMINATE"
    automatic_restart   = true
    preemptible         = false
  }

  metadata = merge(
    local.ssh_public_key == null ? {} : {
      ssh-keys = "${var.admin_username}:${local.ssh_public_key}"
    },
    var.block_project_ssh_keys ? { block-project-ssh-keys = "TRUE" } : {},
    var.metadata,
  )

  # Not a dynamic block: omitting it attaches NO service account, and the appliance then
  # cannot mint the instance identity token it enrolls with (the metadata endpoint 404s).
  service_account {
    email  = var.service_account_email
    scopes = var.service_account_scopes
  }

  lifecycle {
    precondition {
      condition     = length(local.image_sources) == 1
      error_message = "Set exactly one image source: source_image or source_image_family."
    }

    precondition {
      condition     = local.ssh_public_key != null
      error_message = "admin_ssh_public_key is required (or set generate_ssh_key = true for dev/test)."
    }

    precondition {
      condition     = var.create_network || (var.mgmt_subnetwork != null && var.wan_subnetwork != null && var.lan_subnetwork != null)
      error_message = "create_network = false requires mgmt_subnetwork, wan_subnetwork and lan_subnetwork."
    }

    precondition {
      # SEV/SEV-SNP need AMD (n2d, c3d); TDX needs Intel (c3).
      condition     = !local.is_confidential || can(regex("^(n2d|c3d|c3)-", var.machine_type))
      error_message = "Confidential security_type requires an n2d/c3d (AMD SEV) or c3 (Intel TDX) machine type."
    }

    precondition {
      condition     = !var.integrity_monitoring_enabled || var.vtpm_enabled
      error_message = "integrity_monitoring_enabled requires vtpm_enabled."
    }

    precondition {
      # Repeated from the mgmt firewall: with create_network = false there is no
      # firewall, and the input must still be refused rather than silently accepted.
      condition     = local.mgmt_open_ok
      error_message = "mgmt_allowed_cidrs admits the whole Internet (0.0.0.0/0, ::/0 or a prefix shorter than /8). List your administrators' ranges, or set mgmt_allow_any_source = true for a short-lived test deployment."
    }
  }
}

## Route -- steers workload traffic at the appliance (NVA insertion)
#
# Network-scoped, unlike the Azure UDR and the AWS subnet route table, so a
# separate association step does not exist here: the route applies to the whole LAN
# network (optionally narrowed by instance tags).

resource "google_compute_route" "lan" {
  for_each = var.create_lan_route ? { for route in var.lan_routes : route.name => route } : {}

  project     = var.project
  name        = "${var.name_prefix}-${each.key}"
  network     = local.lan_network
  dest_range  = each.value.address_prefix
  priority    = var.lan_route_priority
  description = "steer ${each.value.address_prefix} at the eShield-Q Gateway appliance"

  next_hop_instance = google_compute_instance.vpn.self_link
  tags              = var.lan_route_tags

  lifecycle {
    precondition {
      condition     = local.lan_network != null
      error_message = "create_lan_route = true with create_network = false requires lan_network (GCP routes are network-scoped)."
    }
  }
}

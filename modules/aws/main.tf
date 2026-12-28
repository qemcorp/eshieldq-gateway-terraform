locals {
  # terraform/VERSION via the generated version.tf; var.module_version overrides.
  module_version = coalesce(var.module_version, local.tree_version)

  is_sev_snp = var.security_type == "SevSnp"

  # Exactly one image source; counted here and enforced by an instance precondition.
  image_sources = compact([
    var.ami_id,
    var.ami_name_filter,
    var.marketplace_product_code,
  ])

  ami_id = coalesce(
    var.ami_id,
    try(data.aws_ami.filtered[0].id, null),
    try(data.aws_ami.marketplace[0].id, null),
    "unresolved",
  )

  vpc_id = var.create_network ? aws_vpc.vpc[0].id : data.aws_subnet.mgmt[0].vpc_id

  mgmt_subnet_id = var.create_network ? aws_subnet.mgmt[0].id : var.mgmt_subnet_id
  wan_subnet_id  = var.create_network ? aws_subnet.wan[0].id : var.wan_subnet_id
  lan_subnet_id  = var.create_network ? aws_subnet.lan[0].id : var.lan_subnet_id

  mgmt_sg_ids = length(var.mgmt_security_group_ids) > 0 ? var.mgmt_security_group_ids : [aws_security_group.mgmt[0].id]
  wan_sg_ids  = length(var.dataplane_security_group_ids) > 0 ? var.dataplane_security_group_ids : [aws_security_group.wan[0].id]
  lan_sg_ids  = length(var.dataplane_security_group_ids) > 0 ? var.dataplane_security_group_ids : [aws_security_group.lan[0].id]

  # The inside interface defaults to VPC-local reachability, never the Internet.
  lan_allowed_cidrs = coalesce(var.lan_allowed_cidrs, [var.create_network ? var.vpc_cidr : "10.0.0.0/8"])

  # Names, not ids: AWS networks and subnets are commonly resolved by
  # tag:Name (ex_list_subnets(filters={"tag:Name": ...})), so the ids alone
  # cannot place a traffic generator. A BYO subnet may carry no Name tag at all,
  # hence "" rather than an error -- the consumer asserts with a useful message.
  subnet_names = var.create_network ? {
    mgmt = lookup(aws_subnet.mgmt[0].tags, "Name", "")
    wan  = lookup(aws_subnet.wan[0].tags, "Name", "")
    lan  = lookup(aws_subnet.lan[0].tags, "Name", "")
    } : {
    mgmt = lookup(data.aws_subnet.mgmt[0].tags, "Name", "")
    wan  = lookup(data.aws_subnet.wan[0].tags, "Name", "")
    lan  = lookup(data.aws_subnet.lan[0].tags, "Name", "")
  }
  vnet_name = var.create_network ? lookup(aws_vpc.vpc[0].tags, "Name", "") : lookup(data.aws_vpc.byo[0].tags, "Name", "")

  # Empty when the caller supplied its own groups: there is then nothing this
  # module named, and a guessed name would attach the wrong group.
  security_group_names = {
    mgmt = try(aws_security_group.mgmt[0].name, "")
    wan  = try(aws_security_group.wan[0].name, "")
    lan  = try(aws_security_group.lan[0].name, "")
  }

  ssh_public_key = var.generate_ssh_key ? tls_private_key.ssh[0].public_key_openssh : var.admin_ssh_public_key
  # An existing key_name wins; otherwise a key pair is created from whichever
  # public key we have.
  key_name = var.key_name != null ? var.key_name : try(aws_key_pair.ssh[0].key_name, null)

  cpu_options = var.cpu_core_count == null ? {} : {
    core_count       = var.cpu_core_count
    threads_per_core = 1
  }

  tags = merge(
    # var.tags FIRST: everything after it is module-owned identity, and a
    # caller must not be able to overwrite the provenance the module
    # and its release rely on. merge() lets later keys win, so ordering IS the rule.
    var.tags,
    {
      sk_managed_by     = "terraform"
      sk_module         = "eshieldq_gateway_aws"
      sk_module_version = local.module_version
      sk_image_variant  = var.image_variant
      sk_security_type  = var.security_type
    },
    var.run_id == null ? {} : { sk_run_id = var.run_id },
    var.owner == null ? {} : { sk_owner = var.owner },
    var.expires_at == null ? {} : { sk_expires_at = var.expires_at },
  )
}

## Image lookup

data "aws_ami" "filtered" {
  count = var.ami_name_filter == null ? 0 : 1

  most_recent = true
  owners      = var.ami_owners

  filter {
    name   = "name"
    values = [var.ami_name_filter]
  }
}

data "aws_ami" "marketplace" {
  count = var.marketplace_product_code == null ? 0 : 1

  most_recent = true
  # "aws-marketplace" only: a product code is not owner-scoped, so trusting any
  # owner would let another account's image with the same code be selected.
  owners = ["aws-marketplace"]

  filter {
    name   = "product-code"
    values = [var.marketplace_product_code]
  }
}

## SSH key (dev/test only -- private key lands in state)

resource "tls_private_key" "ssh" {
  count = var.generate_ssh_key ? 1 : 0

  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "ssh" {
  count = var.key_name == null && local.ssh_public_key != null ? 1 : 0

  key_name   = "${var.name_prefix}-key"
  public_key = local.ssh_public_key
  tags       = local.tags
}

## Network

resource "aws_vpc" "vpc" {
  count = var.create_network ? 1 : 0
  # checkov:skip=CKV2_AWS_11: flow logs need a CloudWatch/S3 sink plus an IAM role and
  # bill per GB; a production hardening item (plan F1), not a test/dev default.
  # checkov:skip=CKV2_AWS_12: aws_default_security_group.locked_down below strips every
  # rule from this VPC's default group; the check does not follow it.

  cidr_block = var.vpc_cidr
  # the appliance's REST endpoint is reached by name in some flows, and the
  # instance metadata hostnames
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.tags, { Name = "${var.name_prefix}-vpc" })
}

# AWS creates a default security group per VPC that allows all traffic between its
# own members. Nothing here uses it, so strip every rule rather than leave an
# unmanaged allow-all group in the VPC. Set lock_down_default_security_group = false
# when the deploying identity may not manage the VPC's default security group.
resource "aws_default_security_group" "locked_down" {
  count = var.create_network && var.lock_down_default_security_group ? 1 : 0

  vpc_id = aws_vpc.vpc[0].id
  tags   = merge(local.tags, { Name = "${var.name_prefix}-default-locked" })
}

data "aws_subnet" "mgmt" {
  count = var.create_network ? 0 : 1

  id = var.mgmt_subnet_id
}

# wan/lan are read only for their Name tags (subnet_names output): an AWS subnet
# id is opaque, and subnets are commonly resolved by tag:Name.
data "aws_subnet" "wan" {
  count = var.create_network ? 0 : 1

  id = var.wan_subnet_id
}

data "aws_subnet" "lan" {
  count = var.create_network ? 0 : 1

  id = var.lan_subnet_id
}

data "aws_vpc" "byo" {
  count = var.create_network ? 0 : 1

  id = data.aws_subnet.mgmt[0].vpc_id
}

resource "aws_subnet" "mgmt" {
  count = var.create_network ? 1 : 0

  vpc_id            = aws_vpc.vpc[0].id
  cidr_block        = var.mgmt_subnet_cidr
  availability_zone = var.availability_zone

  tags = merge(local.tags, { Name = "${var.name_prefix}-mgmt-subnet" })
}

resource "aws_subnet" "wan" {
  count = var.create_network ? 1 : 0

  vpc_id            = aws_vpc.vpc[0].id
  cidr_block        = var.wan_subnet_cidr
  availability_zone = var.availability_zone

  tags = merge(local.tags, { Name = "${var.name_prefix}-wan-subnet" })
}

resource "aws_subnet" "lan" {
  count = var.create_network ? 1 : 0

  vpc_id            = aws_vpc.vpc[0].id
  cidr_block        = var.lan_subnet_cidr
  availability_zone = var.availability_zone

  tags = merge(local.tags, { Name = "${var.name_prefix}-lan-subnet" })
}

resource "aws_internet_gateway" "igw" {
  count = var.create_network ? 1 : 0

  vpc_id = aws_vpc.vpc[0].id
  tags   = merge(local.tags, { Name = "${var.name_prefix}-igw" })
}

# mgmt and WAN reach the Internet directly; the LAN side deliberately does not.
resource "aws_route_table" "public" {
  count = var.create_network ? 1 : 0

  vpc_id = aws_vpc.vpc[0].id
  tags   = merge(local.tags, { Name = "${var.name_prefix}-public-rt" })
}

resource "aws_route" "default" {
  count = var.create_network ? 1 : 0

  route_table_id         = aws_route_table.public[0].id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.igw[0].id
}

resource "aws_route_table_association" "mgmt" {
  count = var.create_network ? 1 : 0

  subnet_id      = aws_subnet.mgmt[0].id
  route_table_id = aws_route_table.public[0].id
}

resource "aws_route_table_association" "wan" {
  count = var.create_network && var.associate_wan_public_route_table ? 1 : 0

  subnet_id      = aws_subnet.wan[0].id
  route_table_id = aws_route_table.public[0].id
}

## Security groups

resource "aws_security_group" "mgmt" {
  count = length(var.mgmt_security_group_ids) > 0 ? 0 : 1
  # checkov:skip=CKV2_AWS_5: attached to aws_network_interface.mgmt through
  # local.mgmt_sg_ids.
  # checkov:skip=CKV_AWS_382: egress is appliance-initiated (see the WAN group).

  name        = "${var.name_prefix}-mgmt"
  description = "eShield-Q Gateway management plane (SSH + HTTPS admin)"
  vpc_id      = local.vpc_id
  tags        = merge(local.tags, { Name = "${var.name_prefix}-mgmt" })

  dynamic "ingress" {
    for_each = var.mgmt_ports
    content {
      description = "management tcp/${ingress.value}"
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = var.mgmt_allowed_cidrs
    }
  }

  egress {
    description = "appliance-initiated: enrollment, license broker, swupdate, logs"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "wan" {
  count = length(var.dataplane_security_group_ids) > 0 ? 0 : 1
  # checkov:skip=CKV2_AWS_5: attached to aws_network_interface.wan through
  # local.wan_sg_ids (the indirection exists so a caller can substitute its own group).
  # checkov:skip=CKV_AWS_382: egress is appliance-initiated -- enrollment, license
  # broker, swupdate download and log export all dial out.

  name        = "${var.name_prefix}-wan"
  description = "eShield-Q Gateway WAN: IKE + ESP only unless wan_allow_all_inbound"
  vpc_id      = local.vpc_id
  tags        = merge(local.tags, { Name = "${var.name_prefix}-wan" })

  # Test-only escape hatch: opens the WAN group for traffic-generator flows.
  dynamic "ingress" {
    for_each = var.wan_allow_all_inbound ? [1] : []
    content {
      description = "ALL (test only)"
      from_port   = 0
      to_port     = 0
      protocol    = "-1"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  dynamic "ingress" {
    for_each = var.wan_allow_all_inbound ? [] : [1]
    content {
      description = "IKE / NAT-T"
      from_port   = 500
      to_port     = 500
      protocol    = "udp"
      cidr_blocks = var.wan_allowed_cidrs
    }
  }

  dynamic "ingress" {
    for_each = var.wan_allow_all_inbound ? [] : [1]
    content {
      description = "IKE NAT traversal"
      from_port   = 4500
      to_port     = 4500
      protocol    = "udp"
      cidr_blocks = var.wan_allowed_cidrs
    }
  }

  dynamic "ingress" {
    for_each = var.wan_allow_all_inbound ? [] : [1]
    content {
      description = "ESP"
      from_port   = 0
      to_port     = 0
      # protocol 50; AWS takes the number, not a name, for ESP
      protocol    = "50"
      cidr_blocks = var.wan_allowed_cidrs
    }
  }

  egress {
    description = "appliance-initiated: enrollment, license broker, swupdate, logs"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "lan" {
  count = length(var.dataplane_security_group_ids) > 0 ? 0 : 1
  # The inside interface forwards whatever the workload sends, so the ingress rule is
  # all-protocols -- scoped to lan_allowed_cidrs, which defaults to the VPC CIDR, NOT
  # the Internet. checkov cannot resolve that variable and so reports every port as
  # open to 0.0.0.0/0.
  # checkov:skip=CKV_AWS_24: SSH is not opened here; see above.
  # checkov:skip=CKV_AWS_25: RDP is not opened here; see above.
  # checkov:skip=CKV_AWS_260: port 80 is not opened here; see above.
  # checkov:skip=CKV_AWS_277: the all-protocols rule is VPC-local by default.
  # checkov:skip=CKV_AWS_382: egress is appliance-initiated (see the WAN group).
  # checkov:skip=CKV2_AWS_5: attached to aws_network_interface.lan through
  # local.lan_sg_ids.

  name        = "${var.name_prefix}-lan"
  description = "eShield-Q Gateway LAN (inside interface): VPC-local by default"
  vpc_id      = local.vpc_id
  tags        = merge(local.tags, { Name = "${var.name_prefix}-lan" })

  ingress {
    description = "inside traffic to be forwarded/encrypted"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = local.lan_allowed_cidrs
  }

  egress {
    description = "appliance-initiated: enrollment, license broker, swupdate, logs"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

## ENIs -- attachment order is mgmt, WAN, LAN (device_index 0/1/2)

resource "aws_network_interface" "mgmt" {
  subnet_id       = local.mgmt_subnet_id
  security_groups = local.mgmt_sg_ids
  tags            = merge(local.tags, { Name = "${var.name_prefix}-mgmt-nic" })
}

resource "aws_network_interface" "wan" {
  subnet_id       = local.wan_subnet_id
  security_groups = local.wan_sg_ids
  # the appliance forwards traffic that is not addressed to it
  source_dest_check = false
  tags              = merge(local.tags, { Name = "${var.name_prefix}-wan-nic" })
}

resource "aws_network_interface" "lan" {
  subnet_id         = local.lan_subnet_id
  security_groups   = local.lan_sg_ids
  source_dest_check = false
  tags              = merge(local.tags, { Name = "${var.name_prefix}-lan-nic" })
}

## Elastic IPs

resource "aws_eip" "mgmt" {
  count = var.create_mgmt_public_ip ? 1 : 0

  domain            = "vpc"
  network_interface = aws_network_interface.mgmt.id
  tags              = merge(local.tags, { Name = "${var.name_prefix}-mgmt-ip" })

  # the ENI must be attached to a running instance before an EIP association
  # sticks, and the IGW must exist for it to be routable
  depends_on = [aws_instance.vpn, aws_internet_gateway.igw]
}

resource "aws_eip" "wan" {
  count = var.create_wan_public_ip ? 1 : 0

  domain            = "vpc"
  network_interface = aws_network_interface.wan.id
  tags              = merge(local.tags, { Name = "${var.name_prefix}-wan-ip" })

  depends_on = [aws_instance.vpn, aws_internet_gateway.igw]
}

## Instance

resource "aws_instance" "vpn" {
  # checkov:skip=CKV_AWS_126: detailed (1-minute) monitoring bills per metric;
  # opt in with detailed_monitoring.
  ami           = local.ami_id
  instance_type = var.instance_type
  key_name      = local.key_name

  iam_instance_profile = var.iam_instance_profile
  monitoring           = var.detailed_monitoring
  user_data            = var.user_data
  # default on every instance family this module supports, but stated so the
  # dataplane never lands on a type where it silently is not
  ebs_optimized = true
  volume_tags   = merge(local.tags, { Name = "${var.name_prefix}-root" })

  # mgmt first: it is the primary interface and carries the management address.
  # The appliance maps interfaces by this order -- do not reorder.
  network_interface {
    network_interface_id = aws_network_interface.mgmt.id
    device_index         = 0
  }

  network_interface {
    network_interface_id = aws_network_interface.wan.id
    device_index         = 1
  }

  network_interface {
    network_interface_id = aws_network_interface.lan.id
    device_index         = 2
  }

  # IMDSv2 required: v1's unauthenticated endpoint is reachable by anything that
  # can make an HTTP request from the guest, including SSRF in a workload.
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_size = var.root_volume_size_gb
    volume_type = var.root_volume_type
    encrypted   = var.root_volume_encrypted
    kms_key_id  = var.kms_key_id
  }

  dynamic "cpu_options" {
    for_each = length(local.cpu_options) > 0 || local.is_sev_snp ? [1] : []
    content {
      core_count       = try(local.cpu_options.core_count, null)
      threads_per_core = try(local.cpu_options.threads_per_core, null)
      amd_sev_snp      = local.is_sev_snp ? "enabled" : null
    }
  }

  tags = merge(local.tags, { Name = var.vm_name })

  lifecycle {
    precondition {
      condition     = length(local.image_sources) == 1
      error_message = "Set exactly one image source: ami_id, ami_name_filter or marketplace_product_code."
    }

    precondition {
      condition     = local.key_name != null
      error_message = "Provide key_name, admin_ssh_public_key, or set generate_ssh_key = true (dev/test)."
    }

    precondition {
      condition     = var.create_network || (var.mgmt_subnet_id != null && var.wan_subnet_id != null && var.lan_subnet_id != null)
      error_message = "create_network = false requires mgmt_subnet_id, wan_subnet_id and lan_subnet_id."
    }

    precondition {
      # SEV-SNP is only on AMD EPYC families, and only in the regions where
      # AWS enables it.
      condition     = !local.is_sev_snp || can(regex("^(c6a|m6a|r6a)\\.", var.instance_type))
      error_message = "security_type = SevSnp requires an AMD EPYC instance type (c6a.*/m6a.*/r6a.*)."
    }

    precondition {
      condition     = var.ami_name_filter == null || length(var.ami_owners) > 0
      error_message = "ami_name_filter requires ami_owners: an AMI name is not unique across accounts."
    }
  }
}

## Route table -- steers workload traffic at the appliance (NVA insertion)

resource "aws_route_table" "lan" {
  count = var.create_lan_route_table ? 1 : 0

  vpc_id = local.vpc_id
  tags   = merge(local.tags, { Name = "${var.name_prefix}-lan-rt" })

  lifecycle {
    precondition {
      condition     = length(var.lan_routes) > 0
      error_message = "create_lan_route_table = true requires at least one entry in lan_routes."
    }
  }
}

resource "aws_route" "lan" {
  for_each = var.create_lan_route_table ? { for route in var.lan_routes : route.name => route } : {}

  route_table_id         = aws_route_table.lan[0].id
  destination_cidr_block = each.value.address_prefix
  # the appliance's LAN ENI: the VPC router hands the packet here instead of
  # following its own local/IGW routes
  network_interface_id = aws_network_interface.lan.id

  # an ENI route is only valid once the ENI is attached to a running instance
  depends_on = [aws_instance.vpn]
}

# count, not for_each: a created subnet's id is unknown at plan time.
resource "aws_route_table_association" "lan" {
  count = var.create_lan_route_table && var.associate_lan_subnet ? 1 : 0

  subnet_id      = local.lan_subnet_id
  route_table_id = aws_route_table.lan[0].id
}

resource "aws_route_table_association" "workload" {
  for_each = var.create_lan_route_table ? toset(var.lan_route_table_subnet_ids) : toset([])

  subnet_id      = each.value
  route_table_id = aws_route_table.lan[0].id
}

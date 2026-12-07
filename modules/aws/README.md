# eshieldq-gateway-aws

Deploys one **eShield-Q Gateway** appliance on AWS: three ENIs (mgmt / WAN / LAN), Elastic
IPs on mgmt and WAN, and a Standard or AMD SEV-SNP EC2 instance booted from a
private AMI, an owner-scoped AMI lookup, or a Marketplace product code.


## Usage

```hcl
# In-tree (what the examples do). A consumer pins a release instead:
#   source = "git::https://github.com/qemcorp/eshieldq-gateway-terraform.git//modules/aws?ref=terraform/v3.1.0"
module "eshieldq_gateway" {
  source = "../../modules/aws"

  vm_name           = "eshieldq-gw-1"
  name_prefix       = "eshieldq-gw-1"
  availability_zone = "us-east-1a"

  ami_id        = "ami-<your-ami-id>"
  image_variant = "rel"

  security_type        = "Standard"
  instance_type        = "c6in.2xlarge"
  admin_ssh_public_key = file("~/.ssh/id_rsa.pub")

  # required: your administrators' source ranges (no default)
  mgmt_allowed_cidrs = ["203.0.113.4/32"]
}
```

Runnable examples: `terraform/examples/aws/{single-vm,confidential,byo-network}`.

## Image source

Set **exactly one** (enforced by a plan-time precondition):

| Input | Use |
|---|---|
| `ami_id` | A specific AMI you own (a private copy of the gateway image). |
| `ami_name_filter` + `ami_owners` | Newest AMI matching a name pattern. `ami_owners` defaults to `["self"]` and **must stay scoped** — an AMI name is not unique across accounts, so an unscoped lookup is an image-substitution path. |
| `marketplace_product_code` | Production listing. Owner is forced to `aws-marketplace` for the same reason: a product code is not owner-scoped. |

`image_variant` is metadata only (leave it at `prod` for the production image) — it
tags the deployment so an instance is self-describing; it does not select the image.

Unlike an Azure gallery image *version*, an AMI id carries no version string, so
a deployment can be checked against the AMI id Terraform recorded rather than against
a version string in the image name.

## Security posture

| `security_type` | Effect |
|---|---|
| `Standard` (default) | ordinary instance |
| `SevSnp` | `cpu_options.amd_sev_snp = "enabled"` (AMD SEV-SNP memory encryption) |

AWS has **no Trusted Launch equivalent** — there is no NitroTPM/Secure Boot knob
on this path, so `Standard` and `SevSnp` are the only two postures. Secure Boot and
the NitroTPM come from the AMI itself: the eShield-Q Gateway AMI is registered with
its UEFI variable store (Microsoft's keys plus the CA the gateway's shim is signed
through), so every instance runs with Secure Boot enforced.

`SevSnp` needs an AMD EPYC family (`c6a`/`m6a`/`r6a`) **and** a region where SEV-SNP
is offered — it is not available everywhere, and availability can differ per account.
A precondition catches the family; the region constraint only surfaces at launch.

Root volume is encrypted by default (`root_volume_encrypted = true`, optional
`kms_key_id`), and `root_volume_size_gb = null` inherits the AMI snapshot size — a
smaller value fails the launch.

### IMDSv2 is required, not optional

`metadata_options.http_tokens = "required"`. With IMDSv1 reachable, anything in the
guest that can be coerced into making an HTTP request can read the instance's role
credentials — the SSRF-to-credential path on EC2. `test_imdsv2_is_enforced` asserts
this from the EC2 API, and a static test asserts it from the module source, because
the default on a bare `aws_instance` is `optional`.

## Networking

`create_network = true` (default) builds a VPC (DNS support + hostnames on), an
internet gateway, and mgmt/wan/lan subnets. `create_network = false` takes
`mgmt_subnet_id` / `wan_subnet_id` / `lan_subnet_id` and creates only ENIs,
security groups, EIPs and the instance — the normal enterprise case.

With `create_network = true` the module also removes every rule from the VPC's default
security group (AWS makes one that allows all traffic between its members; nothing here
uses it). Set `lock_down_default_security_group = false` only if the identity running
Terraform is not allowed to manage default security groups.

- **All three subnets must share one AZ**: an ENI cannot cross AZs. `availability_zone`
  is a single value for exactly that reason.
- ENI attachment order is mgmt (device 0), WAN, LAN. The appliance maps interfaces
  by this order — do not reorder.
- **`source_dest_check = false` on the WAN and LAN ENIs.** Without it EC2 silently
  drops every packet the appliance forwards, because the source/destination
  addresses are not its own. This is the AWS analog of Azure's `ip_forwarding`
  and GCP's `can_ip_forward`, and it is a functional requirement, not a tuning knob.
  A static test asserts it stays off.
- mgmt keeps the check **on** — it only ever terminates traffic addressed to itself.

Default security groups (one per role, so a rule change cannot leak across planes):

| SG | Inbound |
|---|---|
| mgmt | TCP `mgmt_ports` (22, 443) from `mgmt_allowed_cidrs` — **required, no default**; see below |
| WAN | UDP 500/4500 + ESP (IP protocol 50) from `wan_allowed_cidrs` (defaults to the Internet: IPsec peers are remote, so the restriction is by protocol, not source) |
| LAN | all protocols from `lan_allowed_cidrs`, which defaults to the **VPC CIDR only** — the inside interface should never be Internet-reachable |

`wan_allow_all_inbound = true` opens the WAN group entirely, for throughput testing
with a traffic generator. **Test only — never in production.**

`mgmt_allowed_cidrs` is **required**: list the IPv4 CIDRs your administrators connect
from, for example `["203.0.113.4/32"]`. A range that admits the whole
Internet — `0.0.0.0/0`, `::/0`, or any single entry wider than a `/8` — is refused
by input validation unless `mgmt_allow_any_source = true`. The entries are checked one by
one, not summed. `mgmt_allow_any_source` exists for short-lived test deployments
driven from a host with no fixed address. **Test only — never in production.**

With `mgmt_security_group_ids` the module creates no management rule, so it does not apply
`mgmt_allowed_cidrs`; the value is still required and checked, and the group you supply must
enforce the same range.

`mgmt_security_group_ids` / `dataplane_security_group_ids` substitute existing
groups for the module's own.

### Route table — how the appliance is *inserted*

The module associates its management and WAN subnets with the public route table
by default. Set `associate_wan_public_route_table = false` when you attach a
separate route table to the module-created WAN subnet. Apply any WAN routes the
deployment needs to that table.

Deploying the appliance is not the same as putting it in the data path. Like Azure
and GCP, **the VPC router forwards on the destination prefix and ignores the
guest's next hop**, so a workload's own route table entry pointing at the appliance
is what makes traffic arrive at all:

```hcl
create_lan_route_table = true
lan_routes = [
  { name = "peer-site", address_prefix = "10.31.1.0/24" },
]
# workload subnets that should sit behind the appliance
lan_route_table_subnet_ids = [aws_subnet.workload.id]
```

| Input | Effect |
|---|---|
| `create_lan_route_table` | Create the table. Off by default — a deployment that only terminates traffic addressed to itself does not need it. |
| `lan_routes` | Prefixes steered at the appliance's LAN ENI (`aws_route.network_interface_id`). |
| `associate_lan_subnet` | Attach the table to the module's own LAN subnet (default true). |
| `lan_route_table_subnet_ids` | Additional subnets to attach. A subnet can hold **one** route table. |

Note the next hop is the **ENI**, not the instance: an instance-id next hop is the
legacy form and breaks on instance replacement.

`0.0.0.0/0` is accepted, but never associate a default route with the management
subnet — it blackholes the management plane.

## Operations

- `iam_instance_profile` for the enrollment / license-broker / log-export paths.
- `detailed_monitoring` for 1-minute CloudWatch metrics.
- `cpu_core_count` pins cores with `threads_per_core = 1` (SMT off) for
  deterministic data-plane sizing; `null` takes the instance-type default.
- `user_data` is plumbed but the appliance does **not** need it to boot — day-0
  config injection is not wired yet.

Serial-console output has no Azure-style boot-diagnostics input: use
`aws ec2 get-console-output`.

## Upgrades — do not use this module

Appliances update **in place** via the licensed, CMS-verified SWUpdate path.
Changing the AMI input and re-applying would replace the instance and destroy its
`/var` state (device identity, enrollment, config). Deploy with Terraform; upgrade
with SWUpdate.

## Naming

`vm_name` must not contain `sk-test`: it is a reserved prefix, and a deployment using
it can be adopted by other tooling.

Every resource is tagged `sk_managed_by=terraform`, `sk_module`,
`sk_module_version`, `sk_image_variant`, `sk_security_type`, plus optional
`sk_run_id` / `sk_owner` / `sk_expires_at` (the `run_id`, `owner` and `expires_at`
inputs), which are lifecycle tags for your own inventory and cleanup tooling; nothing
in the module reads them. `sk_expires_at` is RFC3339 here (AWS tag values are
unrestricted), unlike GCP.

## SSH keys

One of three, mutually exclusive:

| Input | Effect |
|---|---|
| `key_name` | Authorize an existing EC2 key pair. |
| `admin_ssh_public_key` | Register the given public key as a new `<name_prefix>-key` pair. |
| `generate_ssh_key = true` | Generate a keypair **into Terraform state**. Dev/test only — never with shared or committed state. |


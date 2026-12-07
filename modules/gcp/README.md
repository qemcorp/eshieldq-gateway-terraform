# eshieldq-gateway-gcp

Deploys one **eShield-Q Gateway** appliance on Google Cloud: three NICs (mgmt / WAN / LAN) in
**three separate VPCs**, static external addresses on mgmt and WAN, and a Shielded
or Confidential (SEV / SEV-SNP / TDX) instance booted from an image or image family.

The module supports Terraform 1.5.7 or later.

## Usage

```hcl
# In-tree (what the examples do). A consumer pins a release instead:
#   source = "git::https://github.com/qemcorp/eshieldq-gateway-terraform.git//modules/gcp?ref=terraform/v3.1.0"
module "eshieldq_gateway" {
  source = "../../modules/gcp"

  vm_name     = "eshieldq-gw-1"
  name_prefix = "eshieldq-gw-1"
  project     = "my-project"
  region      = "us-central1"
  zone        = "us-central1-a"

  source_image  = "projects/my-project/global/images/eshieldq-gateway-rel-…"
  image_variant = "rel"

  security_type        = "Standard"
  machine_type         = "n2d-standard-8"
  admin_ssh_public_key = file("~/.ssh/id_rsa.pub")

  # required: your administrators' source ranges (no default)
  mgmt_allowed_cidrs = ["203.0.113.4/32"]
}
```

Runnable examples: `terraform/examples/gcp/{single-vm,confidential,byo-network}`.

Every example's provider block sets `add_terraform_attribution_label = false` —
see [Labels and IAM](#labels-and-iam).

## Image source

Set **exactly one** (enforced by a plan-time precondition):

| Input | Use |
|---|---|
| `source_image` | An exact image self-link or `projects/<p>/global/images/<name>`. Pins the exact build. |
| `source_image_family` (+ `source_image_project`) | Newest non-deprecated image in a family. Convenient, but the deployed build then depends on when you applied. |

`image_variant` is metadata only (leave it at `prod` for the production image) — it
labels the deployment so an instance is self-describing; it does not select the image.

## Security posture

| `security_type` | Effect |
|---|---|
| `Standard` (default) | Shielded VM only |
| `Sev` | `confidential_instance_type = SEV` |
| `SevSnp` | `confidential_instance_type = SEV_SNP` |
| `Tdx` | `confidential_instance_type = TDX` |

GCP exposes **three** confidential technologies rather than Azure's single
`ConfidentialVM`.
`Sev`/`SevSnp` need an AMD machine type (`n2d`, `c3d`); `Tdx` needs Intel (`c3`). A
precondition enforces the family.

Shielded VM knobs are independent of the confidential axis:
`secure_boot_enabled` (on by default: the image's UEFI db carries the CA the
gateway's shim is signed through; leave it on), `vtpm_enabled` (must stay true: the gateway seals the
key of its encrypted volume to the vTPM, so false is refused) and
`integrity_monitoring_enabled`.

`on_host_maintenance = "TERMINATE"` is set unconditionally: a confidential VM
cannot live-migrate, so anything else is rejected at create. It is harmless for a
standard VM and keeps both paths identical.

`disk_encryption_key` takes a Cloud KMS key self-link for CMEK on the boot disk.

## Networking — three VPCs, not one

**A GCE instance cannot attach two NICs to the same VPC.** That is a hard platform
constraint, not a preference, so `create_network = true` builds *three* networks
(`<prefix>-mgmt-vpc`, `-wan-vpc`, `-lan-vpc`) with one subnet each. This is the
single biggest structural difference from the Azure and AWS modules, and it is why
there is a `network_ids` output keyed by role instead of one `vnet_id`.

`create_network = false` takes `mgmt_subnetwork` / `wan_subnetwork` /
`lan_subnetwork` (and `lan_network` if you also want the insertion route) and
creates only addresses, firewall-free NICs and the instance.

- NIC order is mgmt (nic0, carries the management address), WAN, LAN. The appliance
  maps interfaces by this order — do not reorder.
- **`can_ip_forward = true`**: without it GCP drops every packet the appliance
  forwards, since the addresses are not its own. The analog of Azure's
  `ip_forwarding` and AWS's `source_dest_check = false`, and a functional
  requirement.
- `enable_gvnic` (default on) selects `GVNIC` over `VIRTIO_NET` for data-plane
  throughput.

Firewall rules are **network-scoped** on GCP, so there is one rule set per network
rather than one per NIC:

| Network | Ingress |
|---|---|
| mgmt | TCP `mgmt_ports` (22, 443) from `mgmt_allowed_cidrs` — **required, no default**; see below |
| WAN | UDP 500/4500 + ESP (IP protocol `50` — GCP takes the number, not a name) from `wan_allowed_cidrs` |
| LAN | all protocols from `lan_allowed_cidrs`, defaulting to the LAN subnet only |

`wan_allow_all_inbound = true` opens the WAN rule entirely, for throughput testing
with a traffic generator. **Test only — never in production.**

`mgmt_allowed_cidrs` is **required**: list the CIDRs your administrators connect
from, for example `["203.0.113.4/32"]`. A range that admits the whole
Internet — `0.0.0.0/0`, `::/0`, or any single entry wider than a `/8` — is refused
by a plan-time precondition on the firewall and the instance (the module supports
Terraform 1.5.7, where a variable validation cannot read another variable) unless `mgmt_allow_any_source = true`. The entries are checked one by
one, not summed. `mgmt_allow_any_source` exists for short-lived test deployments
driven from a host with no fixed address. **Test only — never in production.**

With `create_network = false` the module creates no management rule, so it does not apply
`mgmt_allowed_cidrs`; the value is still required and checked, and your own firewall must
enforce the same range. A static test asserts
`source_ranges` is never empty on any rule, because an empty list on GCP is not
"deny" — it is a plan-time error that a `dynamic` block can produce silently.

`block_project_ssh_keys` defaults **true**. A project-wide SSH key is an unaudited
path onto every appliance in the project, so the module blocks it per instance
rather than trusting that nobody adds one; `test_project_ssh_keys_are_blocked`
asserts the deployment did not turn it off.

### Route — how the appliance is *inserted*

Same reason as the other two clouds: the fabric forwards on the destination prefix
and ignores the guest's next hop, so a route pointing at the appliance is what
makes forwarded traffic arrive at all.

```hcl
create_lan_route = true
lan_routes = [
  { name = "peer-site", address_prefix = "10.41.1.0/24" },
]
```

| Input | Effect |
|---|---|
| `create_lan_route` | Create the route(s). Off by default. |
| `lan_routes` | Prefixes steered at the appliance (`next_hop_instance`). |
| `lan_route_priority` | Lower wins. Set below any competing route. |
| `lan_route_tags` | Narrow the route to instances carrying these network tags. Empty = the whole network. |

**GCP routes are network-scoped**, so unlike Azure's UDR-to-subnet association and
AWS's route-table-to-subnet association there is no association step at all — and
therefore no `associate_lan_subnet` / `lan_route_table_subnet_ids` input. The route
applies to every instance in the LAN VPC unless `lan_route_tags` narrows it. The
input is named `create_lan_route` (singular, no `_table`) for that reason; the
`lan_route_table_id` **output** keeps the cross-cloud name but
carries a comma-joined route-name list.

`create_lan_route = true` with `create_network = false` requires `lan_network`; a
precondition catches it.

## Labels and IAM

GCP labels are **not** Azure/AWS tags, and two of the differences have teeth:

**1. Label values must match `[a-z0-9_-]{0,63}`.** An RFC3339 timestamp contains
`:` and `+` and is therefore *invalid*, so `expires_at_epoch` is **epoch seconds**
and anything that reads it must parse it as such. The module deliberately has no
RFC3339 `expires_at`.

**2. `setLabels` is a separate IAM permission from `create`, per resource type.**
A service account that can create a VM but not label it fails the **whole create**
with a 403. The three that matter:

```
compute.instances.setLabels
compute.addresses.setLabels
compute.disks.setLabels     # only if boot-disk labeling is ever added
```

Grant them on the deploying identity's role — a narrow custom role is preferable to
`roles/compute.instanceAdmin.v1` + `roles/compute.networkAdmin` (which together
cover them but grant far more). `label_resources = false` is the escape hatch for an
identity that cannot have them; the deployment then has **no label-based handle**
and must be reclaimed by name prefix instead:

```
gcloud compute instances list --project <p> --filter="name~^<prefix>"
```

That trade is deliberate: labels on ⇒ the
`sk_*` labels; labels off ⇒ assert a `name_prefix` exists and the instance name
starts with it.

**Provider-injected label.** google provider 6.x adds
`goog-terraform-provisioned = true` to `effective_labels` on every labelable
resource, which forces a `setLabels` call *even when `label_resources = false`*.
Every example therefore sets `add_terraform_attribution_label = false` in the
provider block, and a static test asserts it stays set — otherwise the escape hatch
does not actually escape.

**Not labelable at all:** `google_compute_network`, `google_compute_subnetwork`,
`google_compute_route` and `google_compute_firewall` accept no labels. Only the
instance and the reserved addresses carry the labels, so **name-prefixing is what
makes the rest reclaimable**: routes, firewalls, subnets, networks, addresses and
orphaned disks all have to be found by `name_prefix` when cleaning up a deployment
outside `terraform destroy`.

The **boot disk is deliberately unlabelled** and `auto_delete = true` is explicit:
it dies with the instance, so it is never an orphan and needs no handle. Labeling
it would cost a `compute.disks.setLabels` permission for nothing.

## Operations

- `service_account_email` + `service_account_scopes` for the enrollment / license /
  log-export paths.
- `deletion_protection` guards a long-lived deployment (leave off for test runs, or
  destroy fails).
- `metadata` merges extra instance metadata; the module already writes `ssh-keys`
  and `block-project-ssh-keys`.
- Serial console: `gcloud compute instances get-serial-port-output` (the identity
  needs `compute.instances.getSerialPortOutput`).

## Upgrades — do not use this module

Appliances update **in place** via the licensed, CMS-verified SWUpdate path.
Changing the image input and re-applying would replace the instance and destroy its
`/var` state (device identity, enrollment, config). Deploy with Terraform; upgrade
with SWUpdate.

## Naming

`vm_name` must not contain `sk-test`: it is a reserved prefix, and a deployment using
it can be adopted by other tooling.

## SSH keys

`admin_ssh_public_key` is required (written as instance metadata
`ssh-keys = "<admin_username>:<key>"`). `generate_ssh_key = true` is a dev/test
convenience that generates a keypair **into Terraform state** — never use it with
shared or committed state.


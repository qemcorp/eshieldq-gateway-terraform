# eshieldq-gateway-azure

Deploys one **eShield-Q Gateway** appliance on Azure: three NICs (mgmt / WAN / LAN), static
Standard public IPs on mgmt and WAN, and a Trusted Launch or Confidential
(SEV-SNP) VM booted from a Compute Gallery, managed, or Marketplace image.

## Usage

```hcl
# In-tree (what the examples do). A consumer pins a release instead:
#   source = "git::https://github.com/qemcorp/eshieldq-gateway-terraform.git//modules/azure?ref=terraform/v3.1.0"
module "eshieldq_gateway" {
  source = "../../modules/azure"

  vm_name             = "eshieldq-gw-1"
  name_prefix         = "eshieldq-gw-1"
  location            = "westus2"
  resource_group_name = "my-rg"

  gallery_image_id = "/subscriptions/<sub>/.../galleries/<gallery>/images/<def>/versions/<ver>"
  image_variant    = "rel"

  security_type        = "TrustedLaunch"
  vm_size              = "Standard_D8as_v7"
  admin_ssh_public_key = file("~/.ssh/id_rsa.pub")

  # required: your administrators' source ranges (no default)
  mgmt_allowed_cidrs = ["203.0.113.4/32"]
}
```

Runnable examples: `terraform/examples/azure/{single-vm,confidential,byo-network}`.

## Image source

Set **exactly one** (enforced by a plan-time precondition):

| Input | Use |
|---|---|
| `gallery_image_id` | A Compute Gallery image **version** id. Boots with Secure Boot on. |
| `managed_image_id` | A managed image. Cannot carry the custom UEFI db, so Secure Boot is refused. |
| `marketplace_image` | Production listing: `{ publisher = "quantumemotionamerica", offer = "eshieldq-gateway", sku = "full-access" }` (URN `quantumemotionamerica:eshieldq-gateway:full-access:latest`). Its `plan {}` block is added unless `plan = false` (third-party, plan-less images only); terms are accepted out-of-band (`az vm image terms accept --urn <urn>`) or via `accept_marketplace_terms`. |

`image_variant` is metadata only (leave it at `prod` for the Marketplace image) — it
tags the deployment so a VM is self-describing; it does not select the image.

The VM is tagged `sk_wan_ip` and `sk_lan_ip` with the WAN and LAN NICs' private
addresses. On first boot, these tags are how the appliance tells its WAN from its
LAN. Azure's instance metadata lists every NIC but the primary in no fixed order,
not the order of `network_interface_ids`. Without both tags the data plane does
not start, and the serial console says why. Don't remove or override them.

## Security posture

| `security_type` | Secure Boot | vTPM | OS disk |
|---|---|---|---|
| `TrustedLaunch` (default) | `secure_boot_enabled` | on | plain |
| `ConfidentialVM` | `secure_boot_enabled` | on | `security_encryption_type = VMGuestStateOnly` |

`secure_boot_enabled` left unset is **on** for `gallery_image_id` and for the
eShield-Q Gateway Marketplace offer (both carry the image's UEFI db: Microsoft's
certificates plus the CA the gateway's shim is signed through) and **off** for
`managed_image_id`, which cannot carry the db, so `secure_boot_enabled = true` with it
is refused at plan time. Leave it on: Secure Boot is what verifies the boot chain.
The vTPM is always on: the gateway seals the key of its encrypted volume to it, so
`vtpm_enabled = false` and a `Standard` security type are refused.

`ConfidentialVM` requires an AMD SEV-SNP size (`Standard_DC*as_v5+` /
`Standard_EC*as_v5+`) in a region that offers one, and a gallery image definition
whose `SecurityType` feature permits confidential VMs — a precondition catches
the size, but the region and image-definition constraints only surface at apply.


## Networking

`create_network = true` (default) builds a VNet with mgmt/wan/lan subnets.
`create_network = false` takes `mgmt_subnet_id` / `wan_subnet_id` /
`lan_subnet_id` and creates only NICs, NSGs, public IPs and the VM — the normal
enterprise case.

- **mgmt NIC**: accelerated networking **off**, IP forwarding off, primary NIC.
- **WAN / LAN NICs**: accelerated networking **on**, IP forwarding on.
  Accelerated networking is a functional requirement for VPP data-plane
  throughput, not a tuning knob.
- NIC attachment order is mgmt, WAN, LAN, and mgmt is primary. The appliance
  maps interfaces by this order — do not reorder.
- Created subnets set `default_outbound_access_enabled = false`: the appliance
  egresses through its own Standard public IPs, and Azure's implicit outbound
  access is retired.

Default security rules:

| NSG | Inbound |
|---|---|
| mgmt | TCP `mgmt_ports` (22, 443) from `mgmt_allowed_cidrs` — **required, no default**; see below |
| WAN | UDP 500/4500 + ESP from `wan_allowed_cidrs` (defaults to the Internet: IPsec peers are remote, so the restriction is by protocol, not source) |
| LAN | none (Azure defaults: intra-VNet allowed, Internet inbound denied) |

`wan_allow_all_inbound = true` opens the WAN NSG entirely, for throughput testing
with a traffic generator. **Test only — never in production.**

`mgmt_allowed_cidrs` is **required**: list the CIDRs your administrators connect
from, for example `["203.0.113.4/32"]`. Azure service tags (`Internet`, `*`, `AzureCloud`, ...) are refused. A range that admits the whole
Internet — `0.0.0.0/0`, `::/0`, or any single entry wider than a `/8` — is refused
by input validation unless `mgmt_allow_any_source = true`. The entries are checked one by
one, not summed. `mgmt_allow_any_source` exists for short-lived test deployments
driven from a host with no fixed address. **Test only — never in production.**

With `create_mgmt_nsg = false` the module creates no management rule, so it does not apply
`mgmt_allowed_cidrs`; the value is still required and checked, and the NSG you supply must
enforce the same range.

### Route table — how the appliance is *inserted*

Deploying the appliance is not the same as putting it in the data path. **Azure's
SDN routes on the destination IP and ignores the guest's next hop**, so a
workload's own route ("send 10.7.1.0/24 via the appliance") does nothing: the
fabric matches the packet against the *subnet's* effective routes, finds no entry
for that prefix, and hands it to the Internet default. The appliance never sees
it. Measured on a working tunnel: the gateway's LAN interface received 15 packets,
all IPv6 and **zero IPv4**, while `esp4-encrypt` stayed at 0.

A UDR is therefore mandatory in front of any NVA:

```hcl
create_lan_route_table = true
lan_routes = [
  { name = "peer-site", address_prefix = "10.21.1.0/24" },
]
# workload/spoke subnets that should sit behind the appliance
lan_route_table_subnet_ids = [azurerm_subnet.workload.id]
```

| Input | Effect |
|---|---|
| `create_lan_route_table` | Create the table. Off by default — a deployment that only terminates traffic addressed to itself does not need it. |
| `lan_routes` | Prefixes steered at the appliance's LAN address (`next_hop_type = VirtualAppliance`). |
| `associate_lan_subnet` | Attach the table to the module's own LAN subnet (default true). |
| `lan_route_table_subnet_ids` | Additional subnets to attach. A subnet can hold **one** route table. |
| `lan_route_bgp_propagation_enabled` | Set false when a VPN/ExpressRoute gateway would advertise a more specific route and steal the traffic. |

`0.0.0.0/0` is accepted, but never associate a default route with the management
subnet — it blackholes the management plane.

## Operations

- `enable_boot_diagnostics` (default on) + `boot_diagnostics_storage_uri` — this
  is the serial-console log used to triage early-boot failures. Point it at a
  storage account you can read.
- `enable_health_extension` defaults **off**. The Azure ApplicationHealth
  extension has been an IMA-appraisal blocker on the enforcing image; when
  enabled it uses a TCP probe (an HTTPS probe never goes healthy because the
  management endpoint answers `/` with 401).
- `identity_type` defaults to `SystemAssigned` for the enrollment / license /
  log-export paths.
- `disk_encryption_set_id` for customer-managed keys.
- `os_disk_size_gb` defaults to 8. Azure creates the OS disk exactly as large as the image unless told otherwise, and the gateway's encrypted `/var` is only as large as the space beyond the image, so values below 5 (the image is just over 4 GB) are refused.

## Upgrades — do not use this module

Appliances update **in place** via the licensed, CMS-verified SWUpdate path.
Changing the image input and re-applying would replace the VM and destroy its
`/var` state (device identity, enrollment, config). Deploy with Terraform;
upgrade with SWUpdate.

There is no `ignore_changes` guard on the image input: `lifecycle` is static and
cannot be toggled by a variable, so an unconditional guard would force `-replace`
for an intentional image move. This is therefore a documentation-only control.

## Naming

`vm_name` must not contain `sk-test`: it is a reserved prefix, and a deployment using
it can be adopted by other tooling.

Every resource is tagged `sk_managed_by=terraform`, `sk_module`,
`sk_module_version`, `sk_image_variant`, `sk_security_type`, plus optional
`sk_run_id` / `sk_owner` / `sk_expires_at` (the `run_id`, `owner` and `expires_at`
inputs), which are lifecycle tags for your own inventory and cleanup tooling; nothing
in the module reads them.

## SSH keys

`admin_ssh_public_key` is required. `generate_ssh_key = true` is a dev/test
convenience that generates a keypair **into Terraform state** — never use it
with shared or committed state.


# eShield-Q Gateway — Terraform modules

Deploy an eShield-Q Gateway appliance on AWS, Azure or GCP.

| Module | Cloud |
|---|---|
| [`modules/aws`](modules/aws) | AWS — three ENIs (mgmt / WAN / LAN), Elastic IPs, optional SEV-SNP |
| [`modules/azure`](modules/azure) | Azure — three NICs, Trusted Launch or Confidential VM |
| [`modules/gcp`](modules/gcp) | GCP — three NICs, optional SEV-SNP |

Each module deploys **one** appliance and owns only that appliance's resources. The
[`examples/`](examples) show the three shapes: `single-vm` (module-created network),
`byo-network` (inserted into an existing VPC/VNet), and `confidential`
(memory-encrypted).

## Using a module

Pin a release. `?ref=` is what makes a deployment reproducible — without it you
track whatever `main` happens to be:

```hcl
module "eshieldq_gateway" {
  source = "git::https://github.com/qemcorp/eshieldq-gateway-terraform.git//modules/aws?ref=v3.2.3"

  vm_name     = "eshieldq-gw-1"
  name_prefix = "eshieldq-gw-1"
  # required: the source ranges your administrators connect from
  mgmt_allowed_cidrs = ["203.0.113.4/32"]
  # ... see the module's README for its inputs
}
```

Inside this repository the examples use relative paths (`../../modules/aws`), which
is what makes them runnable in-tree.

## Versioning

**One version for the whole tree**, in [`VERSION`](VERSION). The three modules are
developed, validated and released together, so a consumer deploying multi-cloud pins
one ref rather than three.

- **Current behavior:**
  - `mgmt_allowed_cidrs` is required and has no default. Entries must be CIDRs, and a
    range that admits the whole Internet (`0.0.0.0/0`, `::/0`, or any entry wider than
    a `/8`) is refused unless `mgmt_allow_any_source = true`, which is for short-lived
    test deployments only.
  - Secure Boot is on by default for Azure gallery images and on GCP
    (`secure_boot_enabled`; AWS takes it from the AMI). On Azure and GCP, Secure Boot
    cannot change on a running instance, so changing the setting later replaces (Azure)
    or requires stopping (GCP) the VM; choose it when you first deploy.
  - The Azure Marketplace image (plan `default-access`) needs `security_type = "Standard"`
    set by the caller: Azure refuses it as `TrustedLaunch` or `ConfidentialVM`. `Standard`
    has neither Secure Boot nor a vTPM.
  - On Azure and GCP `vtpm_enabled` must stay `true` (AWS takes the vTPM from the AMI):
    the gateway seals the key of its encrypted volume to it. Azure `Standard` has no vTPM.
  - Azure `ConfidentialVM` takes `os_disk_security_encryption_type`: `VMGuestStateOnly`
    (the default, as before) or `DiskWithVMGuestState`, which has the platform encrypt
    the OS disk too (confidential OS disk encryption). The latter needs Secure Boot on
    and is not available for the production image in this release
    (`image_variant = "prod"` is refused) (3.2.0).
  - Azure `ConfidentialVM` NICs never ask for accelerated networking, which Azure
    confidential VMs do not support. `dataplane_accelerated_networking`
    is unset by default (on, except for a `ConfidentialVM`), and `true` on either
    accelerated-networking input is refused at plan for a `ConfidentialVM` (3.2.1).
  - `name_prefix` defaults to `eshieldq-gw` and every resource name derives from it.
  - On AWS the module removes every rule from the default security group of the VPC it
    creates; set `lock_down_default_security_group = false` if your identity may not
    manage default security groups.
- A release is tagged **`v<x.y.z>`**.
- Releases are `x.y.z` only — no prerelease or build metadata. GCE label values
  accept `[a-z0-9_-]{0,63}`, so a `1.0.0-rc.1+build` could not be written to the
  `sk_module_version` label and would fail at apply time and nowhere earlier.
- Deployed resources carry `sk_module_version`, so a cloud console answers "which
  module built this". On GCP dots are illegal in a label value, so the same version
  reads `1-0-0` — derived from the one source, never maintained separately. Two GCP
  caveats: networks, subnetworks, routes and firewall rules accept no labels at all,
  and `label_resources = false` (for a least-privilege identity that lacks the
  per-type setLabels permission) deliberately labels nothing — such a deployment is
  identified by its name prefix instead.

The version is baked into each module, so a deployment reports the version it was
actually built from however the module was consumed.

## Validating a deployment

```
terraform fmt -check -recursive
terraform init -backend=false && terraform validate
terraform plan
```

Every module carries plan-time preconditions for the things a cloud only rejects at
apply — exactly one image source, a machine family that supports the requested
confidential mode, vTPM where integrity monitoring needs it — so a `plan` catches
most misconfiguration before it costs you an apply.

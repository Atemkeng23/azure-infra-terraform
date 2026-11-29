# azure-infra-terraform

![Terraform](https://img.shields.io/badge/terraform-%3E%3D1.9-7B42BC)
![Azure](https://img.shields.io/badge/cloud-azure-0078D4)
![License](https://img.shields.io/badge/license-MIT-green)
[![Terraform](https://github.com/Atemkeng23/azure-infra-terraform/actions/workflows/terraform.yml/badge.svg)](https://github.com/Atemkeng23/azure-infra-terraform/actions/workflows/terraform.yml)

Azure infrastructure, written as code with Terraform, that runs the task API on a Linux VM. The code is split into reusable modules (network, VM) and into environments (dev, prod), each with its own remote state.

## Why this project

This is the fourth step of my DevOps learning path:

1. [`task-api-cicd`](https://github.com/Atemkeng23/task-api-cicd): a FastAPI app with tests and a CI pipeline.
2. [`task-api-docker`](https://github.com/Atemkeng23/task-api-docker): the same app as a scanned Docker image, published to GitHub Container Registry.
3. [`task-api-kubernetes`](https://github.com/Atemkeng23/task-api-kubernetes): that image on a local Kubernetes cluster, with a Helm chart.
4. `azure-infra-terraform` (this repository): that image on real cloud infrastructure, created and destroyed by Terraform.

No application code lives here. The VM pulls `ghcr.io/atemkeng23/task-api`, pinned to the same commit tag as the Helm chart of project 3, never `latest`.

## Status

| Item | State |
|---|---|
| Remote state in Azure Storage, with Entra ID auth and no access keys | Done |
| Virtual network with app and data subnets | Done |
| NSG: SSH and the API open only to my own IP | Done |
| Linux VM that runs the container with cloud-init, `/health` checked | Done |
| Reusable modules and separate dev and prod environments | Done |
| Monthly budget with email alerts | Done (set in the portal) |
| Dependabot for GitHub Actions and Terraform providers | Done |
| CI: `terraform fmt` and `validate` for dev and prod on every pull request | Done |
| CI: `terraform plan` on pull requests, signed in to Azure with OIDC | Done |
| CI: Trivy scan of the Terraform code, fails on CRITICAL and HIGH | Done |
| Ruleset on `main`: pull request and all five checks required | Done |
| Prod environment deployed | Not yet |
| HTTPS, load balancer, managed identity | Planned |

## Architecture

```text
Resource group  rg-taskapi-<env>
└── Virtual network  vnet-taskapi-<env>
    ├── snet-app   ── NSG: 22 and 8000 allowed from admin_cidr only
    │   └── NIC ── Linux VM (Ubuntu 24.04, Docker)
    │                └── container ghcr.io/atemkeng23/task-api:<tag>, port 8000
    │       └── Static public IP
    └── snet-data  (reserved for a future database)

Resource group  rg-tfstate   (created once by hand, not managed here)
└── Storage account ── container tfstate
    ├── dev.terraform.tfstate
    └── prod.terraform.tfstate
```

| | dev | prod |
|---|---|---|
| Address space | `10.10.0.0/16` | `10.20.0.0/16` |
| State key | `dev.terraform.tfstate` | `prod.terraform.tfstate` |
| SSH key | `~/.ssh/id_azure_dev.pub` | `~/.ssh/id_azure_dev.pub` for now, a separate key is planned |

The two networks don't overlap, so they could be peered later.

## Prerequisites

- [Terraform](https://developer.hashicorp.com/terraform/install) 1.9 or newer
- [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), signed in with `az login`
- An SSH key pair for each environment:

```powershell
ssh-keygen -t ed25519 -f $HOME\.ssh\id_azure_dev
```

- The *Storage Blob Data Contributor* role on the state storage account, because the backend uses Entra ID instead of access keys.

## Usage

Every command runs from the folder of an environment, not from the root of the repository:

```powershell
cd environments\dev

$env:ARM_SUBSCRIPTION_ID = az account show --query id -o tsv
$env:TF_VAR_admin_cidr   = "<your-public-ip>/32"

terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

Then check the API from your own machine. `Apply complete` only means that Azure created the VM: Ubuntu still has to boot, and cloud-init still has to install Docker, pull the image and start the container. That takes a few minutes, so retry until it answers:

```powershell
$url = terraform output -raw api_health_url
for ($i = 1; $i -le 20; $i++) {
  try { Invoke-RestMethod $url; break } catch { "not ready yet ($i/20)"; Start-Sleep 15 }
}
```

The answer is `status: ok`. I checked it on the dev VM, from my own IP.

**Always finish with a destroy.** Type `yes` in full: Terraform cancels on anything else, `y` included.

```powershell
terraform destroy
az group exists --name rg-taskapi-dev   # should print false
```

## Modules

| Module | Creates | Main inputs | Outputs |
|---|---|---|---|
| `modules/network` | VNet, two subnets, NSG and its association with the app subnet | `address_space`, `app_subnet_cidr`, `data_subnet_cidr`, `admin_cidr` | `vnet_name`, `app_subnet_id` |
| `modules/vm` | Static public IP, NIC, Ubuntu VM with cloud-init | `subnet_id`, `vm_size`, `ssh_public_key`, `api_image` | `public_ip`, `health_url` |

The modules only declare resources. The provider, the backend and the values live in each environment. The VM module receives the content of the SSH key, not a path, so it doesn't depend on the local disk.

## CI pipeline

`.github/workflows/terraform.yml` has three jobs. `validate` and `plan` run once for dev and once for prod.

**`security`** runs on every pull request and on every push to `main`, in parallel with `validate`. It scans the Terraform code with [Trivy](https://trivy.dev/) (`trivy config`) and fails on any CRITICAL or HIGH misconfiguration, for example a security rule open to the whole Internet. `admin_cidr` gets a documentation address, so that Trivy can evaluate the NSG rules. The action is pinned to the same commit SHA as in task-api-docker. The Trivy binary itself is pinned with `version: v0.76.2`, because the action's default (0.70.0) skipped the newest checks. The first scan found 0 issues in `environments/dev`, `environments/prod` and `modules/vm`.

**`validate`** runs on every pull request and on every push to `main`. It never connects to Azure:

1. `terraform fmt -check -recursive` fails if a file isn't formatted.
2. `terraform init -backend=false -lockfile=readonly` downloads the providers without touching the remote state. With `readonly`, it fails if the lock file would have to change.
3. `terraform validate` checks the syntax, the types and the module calls.

**`plan`** runs on pull requests only, after `validate`. It connects to the real subscription and the real remote state, then writes the plan to the job summary. A reviewer sees exactly what a merge would change before anything is applied.

The plan job signs in with **OIDC**, so no Azure secret is stored in GitHub:

- GitHub gives the job a short-lived signed token (`id-token: write`).
- The Entra ID app `gh-terraform-plan` trusts that token through a federated credential, and only for `pull_request` events of this repository.
- The client, tenant and subscription IDs are repository *variables*, not secrets: they are identifiers, not passwords.
- The app has **Reader** on the subscription and **Storage Blob Data Contributor** on the state account only. It can read and plan, but it can't create or delete a resource.
- In CI, `admin_cidr` is a documentation address (`203.0.113.10/32`), and the SSH key is generated in the job and thrown away.

`hashicorp/setup-terraform` is pinned to a commit SHA (v4.0.1), and Terraform to the same version I use locally (1.17.2). There is no `apply` in CI: applying stays a manual step on my machine.

### Proof that the scan blocks a real risk

In [pull request #12](https://github.com/Atemkeng23/azure-infra-terraform/pull/12), I deliberately opened SSH to the whole Internet (`source_address_prefix = "*"`). The `security` job failed with **AZU-0047 (CRITICAL)**, *Security group rule allows unrestricted ingress from any IP address*, and pointed at the exact line. I closed the pull request without merging it.

### Accepted risks

None at the moment. If a finding ever has to be accepted, it goes in a `.trivyignore` file at the root, with one line per check: the check ID, why the risk is acceptable, and when to review it again. An exception without a reason is hidden debt.

## Branch protection

A GitHub ruleset, `protect-main`, protects the default branch:

- every change goes through a pull request;
- the pull request can only be merged when `validate (dev)`, `validate (prod)`, `plan (dev)`, `plan (prod)` and `security` have passed;
- force pushes and deletion of `main` are blocked.

Without the ruleset, GitHub still showed pull request #12 as "Able to merge" although its `security` check had failed. The ruleset turns the checks from advice into a gate.

Even with all checks green, the CI never runs `terraform apply`. I create the infrastructure by hand, after reading the plan. This is a deliberate safety choice for this project.

## Security and cost

- **Network:** SSH and the API are reachable only from `admin_cidr`. A validation rule refuses `0.0.0.0/0`.
- **VM:** SSH key login only, password authentication disabled.
- **State:** stored in Azure, never in Git. Shared key access is disabled on the state storage account, blob versioning is on, and Terraform signs in with Entra ID.
- **Git:** `.gitignore` excludes state files, `.terraform/`, `*.tfvars` and saved plans (`tfplan`). The `.terraform.lock.hcl` files are committed, because they pin the provider versions.
- **Image:** pinned to a commit tag, so two deployments run the same code.
- **Updates:** every week, Dependabot opens pull requests for the GitHub Actions, SHA pins included, and for the azurerm provider in the lock file of each environment. The CI checks each of these pull requests before I merge it.
- **Budget:** a monthly budget of 5 € sends email alerts at 50 %, 80 % and 100 %. A budget only warns and never stops anything, so every test ends with `terraform destroy`.
- **Bootstrap:** `rg-tfstate` is not managed by this code, and `terraform destroy` never removes it. It costs a few cents a month. Delete it by hand at the very end with `az group delete -n rg-tfstate`.

## Problems I ran into

| Symptom | Cause | Fix |
|---|---|---|
| `RequestDisallowedByAzure: The selected region is currently not accepting new customers` | `westeurope` refuses new resources on this subscription | Moved to `swedencentral` |
| `InvalidRequestFormat: Cannot parse the request` on the NSG | Two security rules had the same name | Each rule has a unique name: `AllowSshFromAdmin`, `AllowApiFromAdmin` |
| `Standard_B1s` missing from `az vm list-skus` | Only B-series v2 sizes are offered in `swedencentral` | `Standard_B2ats_v2`. The `p` sizes are Arm and can't run the amd64 image. |
| `Destroy cancelled` | I typed `y` | Terraform only accepts `yes` |
| `AADSTS700213: No matching federated identity record found` in the CI plan | GitHub now sends an OIDC subject with numeric IDs, `repo:Atemkeng23@<owner-id>/azure-infra-terraform@<repo-id>:pull_request`, not the plain name | Created the federated credential with the exact subject shown in the error |
| `Error acquiring the state lock` | Two `terraform plan` ran at the same time | Wait for the other run instead of forcing the lock |
| `No state file was found!` after the refactor | I ran Terraform from the repository root | Run it from `environments/<env>` |
| `Invoke-RestMethod`: unable to connect, right after `apply` | cloud-init was still installing Docker and pulling the image | Wait and retry: the API answered a few minutes later |
| Prod resources would have been named `*-dev` | The variable `environment` had been renamed to `prod`, instead of its value | Keep the name `environment`, set `default = "prod"` |
| `terraform` not recognised after installing it | The terminal was opened before the install | Open a new terminal, which reloads the PATH |
| A `tfplan` file was about to be committed | `.gitignore` didn't cover saved plans | Added `tfplan` and `*.tfplan` |

## Repository structure

```text
.
├── modules/
│   ├── network/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   └── vm/
│       ├── main.tf
│       ├── variables.tf
│       ├── outputs.tf
│       └── cloud-init.yaml.tftpl
├── environments/
│   ├── dev/
│   │   ├── backend.tf
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   ├── versions.tf
│   │   └── .terraform.lock.hcl
│   └── prod/
│       └── (same files)
├── .github/
│   ├── workflows/terraform.yml
│   └── dependabot.yml
├── .gitignore
├── LICENSE
└── README.md
```

## What I learned

- The Terraform workflow: `init`, `plan -out`, `apply` of the saved plan, `destroy`.
- Why the state matters, why it goes in a remote backend with locking, and why it never goes in Git.
- How to authenticate to the backend with Entra ID instead of a storage key.
- How to restrict an NSG to one IP, and how to validate inputs so a mistake can't open everything.
- How cloud-init turns a fresh VM into a running container at first boot.
- How modules and environments avoid copy-paste. Moving resources into a module changes their address in the state: on live infrastructure, `moved` blocks avoid a destroy and recreate.
- Why cloud costs need guards: a budget, a pinned VM size, and a destroy after every test.
- How to sign in from CI to Azure with OIDC, so no secret is stored in GitHub.
- How a security scanner and a branch ruleset work together: the scan finds the risk, the ruleset makes sure nobody can merge it anyway.

## License

Released under the MIT License, see [LICENSE](LICENSE).

# azure-infra-terraform

[![Terraform](https://github.com/Atemkeng23/azure-infra-terraform/actions/workflows/terraform.yml/badge.svg)](https://github.com/Atemkeng23/azure-infra-terraform/actions/workflows/terraform.yml)
![Terraform](https://img.shields.io/badge/terraform-azurerm-7B42BC)
![Azure](https://img.shields.io/badge/cloud-azure-0078D4)
![License](https://img.shields.io/badge/license-MIT-green)

Azure infrastructure written as code with Terraform. The code is split into reusable modules and into separate dev and prod environments, the state is stored remotely, and a CI pipeline validates, plans and scans every change without storing any cloud secret.

## Why this project

This is the fourth step of my DevOps learning path:

1. [`task-api-cicd`](https://github.com/Atemkeng23/task-api-cicd): a FastAPI app with tests and a CI pipeline.
2. [`task-api-docker`](https://github.com/Atemkeng23/task-api-docker): the same app as a scanned Docker image, published to GitHub Container Registry.
3. [`task-api-kubernetes`](https://github.com/Atemkeng23/task-api-kubernetes): that image on a local Kubernetes cluster, with a Helm chart.
4. `azure-infra-terraform` (this repository): that image on a real cloud VM, created by Terraform.

This project is about infrastructure as code. The network and the virtual machine are described in files that can be reviewed, versioned and rebuilt in minutes. I destroy them after each session to keep the cost near zero. The VM runs `ghcr.io/atemkeng23/task-api`, pinned to the same commit tag as the Helm chart of project 3, never `latest`.

## Status

| Item | State |
|---|---|
| Remote state in Azure Storage (versioned, Entra ID auth, no access keys) | Done |
| `network` module (VNet, subnets, NSG restricted to my IP) | Done |
| `vm` module (Ubuntu VM, SSH key only, cloud-init running the Docker image) | Done |
| `dev` and `prod` environments with separate state and address ranges | Done, dev deployed and tested, prod validated and planned only |
| CI: format check, init and validate | Done |
| CI: `terraform plan` on pull requests with OIDC | Done |
| CI: Trivy misconfiguration scan | Done |
| Dependabot for GitHub Actions and Terraform providers | Done |
| Ruleset on `main`: pull request and all five checks required | Done |
| Automated `apply` from the pipeline | Not planned: apply stays manual, after reviewing the plan |

## Architecture

```text
Resource group rg-taskapi-<env>
└── Virtual network 10.x.0.0/16
    ├── snet-app   10.x.1.0/24  ── NSG: SSH and API port open to my IP only
    │     └── Linux VM ── static public IP ── cloud-init ── Docker ── task-api container (port 8000)
    └── snet-data  10.x.2.0/24  (reserved)

Resource group rg-tfstate (created once by hand, not managed here)
└── Storage account ── container tfstate
    ├── dev.terraform.tfstate
    └── prod.terraform.tfstate
```

`dev` uses `10.10.0.0/16` and `prod` uses `10.20.0.0/16`, so the two networks could be peered later. Each environment has its own state file, so an incident on one never touches the other.

## Repository structure

```text
.
├── modules/
│   ├── network/          # VNet, subnets, NSG and its association
│   └── vm/               # public IP, NIC, Linux VM, cloud-init template
├── environments/
│   ├── dev/              # backend, versions, variables, module calls, outputs, lock file
│   └── prod/
├── .github/
│   ├── workflows/terraform.yml
│   └── dependabot.yml
├── .gitignore
├── CHANGELOG.md
├── LICENSE
└── README.md
```

## Prerequisites

- Terraform 1.9 or newer, the Azure CLI signed in with `az login`, an SSH key pair, and an Azure subscription.
- A storage account for the remote state, created once outside Terraform (see below), with the *Storage Blob Data Contributor* role on it.

## Remote state bootstrap

The state storage can't be created by the code that uses it, so I created it once with the Azure CLI:

```powershell
az group create -n rg-tfstate -l swedencentral
az storage account create -n <unique-name> -g rg-tfstate -l swedencentral --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false --allow-shared-key-access false
az storage account blob-service-properties update --account-name <unique-name> -g rg-tfstate --enable-versioning true
az storage container create --name tfstate --account-name <unique-name> --auth-mode login
```

Shared key access is disabled: Terraform reaches the state with my Azure identity (`use_azuread_auth`), so there is no access key to leak. Versioning keeps the previous versions of the state.

## Usage

Every command runs from the folder of an environment, not from the root of the repository:

```powershell
cd environments/dev
$env:ARM_SUBSCRIPTION_ID = az account show --query id -o tsv
$env:TF_VAR_admin_cidr = "$((curl.exe -4 -s https://api.ipify.org).Trim())/32"
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

`Apply complete` only means that Azure created the VM. Ubuntu still has to boot, and cloud-init still has to install Docker, pull the image and start the container. That takes a few minutes, so retry until the API answers:

```powershell
$url = terraform output -raw api_health_url
for ($i = 1; $i -le 20; $i++) {
  try { Invoke-RestMethod $url; break } catch { "not ready yet ($i/20)"; Start-Sleep 15 }
}
```

On dev, the answer was `status: ok`, from my own IP.

**Always finish with `terraform destroy`**, and type `yes` in full, because Terraform cancels on anything else. The VM and the static public IP are billed while they exist.

## Security choices

- **No secrets in the repository.** State files, saved plans and `.tfvars` files are ignored by Git. My IP address goes through an environment variable and is never committed.
- **Least privilege on the network.** SSH and the API port are open only to `admin_cidr`. The variable refuses anything that isn't an IPv4 CIDR, including `0.0.0.0/0`.
- **SSH key only.** Password authentication is disabled on the VM.
- **OIDC instead of stored credentials.** The CI gets a short-lived token from Azure. The trust covers only this repository and only pull request runs. The identity `gh-terraform-plan` has `Reader` on the subscription and `Storage Blob Data Contributor` on the state account, nothing more. It can plan, but it can't create or delete a resource.
- **Pinned versions.** The third-party actions are pinned to a full commit SHA, Trivy to v0.76.2, Terraform to 1.17.2 in CI, and the providers through the lock files. Dependabot proposes the updates.
- **Misconfiguration scan.** Trivy fails the pipeline on any HIGH or CRITICAL finding in the Terraform code.
- **Branch protection.** The `protect-main` ruleset only lets a change into `main` through a pull request whose five checks have passed. Force pushes and deletion of `main` are blocked.

### Proof that the scan blocks a real risk

In [pull request #12](https://github.com/Atemkeng23/azure-infra-terraform/pull/12), I deliberately opened SSH to the whole Internet (`source_address_prefix = "*"`). The `security` job failed with **AZU-0047 (CRITICAL)**, *Security group rule allows unrestricted ingress from any IP address*, and pointed at the exact line. I closed the pull request without merging it. GitHub still showed it as "Able to merge" before the ruleset existed: the ruleset turns the checks from advice into a gate.

### Accepted risks

None at the moment, so there is no `.trivyignore` file. If a finding ever has to be accepted, it goes in a `.trivyignore` at the root, with one line per check: the check ID, why the risk is acceptable, and when to review it again.

## CI pipeline

`.github/workflows/terraform.yml` runs on every pull request and on every push to `main`:

1. **`validate`** (dev and prod): `terraform fmt -check -recursive`, `init -backend=false` with a read-only lock file, and `validate`.
2. **`plan`** (dev and prod, pull requests only): signs in to Azure with OIDC, plans against the real remote state, and writes the plan to the job summary. In CI, `admin_cidr` is a documentation address (`203.0.113.10/32`), and the SSH key is generated in the job and thrown away.
3. **`security`**: Trivy configuration scan of the whole repository.

The pipeline never applies changes. Applying stays a manual step after reading the plan, a deliberate safety choice for this project.

## Costs

Everything here exists only for short sessions, and I destroy it afterwards. The network resources are free, and the VM is a small burstable size (`Standard_B2ats_v2`). A monthly budget of 5 € on the subscription sends email alerts at 50 %, 80 % and 100 %. A budget only warns, it never stops anything, hence the destroy after every test. The only permanent resource is the small state storage account. At the end of November 2026, the spend for the month was about 0.01 €.

When I archive this project, three things have to be removed by hand, because Terraform doesn't manage them: the `rg-tfstate` resource group, the Entra ID app `gh-terraform-plan`, and its role assignments. The CI plan depends on that app, so it stays as long as the pipeline runs.

## Lessons learned

| Symptom | Cause | Fix |
|---|---|---|
| `The selected region is currently not accepting new customers` | `westeurope` refused new storage accounts for my subscription | Moved to `swedencentral` |
| `Standard_B1s` missing from `az vm list-skus` | Only B-series v2 sizes exist in Sweden Central | `Standard_B2ats_v2`. The `p` sizes are Arm and can't run the amd64 image. |
| `InvalidRequestFormat: Cannot parse the request` on the NSG | Two security rules had the same name | One unique name per rule |
| A first `apply` stopped halfway | One resource was refused | Normal: Terraform records what exists, so fixing the cause and re-running resumes where it stopped |
| `# forces replacement` on the resource group | Its region can't change in place | Accepted, it was empty. Moving resources into modules also changes their addresses, which `moved` blocks handle on live infrastructure. |
| `Destroy cancelled` | I typed `y` | Terraform only accepts `yes` |
| `Error acquiring the state lock` | Two plans ran at the same time | Wait for the other run, never force the lock |
| `No state file was found!` after the refactor | Terraform was run from the repository root | Run it from `environments/<env>` |
| Prod resources would have been named `*-dev` | The variable `environment` had been renamed, not its value | Keep the name, set `default = "prod"` |
| `Invoke-RestMethod`: unable to connect right after `apply` | cloud-init was still installing Docker | Wait and retry |
| `AADSTS700213: No matching federated identity record found` | GitHub sends an OIDC subject with numeric owner and repository IDs | Federated credential with the exact subject from the error |
| `-lockfile=readonly` risk in CI | The lock file was created on Windows | Record the Linux hashes too, with `terraform providers lock -platform=linux_amd64 -platform=windows_amd64` |
| Trivy skipped its newest checks | The action's default Trivy version was old | Pin `version: v0.76.2` |

Validation rules turn a late Azure error into a clear message at `plan` time. I now check region and size availability before writing the code.

## License

Released under the MIT License, see [LICENSE](LICENSE).

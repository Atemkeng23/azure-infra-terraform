# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [1.0.0] - 2026-11-29

### Added
- Remote Terraform state in Azure Storage with versioning and Entra ID authentication, no access keys.
- `network` module: virtual network, subnets and NSG restricted to the admin IP, with input validation.
- `vm` module: Ubuntu VM with SSH key only, running the task API image through cloud-init.
- `dev` and `prod` environments with separate state files and address ranges.
- CI: Terraform format check, init and validate on both environments.
- CI: `terraform plan` on pull requests using OIDC, with no stored cloud secret.
- CI: Trivy misconfiguration scan, with the action pinned to a commit SHA and Trivy pinned to v0.76.2.
- Dependabot for GitHub Actions and Terraform providers.
- Project README, changelog and MIT license.

### Changed
- azurerm provider upgraded from 4.81.0 to 5.15.0.

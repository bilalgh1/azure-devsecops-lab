# Azure DevSecOps Lab

Deploy a small containerized application on Azure with **no stored secrets**,
**100 % Terraform** infrastructure and a CI/CD pipeline that **blocks security issues before production**.

> Work in progress.

## Roadmap

| Phase | Content | Status |
|---|---|---|
| 0 | Cost control, workstation, resource providers | ✅ |
| 1 | Terraform foundation: remote state, Key Vault, registry, Log Analytics, Azure Policy | ✅ |
| 2 | GitHub Actions with OIDC federation (no secrets), least-privilege role | ✅ |
| 3 | Application: minimal non-root image, managed identity reading Key Vault | ✅ |
| 4 | DevSecOps pipeline: Gitleaks, Semgrep, Checkov, Trivy, SBOM, approval before apply | ✅ |
| 5 | Detection and incident simulations | 🔄 |
| 6 | Documentation and teardown | ⏳ |

## Documentation

- [01 - Bootstrap and Terraform foundation](docs/01-bootstrap-and-foundation.md)
- [02 - Pipeline identity with OIDC](docs/02-pipeline-identity-oidc.md)
- [03 - Application](docs/03-application.md)
- [04 - DevSecOps pipeline](docs/04-devsecops-pipeline.md)
- [05 - Detection and incidents](docs/05-detection-and-incidents.md)

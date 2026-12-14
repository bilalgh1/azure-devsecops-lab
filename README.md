# Azure DevSecOps Lab

Deploy a containerized application on Azure with **no stored secrets**, **100 % Terraform** infrastructure,
and a CI/CD pipeline that **blocks security issues before production**, then **detects** what happens outside of it.

Built as a hands-on cloud security lab: every control was deployed, then tested with a realistic attack simulation.

> **Status: completed.** All Azure resources were destroyed at the end of the lab ([doc 06](docs/06-teardown.md));
> the workflows are disabled. The code, the pipeline history and the documentation remain as the record of the work.

## Results at a glance

| Area | Result |
|---|---|
| Secrets | **0 secret stored** anywhere: GitHub Actions use OIDC federation, the app uses a managed identity to read Key Vault |
| Least privilege | 4 identities, each with only what it needs (read-only plan, approval-gated apply, push-only build, read-only app) |
| Guardrails | Azure Policy: resources allowed in France Central only (tested: deployment to Brazil South **denied**) |
| Pipeline gates | Gitleaks, Semgrep, Checkov, Trivy: **4/4 simulated issues blocked or detected** |
| Supply chain | Actions pinned to commit SHA, scanner binaries SHA-256 verified, SBOM for every image, Dependabot |
| Detection | Daily drift detection + Activity Log alerts (privilege escalation alert received by email in about 3 minutes) |
| Real incidents solved | 7, all documented (OIDC subject, line endings, Trivy findings, Reader vs `listSecrets`, permanent drift, email verification, test feature on free subscriptions) |

## Architecture

```mermaid
flowchart LR
    dev[Developer] -->|pull request| gh[GitHub<br/>branch protection]
    gh --> scans[Security scans<br/>Gitleaks - Semgrep - Checkov]
    scans --> build[Build image<br/>Trivy gate + SBOM]
    build -->|push - build identity| acr[(Container Registry)]
    scans --> plan[terraform plan<br/>read-only identity]
    plan -->|manual approval| apply[terraform apply<br/>apply identity]
    apply --> ca[Container Apps]
    ca -->|managed identity - AcrPull| acr
    ca -->|managed identity - Secrets User| kv[(Key Vault)]
    ca --> law[(Log Analytics)]
    drift[Daily drift detection] -.->|read-only plan| ca
    al[Activity Log alerts] -.->|email| owner[Security owner]
    policy[Azure Policy<br/>France Central only] -.-> ca
```

| Layer | Folder | Applied by | Content |
|---|---|---|---|
| Bootstrap | (CLI, doc 01) | Admin, once | Terraform state storage (no shared keys, versioning, soft delete) |
| Platform | `infra/platform` | Admin | Policies, pipeline identities and their rights, alerts |
| App | `infra/app` | Pipeline, after approval | Key Vault, registry, logs, Container Apps, app identity |

The pipeline cannot change its own rights or remove the guardrails: the account that uses a privilege
is not the one that grants it (same idea as Active Directory tiering).

## Phases

| Phase | Content | Doc |
|---|---|---|
| 0-1 | Cost control, remote state, Terraform foundation, location policy | [01](docs/01-bootstrap-and-foundation.md) |
| 2 | GitHub Actions with OIDC federation, two identities (plan / apply), constrained role assignment (ABAC) | [02](docs/02-pipeline-identity-oidc.md) |
| 3 | Flask app, hardened image, Container Apps, managed identity reading Key Vault | [03](docs/03-application.md) |
| 4 | DevSecOps pipeline, Trivy gate, SBOM, supply chain hardening, documented exceptions | [04](docs/04-devsecops-pipeline.md) |
| 5 | Drift detection, security alerts, branch protection, 4 attack simulations | [05](docs/05-detection-and-incidents.md) |
| 6 | Teardown | [06](docs/06-teardown.md) |

## Accepted risks

Lab constraints (free subscription, no VNet, Basic registry) are written next to the code as
`#checkov:skip=<check>:<reason>` with their compensating controls, and summarized in [doc 04](docs/04-devsecops-pipeline.md#4-first-checkov-run-and-decisions).
An accepted risk is a decision that can be reviewed, not an oversight.

## What I would add in production

- Private endpoints and VNet integration (Key Vault, registry, Container Apps), Premium registry
- Microsoft Sentinel: correlate alerts, tune out the known pipeline identities, raise severity
- Defender for Cloud plans (containers, Key Vault) on top of the pipeline scans
- Base image pinned by digest, signed images (Cosign) and admission control
- Separate subscriptions per environment (dev / prod) with the same pipeline

## Stack

Azure (Container Apps, Container Registry, Key Vault, Log Analytics, Azure Monitor, Azure Policy, managed identities) ·
Terraform · GitHub Actions (OIDC) · Docker · Python/Flask · Gitleaks · Semgrep · Checkov · Trivy · Dependabot

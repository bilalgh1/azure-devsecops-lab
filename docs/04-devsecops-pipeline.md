# 04 - DevSecOps pipeline: scans, gates and supply chain

## Goal

Make the pipeline **check security automatically** and **block** a change before it reaches production:
a leaked secret, a vulnerable pattern in the code, a dangerous Terraform setting or a vulnerable image.

## 1. Pipeline overview

```text
 pull request or push on main
   └─ security-scans : Gitleaks (secrets) -> Semgrep (SAST) -> Checkov (IaC)     ── fails = stop
        └─ build (main only) : docker build -> Trivy (blocking) -> SBOM -> push  ── fails = image never pushed
             └─ plan  : read-only identity
                  └─ manual approval (environment "production")
                       └─ apply : apply identity
```

| Tool | What it looks for | When | Blocks on |
|---|---|---|---|
| **Gitleaks** | Secrets (keys, passwords, tokens) | First, on the **whole Git history** | Any finding |
| **Semgrep** | Insecure code patterns (SAST) in `app/` | Before the build | Any finding (`--error`) |
| **Checkov** | Misconfigurations in Terraform, Dockerfile and workflows | Before the build | Any finding not explicitly accepted |
| **Trivy** | Known vulnerabilities in the built image (OS packages + Python libraries) | After `docker build`, **before `docker push`** | `HIGH` or `CRITICAL` with an available fix |

Why this order:

- The cheapest checks run first (*shift left*): no time is spent building an image from code that leaks a secret.
- Trivy runs **between build and push**: a vulnerable image never reaches the registry, so it can never be deployed.
- Gitleaks scans the **full history** (`fetch-depth: 0`): a secret removed in a later commit is still readable in the old one.

## 2. Blocking policy

Blocking on everything makes teams bypass the tools. The rules here:

- **Secrets, SAST, IaC:** any finding blocks, unless it is an **accepted risk documented in the code** (see section 4).
- **Image vulnerabilities:** only `HIGH`/`CRITICAL` **with a fix available** (`--ignore-unfixed`) block.
  A vulnerability without a fix cannot be remediated by the team; it is visible in the SBOM and re-checked at every build.

## 3. Software supply chain

The March 2026 compromise of `aquasecurity/trivy-action` showed the risk: attackers force-pushed
malicious code to almost all version **tags** of the action, and every pipeline using `@<tag>` ran a credential stealer.

Controls applied here:

| Control | Implementation |
|---|---|
| Actions pinned to a **commit SHA** | `actions/checkout@3d3c42e…`, `azure/login@a641126…`… (a tag can be moved, a commit SHA cannot) |
| No third-party scanner action | Gitleaks and Trivy binaries downloaded from their official releases, **SHA-256 verified** before execution |
| Pinned tool versions | Semgrep, Checkov, Python dependencies, Terraform providers (lock file) |
| Updates without losing pinning | Dependabot (`.github/dependabot.yml`) opens a PR for each new version; the PR goes through the same scans |
| SBOM | CycloneDX inventory of every image, stored as a build artifact: when a new CVE appears, we know in minutes whether we are affected |

Remaining improvement: pin the base image by digest (`python:3.13-slim@sha256:…`) instead of a tag.

## 4. First Checkov run and decisions

The first Checkov run reported **13 Terraform findings and 1 Dockerfile finding**. Each was either fixed or accepted with a written reason.

### Fixed

| Check | Finding | Fix |
|---|---|---|
| `CKV_AZURE_110`, `CKV_AZURE_42` | Key Vault purge protection disabled | `purge_protection_enabled = true`. A deleted vault (and its secrets) can always be recovered during the retention period. Irreversible setting, no cost. |
| `CKV_DOCKER_2` | No `HEALTHCHECK` in the Dockerfile | `HEALTHCHECK` calling `/health` |

### Accepted risks (documented exceptions)

Written as `#checkov:skip=<check>:<reason>` comments **next to the resource**: the reason is reviewed with the code,
versioned, and visible to anyone reading it.

| Resource | Checks | Reason | Compensating controls |
|---|---|---|---|
| Key Vault | `CKV_AZURE_109`, `CKV_AZURE_189`, `CKV2_AZURE_32` (network ACL, public access, private endpoint) | No VNet in the lab: Container Apps (consumption, no VNet integration) reach the vault over its public endpoint | RBAC-only access, read-only role for the app, audit logs in Log Analytics. Production: private endpoint |
| Container registry | `CKV_AZURE_139`, `164`, `165`, `166`, `167`, `233`, `237` | Premium SKU features (about 45 EUR/month) | Trivy scan before push, push restricted to the build identity, admin user disabled, pulls by managed identity |
| Container registry | `CKV_AZURE_163` (registry scanning) | Requires Defender for Containers | Every image is scanned by Trivy in the pipeline |

An accepted risk is a **decision**, not an oversight: it names the risk, the reason and the compensating controls,
and it can be challenged in a pull request like any other change.

## 5. First Trivy run: the gate blocked the image

The first run of the new pipeline stopped at **Image scanning (Trivy, blocking)**.
Gitleaks, Semgrep and Checkov passed; the image was built but **never pushed**, and plan/apply were skipped.

| Layer | Findings (all HIGH, all with a fix) | Origin |
|---|---|---|
| Debian 13 OS packages | 9: `libc6`/`libc-bin` (glibc), `openssl`/`libssl3t64`, `libzstd1` | Security updates released after the `python:3.13-slim` image was built |
| Python packages | 5: `urllib3 2.7.0`, `msgpack 1.1.2`, `setuptools 70.3.0` | Libraries **vendored inside pip** in the base image. The app's own dependencies (Flask, Azure SDK, urllib3 2.8.0…) had **0** vulnerabilities |

**Fix (Dockerfile, runtime stage):**

- `apt-get update && apt-get upgrade -y`: apply the pending Debian security updates;
- `pip uninstall pip` and remove `ensurepip`: pip is only needed to **install** dependencies (build stage),
  not to **run** the app. Removing it removes its vendored libraries and their vulnerabilities, and an attacker
  in the container can no longer install tools with it.

**Lessons:**

- A "clean" application can ship in a vulnerable image: most findings came from the base image, not from our code.
- The best fix is often to **remove** what is not needed at runtime (smaller attack surface), not only to upgrade it.
- The gate worked as designed: the vulnerable image never reached the registry, so it could not be deployed.

## 6. Second run: the read-only identity could not refresh the container app

With the image fixed, Trivy passed, the image was pushed with its SBOM, then **Plan** failed:

```text
AuthorizationFailed: the client ... does not have authorization to perform action
'Microsoft.App/containerApps/listSecrets/action' over scope '.../containerApps/ca-devsecops-app'
```

**Cause:** to refresh a container app, the Terraform provider calls `listSecrets`, even when the app has no secret.
The built-in **Reader** role deliberately excludes this action, since secrets are sensitive.
The phase 3 run had passed only because the container app did not exist yet when the plan ran.

**Fix (platform layer, applied by an admin):** a **custom role** with this single action, assignable only on
`rg-devsecops-lab`, assigned to the plan identity (`infra/platform/plan-refresh-role.tf`).
The plan identity stays read-only everywhere else; giving it Contributor would have been far broader than needed.

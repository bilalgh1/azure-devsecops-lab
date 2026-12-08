# 03 - Application: container, managed identity and Key Vault

## Goal

Deploy a small web application on Azure that pulls its image from the private registry
and reads a Key Vault secret **without any password** in the code, the configuration or the pipeline.

## 1. Deployment flow

```text
 push on main
   ├─ build : build identity (AcrPush)    -> docker build + push  acr/devsecops-app:<commit SHA>
   ├─ plan  : read-only identity          -> terraform plan with the new image tag
   ├─ manual approval (environment "production")
   └─ apply : apply identity              -> terraform apply -> new revision of the container app
```

| Step | Who | How |
|---|---|---|
| Build identity `id-github-build` (AcrPush on the registry) | Human admin | `infra/platform` |
| Secret `demo-api-key` | Human admin | `az keyvault secret set` (never through Terraform) |
| Image build and push | Pipeline | `build` job |
| App identity, roles, Container Apps | Pipeline | `infra/app`, after approval |

## 2. The application (`app/`)

A 40-line Flask app, on purpose: the subject of the lab is the secure delivery, not the app.

| Endpoint | Returns |
|---|---|
| `/` | Name, version (image tag) and status |
| `/health` | Liveness probe |
| `/secret-check` | Whether the secret could be read, and its length. **Never its value.** Errors only show the exception type. |

## 3. The image (`app/Dockerfile`)

| Control | Why |
|---|---|
| `python:3.13-slim` base | Fewer packages, fewer vulnerabilities |
| Multi-stage build | Installation tooling stays in the build stage |
| Non-root user (UID 10001) | A compromised app is not root in the container |
| Pinned dependency versions | Reproducible builds, no surprise upgrade |
| Tag = Git commit SHA | Every running image maps to an exact commit |

## 4. Identities and rights of the app

| Right | Role | Scope | What it cannot do |
|---|---|---|---|
| Pull its image | `AcrPull` | Registry | Push or replace an image |
| Read the secret | `Key Vault Secrets User` | Key Vault | Create, change or delete a secret |

- The app uses a **user-assigned managed identity**, created *before* the container app with its roles.
  With a system-assigned identity, the identity would only exist once the app is created,
  so the first image pull would happen before the `AcrPull` role exists.
- The pipeline is allowed to create these two role assignments thanks to the **ABAC condition** of doc 02
  (only `AcrPull`, `Key Vault Secrets User` and `Key Vault Secrets Officer` can be assigned).
- The build identity can **push** images but cannot touch anything else (no state, no Key Vault).

## 5. Why the secret is not created by Terraform

Everything Terraform manages is written to the state, in clear text.
A secret created with `azurerm_key_vault_secret` would end up in the state file.
The secret is created once by an admin; Terraform only knows its **name** (`SECRET_NAME`).

## 6. Container Apps settings

| Setting | Value | Why |
|---|---|---|
| Ingress | External, HTTPS only (`allow_insecure_connections = false`) | No clear-text HTTP |
| Registry authentication | Managed identity | No registry password (the registry admin user is disabled) |
| Scaling | 0 to 1 replica | No cost when idle |
| Resources | 0.25 vCPU, 0.5 GiB | Smallest size, inside the monthly free grant |
| Logs | Log Analytics workspace | Central logs for phase 5 |

## 7. Result

The first `deploy` run built the image, planned `5 to add` (app identity, `AcrPull`, `Key Vault Secrets User`,
Container Apps environment, container app) and applied after manual approval.

```text
GET /              {"app":"azure-devsecops-lab","status":"ok","version":"acrdevsecopsy5ew9.azurecr.io/devsecops-app:40b426793bb09892a90aaeab9d10ce1d3e7558c5"}
GET /health        {"status":"healthy"}
GET /secret-check  {"length":36,"read":true,"secret":"demo-api-key"}
```

- The app pulled its image from the private registry and read the Key Vault secret with its managed identity:
  no password exists in the code, the configuration, the pipeline or the Terraform state.
- The secret value never appears: only its length (36 characters, a GUID) proves it was read.
- The `version` field is the commit SHA of the deployed code: during an incident, it tells exactly
  which commit is running, what changed since the previous version, and which image to roll back to.

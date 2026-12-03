# 02 - Pipeline identity with OIDC (no secrets)

## Goal

Let GitHub Actions deploy the infrastructure **without any stored credential**,
with the smallest possible permissions, and without letting the pipeline change its own rights.

## 1. Two Terraform layers

| Layer | Folder | Content | Applied by |
|---|---|---|---|
| Platform | `infra/platform` | Location policies, pipeline identities, their role assignments | A human admin, from a workstation |
| App | `infra/app` | Resource group, Key Vault, registry, Log Analytics (and later the application) | The GitHub Actions pipeline |

**Why:** if the pipeline managed the policies and its own role assignments, a compromised pipeline
could remove the guardrails or grant itself more rights. This is the same idea as AD tiering:
the account that uses a privilege must not be the one that grants it.

The two location policies were first created by the app layer. They were moved without being destroyed:

- `infra/app/moved.tf`: `removed` blocks with `destroy = false` (removed from the app state only);
- `infra/platform/policy.tf`: `import` blocks (adopted by the platform state).

## 2. Workload identity federation

No client secret exists. At each run:

1. GitHub issues a short-lived OIDC token describing the run: repository, branch or environment.
2. Azure checks the token against the **federated credentials** of the identity (issuer, audience, **subject**).
3. If everything matches, Azure returns an access token valid for about one hour.

The **subject** is the key control: a token from another repository, another branch or a fork is refused.

## 3. Two identities, two privilege levels

| Identity | Trusted subject(s) | Rights |
|---|---|---|
| `id-github-plan` | `repo:bilalgh1/azure-devsecops-lab:pull_request`<br>`repo:bilalgh1/azure-devsecops-lab:ref:refs/heads/main` | **Reader** on `rg-devsecops-lab` + state access |
| `id-github-apply` | `repo:bilalgh1/azure-devsecops-lab:environment:production` | **Contributor** + **constrained RBAC Administrator** on `rg-devsecops-lab` + state access |

- A pull request can only produce a plan: it can never change anything.
- The apply identity only trusts the `production` environment, which requires a **manual approval** in GitHub.
- Both are user-assigned managed identities in `rg-platform-lab`, a resource group the pipeline has no rights on.

### Constrained role assignment rights

`Contributor` cannot assign roles, but the application will need a few assignments
(e.g. `AcrPull` for its managed identity). Instead of `Owner` or `User Access Administrator`,
the apply identity gets **Role Based Access Control Administrator** with an ABAC **condition**:
it can only assign or remove `AcrPull`, `Key Vault Secrets User` and `Key Vault Secrets Officer`.
It can never grant `Owner`, `Contributor` or `User Access Administrator`.

### State access

Both identities get `Storage Blob Data Contributor` (read/write the state and take the lock)
and `Reader` on the state storage account only.

### Provider registration

The pipeline has no subscription-level rights, so the app provider is configured with
`resource_provider_registrations = "none"`: providers were registered once by an admin (doc 01).

## 4. GitHub configuration

- **Environment** `production`: required reviewer, deployment limited to the `main` branch.
- **Actions secrets**: `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `AZURE_CLIENT_ID_PLAN`,
  `AZURE_CLIENT_ID_APPLY`, `ADMIN_OBJECT_ID`.
  These are identifiers, not credentials: without a valid GitHub OIDC token they grant nothing.
  They are stored as secrets only so that GitHub **masks them in the public logs**.

## 5. Workflow (`.github/workflows/terraform.yml`)

| Trigger | Job | Identity |
|---|---|---|
| Pull request | `fmt` + `validate` + `plan` | plan (read-only) |
| Push on `main` | `plan`, then `apply` after manual approval | plan, then apply |

Other hardening:

- `permissions: contents: read, id-token: write` (least privilege for the GitHub token);
- `concurrency` group: two Terraform runs never touch the state at the same time.

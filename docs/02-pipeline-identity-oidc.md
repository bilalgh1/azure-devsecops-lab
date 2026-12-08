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

## 5. Workflow (`.github/workflows/terraform.yml`, renamed `deploy.yml` in phase 3)

| Trigger | Job | Identity |
|---|---|---|
| Pull request | `fmt` + `validate` + `plan` | plan (read-only) |
| Push on `main` | `plan`, then `apply` after manual approval | plan, then apply |

Other hardening:

- `permissions: contents: read, id-token: write` (least privilege for the GitHub token);
- `concurrency` group: two Terraform runs never touch the state at the same time.

## 6. Issues met and fixed

### 6.1 `AADSTS700213`: no matching federated identity record

The first run failed at `terraform init`:

```text
AADSTS700213: No matching federated identity record found for presented assertion subject
'repo:bilalgh1@247796562/azure-devsecops-lab@1480692272:ref:refs/heads/main'
```

| | Subject |
|---|---|
| Presented by GitHub | `repo:bilalgh1@247796562/azure-devsecops-lab@1480692272:ref:refs/heads/main` |
| Expected by Azure | `repo:bilalgh1/azure-devsecops-lab:ref:refs/heads/main` |

GitHub now includes the **immutable numeric IDs** of the owner and of the repository in the OIDC subject.
Azure compares subjects as exact strings, so the federation was refused, which is the expected behaviour.

**Why it matters:** a repository *name* can be reused. If the repository were deleted or renamed,
someone could create a repository with the same name and request tokens for the same subject (*repo-jacking*).
Numeric IDs are never reassigned: the trust now targets this exact repository.

**Fix:** `github_repository = "bilalgh1@247796562/azure-devsecops-lab@1480692272"` in `infra/platform/variables.tf`
(3 federated credentials updated in place).

Note: the subject depends on what **triggered** the run, not on the identity used:
a push on `main` presents `ref:refs/heads/main`, a pull request presents `pull_request`,
and a job bound to an environment presents `environment:production`.

### 6.2 Unexpected replacement of a role assignment (line endings)

A `plan` on the platform layer wanted to **replace** the constrained RBAC Administrator assignment,
although it had not been modified. Every line of the ABAC condition appeared as removed and re-added, with identical text.

**Cause:** a PowerShell `Get-Content | Set-Content` edit rewrote `identity.tf` with Windows line endings (CRLF).
The condition heredoc then contained extra `\r` characters, so Azure saw a different condition.
A Windows workstation and the Linux runner would have kept disagreeing on the same file.

**Fix:**

- file converted back to LF;
- `.gitattributes` with `* text=auto eol=lf`: Git now enforces LF for every file, on every OS.

**Lesson:** always read the plan before applying. An unexpected `must be replaced` is a stop signal.

## 7. Result

First successful run: the plan job authenticated with the read-only identity and found `No changes`;
the apply job waited for manual approval, then authenticated with the apply identity. No secret is stored anywhere.

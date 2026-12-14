# 05 - Detection and incident simulations

## Goal

Prevention is not enough: when something changes **outside the pipeline**, or when an attacker
tries to gain privileges, it must be **seen**. Then each control is tested with a realistic simulation.

## 1. Detection controls

| Control | What it detects | Where |
|---|---|---|
| **Daily drift detection** | Any difference between the Azure resources and the code (change made in the portal, with the CLI, or by an attacker) | `.github/workflows/drift.yml`, read-only identity, `terraform plan -detailed-exitcode` |
| **Activity Log alerts** (email) | Role assignment created or deleted, policy assignment deleted, federated credential created or changed | `infra/platform/alerts.tf` |
| **Branch protection** | Direct pushes to `main`; merges while the scans or the plan fail | GitHub ruleset on `main` |

### Why these four alerts

| Operation | Attack it reveals |
|---|---|
| `roleAssignments/write` | Privilege escalation, or a backdoor account given rights |
| `roleAssignments/delete` | Removal of a legitimate admin, or cleanup of traces |
| `policyAssignments/delete` | A guardrail removed before deploying forbidden resources (e.g. crypto-mining VMs in another region) |
| `federatedIdentityCredentials/write` | **Persistence**: trust added for an attacker's repository, which can then obtain Azure tokens without any secret |

Known noise: the pipeline itself creates role assignments for the app identity. In a real SOC, alerts caused
by the pipeline identities would be tuned (suppressed or lowered) and the others escalated.

The alert email is personal data: it is passed with `TF_VAR_alert_email` and never committed.

## 2. Permanent drift found and fixed

The phase 4 plan showed an unexpected third change: Terraform wanted to remove the `Consumption`
workload profile of the Container Apps environment. Azure adds this profile by default; it was not in the code,
so **every** plan would have shown it.

A plan that always shows changes trains people to stop reading it, and a real malicious change would go unnoticed.
Fix: `lifecycle { ignore_changes = [workload_profile] }` on the environment, with the reason written next to it.

The next plan revealed the same issue one level down: the container app itself was placed by Azure on the
`Consumption` profile (`workload_profile_name = "Consumption" -> null`). Fixed by declaring
`workload_profile_name = "Consumption"` explicitly: when the real value is known and stable,
describing it in the code is better than ignoring it.
Daily drift detection only makes sense once the normal plan is **empty**.

## 3. Simulation 1: manual change in the portal (drift)

| Time | Event | Result |
|---|---|---|
| 12:29 | Baseline `drift-detection` run | 🟢 no drift |
| 12:33 | Tag `modified-by = manual-change` added on `ca-devsecops-app` in the portal, then `drift-detection` | 🔴 **drift detected** |
| 12:38 | Remediation through the pipeline (`deploy`, manual run) | plan: `- "modified-by" = "manual-change" -> null`, applied after approval |
| 14:17 | New `drift-detection` run | 🟢 compliant again |

```text
# azurerm_container_app.app will be updated in-place
  ~ tags = {
      - "modified-by" = "manual-change" -> null
Plan: 0 to add, 1 to change, 0 to destroy.
Error: Drift detected: Azure resources differ from the code.
```

**Investigation:** the Activity Log of the container app showed the change was *initiated by* a **human account**,
not by one of the pipeline identities. Legitimate changes always come from `id-github-apply`, after a reviewed
commit and an approval. A change signed by a human in the portal bypasses review, scans and Git history:
in a real environment, the next questions are "was there a change request?" and, if not, "is this account compromised?"
(sign-in logs: country, IP, MFA).

**Remediation principle:** the code is the source of truth. The fix was not a manual undo but a pipeline run,
so the correction itself is reviewed, approved and traced.

## 4. Simulation 2: privilege escalation (role assignment)

Scenario: an attacker with admin access gives **Contributor** on `rg-devsecops-lab` to the app identity,
so that a future compromise of the app gives full control of the resource group.

```powershell
az role assignment create --assignee-object-id $APPID --assignee-principal-type ServicePrincipal --role Contributor --scope $RGID
```

**Drift detection does not see it**, and this is expected: Terraform only compares the resources declared in its code.
It sees *changes* to what it manages, but it is blind to *new* resources created next to it.
This is why drift detection is complemented by Activity Log alerts, which see a dangerous **operation** whatever the resource.

**Result:** `alert-role-assignment-created` fired in Azure Monitor within minutes, then
`alert-role-assignment-deleted` when the assignment was removed (the incident response).
Email received about 3 minutes after the role assignment.

### Why the first emails never arrived

1. The first apply used a placeholder address: a notification that nobody receives is not a control.
2. Azure Monitor now requires each email receiver to be **verified with a one-time code** (valid 30 minutes)
   before it receives notifications. Until then, alerts fire but no email is sent.
3. The portal **Test action group** button kept failing with a generic error. The Activity Log of the action group
   gave the real reason: operation `CreateNotifications`, error `Conflict`, **"Free subscription not supported"**.
   The test feature is unavailable on free subscriptions; real alert emails are not affected.

**Lesson:** test every link of the chain separately (event logged → rule fired → email delivered),
and read the Activity Log when a portal error message is vague.

### Noise and tuning

Activity Log alerts have no configurable severity (they show as `Sev4`), and the pipeline itself creates
role assignments for the app identity. In a SOC, alerts caused by the known pipeline identities would be
suppressed or lowered, and the others escalated as high severity.

## 5. Branch protection

A GitHub ruleset `protect-main` (no bypass, not even for the repository owner):

- direct pushes to `main` are refused: every change goes through a **pull request**;
- a pull request can only be merged if **`Security scans (secrets, code, IaC)`** and **`Plan (read-only identity)`** pass;
- deletion and force-push of `main` are blocked.

Without it, the scans below would only be warnings: anyone could push around them.

## 6. Simulation 3: secret committed in the code

Branch `sim/leaked-secret`: a (random, fake) API key hard-coded in `app/settings.py`, pull request #1.

```text
Finding:  PAYMENT_API_KEY = "REDACTED"
RuleID:   generic-api-key
File:     app/settings.py
Commit:   416ede8...
leaks found: 1
```

- `Security scans` failed at the **first step** (Gitleaks); Semgrep and Checkov did not even run.
- Build, Plan and Apply were **skipped**: no image built, nothing deployed.
- The pull request **could not be merged** (required check failed).
- Gitleaks **redacts** the value in the public log and gives the exact commit.

Real response: the secret stays in the Git history of the branch even if the line is deleted,
so the key is **revoked and rotated** at the provider, then read from Key Vault through the managed identity
(as the app already does). The branch was deleted and the pull request closed.

## 7. Simulation 4: dangerous infrastructure change

Branch `sim/acr-admin`: `admin_enabled = true` on the container registry, pull request #2.

```text
Check: CKV_AZURE_137: "Ensure ACR admin account is disabled"
  FAILED for resource: azurerm_container_registry.lab
  File: /infra/app/main.tf:71-90
```

| Step | Result | Why |
|---|---|---|
| Gitleaks | ✅ | No secret: it is a setting, not a key |
| Semgrep | ✅ | No Python change |
| **Checkov** | ❌ | Reads the Terraform code **before** anything changes in Azure |
| Build / Plan / Apply | skipped | The pipeline stops at the first failed control |

The registry admin user is a **shared username and password** with full access to the images:
it bypasses the managed identity model (no rotation, no way to know who uses it).
It was blocked before the change existed in Azure (*shift left*).

## 8. Summary

| # | Simulated attack | Control | Result |
|---|---|---|---|
| 1 | Manual change in the portal | Daily drift detection | Detected, author identified in the Activity Log, fixed through the pipeline |
| 2 | Privilege escalation (Contributor on the app identity) | Activity Log alert | Email in about 3 minutes, role removed |
| 3 | Secret in the code | Gitleaks + branch protection | Pull request blocked |
| 4 | Dangerous Terraform setting | Checkov + branch protection | Pull request blocked |

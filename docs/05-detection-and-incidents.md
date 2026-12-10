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

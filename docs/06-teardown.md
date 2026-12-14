# 06 - Teardown

## Goal

Delete every resource before the end of the free credit, in an order that never leaves
an orphan resource or a state file without its infrastructure.

## 1. Order

```text
1. Platform layer  (infra/platform)  terraform destroy, by an admin
2. App layer       (infra/app)       terraform destroy, by an admin
3. Bootstrap       (rg-tfstate-lab)  az group delete, last: it holds both state files
4. GitHub          disable the workflows (the identities no longer exist)
```

Why this order:

- The platform code **reads** app resources (`data` sources: the app resource group and the registry) to grant
  rights on them. If the app layer were destroyed first, the platform layer could not even be planned.
  Destroying the platform first only removes the pipeline identities and their rights; the app keeps running
  until its own destroy.
- The state storage is deleted **last**: deleting it first would lose the state, and Terraform would no longer
  know what to destroy.
- The destroy is run by a human admin, not by the pipeline: the pipeline has no destroy job on purpose.

## 2. Key Vault and purge protection

Purge protection was enabled in phase 4 (Checkov `CKV_AZURE_110`). A deleted vault therefore **cannot be purged**:
it stays soft-deleted for 7 days, then disappears. The provider is configured with
`purge_soft_delete_on_destroy = false` so that the destroy does not try (and fail) to purge it.
A soft-deleted vault costs nothing.

## 3. Commands

See the results section below for the actual output.

```powershell
# 1. Platform layer
cd infra\platform
$env:ARM_SUBSCRIPTION_ID = az account show --query id -o tsv
$env:TF_VAR_alert_email  = "<alert email>"
terraform plan -destroy -out destroy.tfplan
terraform apply destroy.tfplan

# 2. App layer
cd ..\app
$env:TF_VAR_admin_object_id = az ad signed-in-user show --query id -o tsv
$env:TF_VAR_app_image       = terraform output -raw app_image
terraform plan -destroy -out destroy.tfplan
terraform apply destroy.tfplan

# 3. Bootstrap
az group delete -n rg-tfstate-lab --yes

# 4. Check
az group list -o table
```

## 4. Results

| Step | Result |
|---|---|
| Platform layer | `Apply complete! Resources: 0 added, 0 changed, 26 destroyed.` |
| App layer | `Apply complete! Resources: 0 added, 0 changed, 12 destroyed.` |
| Bootstrap | `rg-tfstate-lab` deleted (state storage, last) |
| Key Vault | Soft-deleted, purged automatically after 7 days (purge protection) |
| GitHub | `deploy` and `drift-detection` workflows disabled; ruleset kept (pull request required), required status checks removed since the plan can no longer run without Azure |

### Order mistake caught before running it

The first version of this document destroyed the app layer first. Reviewing it before the teardown showed
that the platform code reads app resources through `data` sources: with the app layer gone, the platform layer
could not even be planned. The order was reversed before anything was destroyed.

### Check the plan, even for a destroy

Each destroy plan was read before applying, and its resource count compared with the code:
the platform plan showed **26** resources while 27 were expected. The difference came from a counting error
(10 role assignments, not 11), not from a missing resource, but the check is what matters:
a destroy that removes more, or less, than expected is a stop signal.

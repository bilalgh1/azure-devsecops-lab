# 06 - Teardown

## Goal

Delete every resource before the end of the free credit, in an order that never leaves
an orphan resource or a state file without its infrastructure.

## 1. Order

```text
1. App layer       (infra/app)       terraform destroy, by an admin
2. Platform layer  (infra/platform)  terraform destroy, by an admin
3. Bootstrap       (rg-tfstate-lab)  az group delete, last: it holds both state files
4. GitHub          disable the workflows (the identities no longer exist)
```

Why this order:

- The app layer depends on the platform layer (pipeline identities have roles on the app resource group).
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
# 1. App layer
cd infra\app
$env:ARM_SUBSCRIPTION_ID     = az account show --query id -o tsv
$env:TF_VAR_admin_object_id  = az ad signed-in-user show --query id -o tsv
$env:TF_VAR_app_image        = terraform output -raw app_image
terraform plan -destroy -out destroy.tfplan
terraform apply destroy.tfplan

# 2. Platform layer
cd ..\platform
$env:TF_VAR_alert_email = "<alert email>"
terraform plan -destroy -out destroy.tfplan
terraform apply destroy.tfplan

# 3. Bootstrap
az group delete -n rg-tfstate-lab --yes

# 4. Check
az group list -o table
```

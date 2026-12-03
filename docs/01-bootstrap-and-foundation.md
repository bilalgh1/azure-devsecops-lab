# 01 - Bootstrap and Terraform foundation

## Goal

Prepare the Azure subscription and deploy the lab foundation with Terraform:
a resource group, a Log Analytics workspace, a Key Vault, a container registry,
and location guardrails with Azure Policy.

## 1. Cost control first

- Free account: USD 200 credit, valid 30 days.
- A monthly budget of USD 30 was created with alerts at 50 %, 80 % and 100 % of actual spend.
- No expensive resources (VMs, Bastion, firewalls). Everything is destroyed at the end of the lab.

## 2. Workstation

Tools installed with `winget`: Azure CLI, Terraform, Git, VS Code.

**Issue:** `az login` failed with `DLL load failed while importing pymsalruntime: an application control policy has blocked this file`.
Windows application control (Smart App Control) blocked the DLL used by the Windows authentication broker (WAM).

**Fix:** keep the protection on and make the CLI use the browser flow instead of the broker:

```powershell
az config set core.enable_broker_on_windows=false
az login
```

## 3. Resource providers

On a new subscription, the first `az storage account create` failed with a misleading
`SubscriptionNotFound` error. The cause: the `Microsoft.Storage` resource provider was not registered.

```powershell
az provider register --namespace Microsoft.Storage --wait
az provider register --namespace Microsoft.KeyVault --wait
az provider register --namespace Microsoft.ContainerRegistry --wait
az provider register --namespace Microsoft.App --wait
az provider register --namespace Microsoft.OperationalInsights --wait
az provider register --namespace Microsoft.Insights --wait
```

## 4. Bootstrap: the Terraform state backend

Terraform needs somewhere to store its state *before* it can create anything (chicken-and-egg problem).
This storage account is therefore the only resource created by hand.

The state file is sensitive: it can contain secrets in clear text. It is protected as follows:

| Control | Setting | Why |
|---|---|---|
| No anonymous access | `--allow-blob-public-access false` | The state can never be exposed through a public URL |
| No shared keys | `--allow-shared-key-access false` | No account key that could leak: access requires an Entra ID identity and an RBAC role |
| Encryption in transit | `--https-only true`, `--min-tls-version TLS1_2` | |
| Recovery | Blob versioning + 7-day soft delete | A corrupted or deleted state can be restored |
| Locking | Native blob lease used by Terraform | Two concurrent `apply` runs cannot corrupt the state |

```powershell
az group create -n rg-tfstate-lab -l francecentral --tags project=devsecops-lab
$SA = "sttfstate$(Get-Random -Minimum 10000 -Maximum 99999)"
az storage account create -n $SA -g rg-tfstate-lab -l francecentral --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2 --https-only true --allow-blob-public-access false --allow-shared-key-access false
az storage account blob-service-properties update --account-name $SA -g rg-tfstate-lab --enable-versioning true --enable-delete-retention true --delete-retention-days 7
```

### Control plane vs data plane

Even as **Owner** of the subscription, I could not write blobs. Owner covers the *control plane*
(managing the storage account), not the *data plane* (reading and writing its content).
A data role is required:

```powershell
$ME   = az ad signed-in-user show --query id -o tsv
$SAID = az storage account show -n $SA -g rg-tfstate-lab --query id -o tsv
az role assignment create --assignee $ME --role "Storage Blob Data Contributor" --scope $SAID
az storage container create -n tfstate --account-name $SA --auth-mode login
```

### Accepted risk

The storage account network access stays open (`defaultAction: Allow`), because GitHub-hosted
runners use changing IP addresses. The risk is reduced by the absence of shared keys and anonymous access:
a valid Entra ID identity with a data role is still required.

## 5. Terraform foundation (`infra/`, now split into `infra/app` and `infra/platform`, see doc 02)

| File | Content |
|---|---|
| `versions.tf` | Provider versions and remote backend (Entra ID authentication) |
| `main.tf` | Resource group, Log Analytics, Key Vault (RBAC mode + audit logs), container registry (admin user disabled) |
| `policy.tf` | Azure Policy at subscription level: resources and resource groups allowed in France Central only |
| `outputs.tf` | Names of the created resources |

No identifier or secret is committed: the subscription ID and the admin object ID are passed as environment variables.

```powershell
cd infra
$env:ARM_SUBSCRIPTION_ID   = az account show --query id -o tsv
$env:TF_VAR_admin_object_id = az ad signed-in-user show --query id -o tsv
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Result: `Apply complete! Resources: 9 added`. A second `plan` returns
`No changes. Your infrastructure matches the configuration.`: no drift.

Note: re-applying an already applied plan file fails with `Saved plan is stale`.
This is a safety feature: Terraform refuses a plan built on a state that has changed since.

## 6. Guardrail test

Simulating the classic attack scenario (crypto-mining VMs created in a remote region):

```powershell
az group create -n rg-test-bresil -l brazilsouth
```

```text
(RequestDisallowedByPolicy) Resource 'rg-test-bresil' was disallowed by policy.
policyAssignmentName: allowed-locations-rg
policyDefinitionEffect: Deny
location: brazilsouth  NotIn  [francecentral]
```

The request is denied **before** anything is created: even a compromised identity with
Contributor rights cannot deploy outside France Central.

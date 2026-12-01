param(
    [Parameter(Mandatory = $true)]
    [string]$SubscriptionId,

    [Parameter(Mandatory = $true)]
    [ValidatePattern("^[a-z0-9]{3,24}$")]
    [string]$StorageAccountName,

    [Parameter(Mandatory = $true)]
    [ValidatePattern("^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$")]
    [string]$InitialAccessIp,

    [string]$Location = "eastus2",
    [string]$ResourceGroupName = "agentcore-tfstate-rg"
)

$ErrorActionPreference = "Stop"

$currentSubscription = az account show --query id --output tsv
if ($LASTEXITCODE -ne 0) {
    throw "Azure CLI is not authenticated. Run az login, then retry."
}

az account set --subscription $SubscriptionId
if ($LASTEXITCODE -ne 0) {
    throw "Unable to select subscription $SubscriptionId."
}

$selectedSubscription = az account show --query id --output tsv
if ($selectedSubscription -ne $SubscriptionId) {
    throw "The selected Azure subscription does not match the requested subscription."
}

Write-Host "This creates a resource group and a restricted storage account for sensitive Terraform state."
$confirmation = Read-Host "Type CREATE to continue in subscription $SubscriptionId"
if ($confirmation -cne "CREATE") {
    throw "State bootstrap cancelled."
}

az group create --name $ResourceGroupName --location $Location --output none
if ($LASTEXITCODE -ne 0) {
    throw "Failed to create the Terraform state resource group."
}

az storage account create `
    --name $StorageAccountName `
    --resource-group $ResourceGroupName `
    --location $Location `
    --sku Standard_GRS `
    --kind StorageV2 `
    --https-only true `
    --min-tls-version TLS1_2 `
    --allow-blob-public-access false `
    --allow-shared-key-access false `
    --public-network-access Enabled `
    --output none
if ($LASTEXITCODE -ne 0) {
    throw "Failed to create the Terraform state storage account."
}

az storage account network-rule update `
    --resource-group $ResourceGroupName `
    --account-name $StorageAccountName `
    --default-action Deny `
    --output none
if ($LASTEXITCODE -ne 0) {
    throw "Failed to deny non-allowlisted network access to the state account."
}

az storage account network-rule add `
    --resource-group $ResourceGroupName `
    --account-name $StorageAccountName `
    --ip-address $InitialAccessIp `
    --output none
if ($LASTEXITCODE -ne 0) {
    throw "Failed to allow the supplied IP to access the state account."
}

$signedInUserObjectId = az ad signed-in-user show --query id --output tsv
if ($LASTEXITCODE -ne 0) {
    throw "Unable to resolve the signed-in user. Run this bootstrap as an interactive Entra user with permission to assign roles."
}

$storageId = az storage account show `
    --resource-group $ResourceGroupName `
    --name $StorageAccountName `
    --query id `
    --output tsv
if ($LASTEXITCODE -ne 0) {
    throw "Unable to retrieve the Terraform state account resource ID."
}

az role assignment create `
    --assignee-object-id $signedInUserObjectId `
    --assignee-principal-type User `
    --role "Storage Blob Data Contributor" `
    --scope $storageId `
    --output none
if ($LASTEXITCODE -ne 0) {
    throw "Failed to grant the signed-in user access to the state blob container."
}

Start-Sleep -Seconds 30

az storage account blob-service-properties update `
    --resource-group $ResourceGroupName `
    --account-name $StorageAccountName `
    --enable-versioning true `
    --output none
if ($LASTEXITCODE -ne 0) {
    throw "Failed to enable state blob versioning."
}

az storage container create `
    --account-name $StorageAccountName `
    --name tfstate `
    --auth-mode login `
    --output none
if ($LASTEXITCODE -ne 0) {
    throw "Failed to create the private Terraform state container. Ensure your identity has Storage Blob Data Contributor."
}

Write-Host ""
Write-Host "Terraform state storage is ready. Save these non-secret values in the Azure DevOps pipeline library:"
Write-Host "TFSTATE_RESOURCE_GROUP=$ResourceGroupName"
Write-Host "TFSTATE_STORAGE_ACCOUNT=$StorageAccountName"
Write-Host "TFSTATE_CONTAINER=tfstate"
Write-Host "Storage account resource ID: $storageId"
Write-Host "Add the private agent's fixed outbound IP to the storage firewall and grant its service connection Storage Blob Data Contributor."

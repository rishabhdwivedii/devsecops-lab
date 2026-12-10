param(
  [string]$SubscriptionId = '9326c161-cc02-406d-9619-75945a01f932',
  [string]$TenantId = 'a432c79c-cc86-480c-bf38-b91aa2042841',
  [string]$ResourceGroup = 'rg-devsecops-lab',
  [string]$Location = 'centralindia',
  [string]$Suffix = (Get-Random -Minimum 1000 -Maximum 9999)
)

$ErrorActionPreference = 'Stop'
$kv = "kv-devsecops-$Suffix"
$web = "app-devsecops-$Suffix"

if ((az account show --query tenantId -o tsv 2>$null) -ne $TenantId) { az login --tenant $TenantId | Out-Null }
az account set --subscription $SubscriptionId
az group create -n $ResourceGroup -l $Location | Out-Null
az deployment group create -g $ResourceGroup -f "$PSScriptRoot\..\infra\main.bicep" `
  -p keyVaultName=$kv webAppName=$web | Out-Null

Write-Host "Key Vault: $kv"
Write-Host "Web App:   $web"
Write-Host "Next: create the ADO variable group 'devsecops-lab-secrets' (secret var api-key) and, for the optional deploy stage, an ARM service connection."

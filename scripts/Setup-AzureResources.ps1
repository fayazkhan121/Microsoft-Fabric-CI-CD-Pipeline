<#
.SYNOPSIS
    Sets up Azure resources required for Fabric CI/CD.

.DESCRIPTION
    This script helps set up the necessary Azure resources including:
    - Service Principal
    - Role assignments
    - Key Vault (optional)
    - Resource groups

.PARAMETER SubscriptionId
    Azure subscription ID

.PARAMETER ResourceGroupName
    Resource group name (will be created if it doesn't exist)

.PARAMETER ServicePrincipalName
    Name for the Service Principal

.PARAMETER CreateKeyVault
    Whether to create an Azure Key Vault for secrets

.EXAMPLE
    .\Setup-AzureResources.ps1 -SubscriptionId "sub-guid" -ResourceGroupName "fabric-cicd-rg" -ServicePrincipalName "Fabric-CICD-SP"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$SubscriptionId,
    
    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName,
    
    [Parameter(Mandatory = $true)]
    [string]$ServicePrincipalName,
    
    [Parameter(Mandatory = $false)]
    [switch]$CreateKeyVault
)

$ErrorActionPreference = "Stop"

Write-Host "=========================================="
Write-Host "Azure Resources Setup for Fabric CI/CD"
Write-Host "=========================================="

try {
    # Check if logged in
    Write-Host "`n[1/5] Checking Azure login..." -ForegroundColor Cyan
    $account = az account show 2>$null
    if (-not $account) {
        Write-Host "Please login to Azure..." -ForegroundColor Yellow
        az login
    }
    Write-Host "✓ Logged in to Azure" -ForegroundColor Green

    # Set subscription
    Write-Host "`n[2/5] Setting subscription..." -ForegroundColor Cyan
    az account set --subscription $SubscriptionId
    $sub = az account show --subscription $SubscriptionId | ConvertFrom-Json
    Write-Host "✓ Using subscription: $($sub.name)" -ForegroundColor Green

    # Create resource group
    Write-Host "`n[3/5] Creating resource group..." -ForegroundColor Cyan
    $rg = az group show --name $ResourceGroupName --subscription $SubscriptionId 2>$null
    if (-not $rg) {
        az group create --name $ResourceGroupName --location "East US 2"
        Write-Host "✓ Resource group created: $ResourceGroupName" -ForegroundColor Green
    }
    else {
        Write-Host "✓ Resource group already exists: $ResourceGroupName" -ForegroundColor Green
    }

    # Create Service Principal
    Write-Host "`n[4/5] Creating Service Principal..." -ForegroundColor Cyan
    $sp = az ad sp list --display-name $ServicePrincipalName --query "[0]" | ConvertFrom-Json
    
    if (-not $sp) {
        $spOutput = az ad sp create-for-rbac --name $ServicePrincipalName --skip-assignment
        $sp = $spOutput | ConvertFrom-Json
        Write-Host "✓ Service Principal created" -ForegroundColor Green
    }
    else {
        Write-Host "✓ Service Principal already exists" -ForegroundColor Green
        # Get existing credentials
        $spCreds = az ad sp credential list --id $sp.id --query "[0]" | ConvertFrom-Json
        if (-not $spCreds) {
            Write-Warning "Service Principal exists but no credentials found. Creating new secret..."
            $newSecret = az ad sp credential reset --id $sp.id --query "password" -o tsv
            $sp = @{
                appId = $sp.appId
                password = $newSecret
            }
        }
        else {
            $sp = @{
                appId = $sp.appId
                password = "*** (use existing secret or reset)"
            }
        }
    }

    Write-Host "`nService Principal Details:" -ForegroundColor Cyan
    Write-Host "  Client ID (appId): $($sp.appId)" -ForegroundColor Yellow
    Write-Host "  Client Secret: $($sp.password)" -ForegroundColor Yellow
    Write-Host "  Tenant ID: $($sub.tenantId)" -ForegroundColor Yellow

    # Assign Fabric Administrator role
    Write-Host "`nAssigning Fabric Administrator role..." -ForegroundColor Cyan
    $roleAssignment = az role assignment create `
        --assignee $sp.appId `
        --role "Fabric Administrator" `
        --scope "/subscriptions/$SubscriptionId" `
        2>$null
    
    if ($roleAssignment) {
        Write-Host "✓ Fabric Administrator role assigned" -ForegroundColor Green
    }
    else {
        Write-Warning "Role assignment may have failed or already exists. Please verify manually."
    }

    # Create Key Vault (optional)
    if ($CreateKeyVault) {
        Write-Host "`n[5/5] Creating Key Vault..." -ForegroundColor Cyan
        $keyVaultName = "$ResourceGroupName-kv".ToLower() -replace '[^a-z0-9-]', ''
        
        $kv = az keyvault show --name $keyVaultName --resource-group $ResourceGroupName 2>$null
        if (-not $kv) {
            az keyvault create `
                --name $keyVaultName `
                --resource-group $ResourceGroupName `
                --location "East US 2" `
                --sku standard
            
            # Grant Service Principal access to Key Vault
            az keyvault set-policy `
                --name $keyVaultName `
                --spn $sp.appId `
                --secret-permissions get list set
            
            Write-Host "✓ Key Vault created: $keyVaultName" -ForegroundColor Green
            
            # Store secrets in Key Vault
            Write-Host "Storing secrets in Key Vault..." -ForegroundColor Cyan
            az keyvault secret set --vault-name $keyVaultName --name "ClientId" --value $sp.appId
            az keyvault secret set --vault-name $keyVaultName --name "ClientSecret" --value $sp.password
            az keyvault secret set --vault-name $keyVaultName --name "TenantId" --value $sub.tenantId
            Write-Host "✓ Secrets stored in Key Vault" -ForegroundColor Green
        }
        else {
            Write-Host "✓ Key Vault already exists: $keyVaultName" -ForegroundColor Green
        }
    }

    Write-Host "`n=========================================="
    Write-Host "Setup completed successfully!" -ForegroundColor Green
    Write-Host "=========================================="
    Write-Host "`nNext Steps:" -ForegroundColor Cyan
    Write-Host "1. Add these values to Azure DevOps Variable Groups:" -ForegroundColor Yellow
    Write-Host "   - AZURE_CLIENT_ID: $($sp.appId)" -ForegroundColor White
    Write-Host "   - AZURE_CLIENT_SECRET: $($sp.password)" -ForegroundColor White
    Write-Host "   - AZURE_TENANT_ID: $($sub.tenantId)" -ForegroundColor White
    Write-Host "   - AZURE_SUBSCRIPTION_ID: $SubscriptionId" -ForegroundColor White
    Write-Host "`n2. Grant Service Principal access to your Fabric workspaces" -ForegroundColor Yellow
    Write-Host "3. Configure workspace IDs in config files" -ForegroundColor Yellow
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Setup failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}

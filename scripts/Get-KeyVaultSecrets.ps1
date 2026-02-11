<#
.SYNOPSIS
    Retrieves secrets from Azure Key Vault for use in deployments.

.DESCRIPTION
    This script integrates with Azure Key Vault to securely retrieve secrets
    for Fabric deployments, replacing hardcoded credentials.

.PARAMETER KeyVaultName
    Azure Key Vault name

.PARAMETER SecretNames
    Array of secret names to retrieve

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.EXAMPLE
    $secrets = .\Get-KeyVaultSecrets.ps1 -KeyVaultName "fabric-kv" -SecretNames @("ClientSecret", "SqlPassword") -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$KeyVaultName,
    
    [Parameter(Mandatory = $true)]
    [string[]]$SecretNames,
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret
)

$ErrorActionPreference = "Stop"

Write-Host "=========================================="
Write-Host "Azure Key Vault Secret Retrieval"
Write-Host "Key Vault: $KeyVaultName"
Write-Host "=========================================="

try {
    # Authenticate to Azure
    Write-Host "`nAuthenticating to Azure..." -ForegroundColor Cyan
    $env:AZURE_CLIENT_ID = $ClientId
    $env:AZURE_CLIENT_SECRET = $ClientSecret
    $env:AZURE_TENANT_ID = $TenantId
    
    az login --service-principal `
        --username $ClientId `
        --password $ClientSecret `
        --tenant $TenantId | Out-Null
    
    Write-Host "✓ Authentication successful" -ForegroundColor Green

    # Retrieve secrets
    Write-Host "`nRetrieving secrets from Key Vault..." -ForegroundColor Cyan
    $secrets = @{}
    
    foreach ($secretName in $SecretNames) {
        try {
            Write-Host "  Retrieving: $secretName" -ForegroundColor Yellow
            $secretValue = az keyvault secret show `
                --vault-name $KeyVaultName `
                --name $secretName `
                --query value `
                -o tsv
            
            if ($secretValue) {
                $secrets[$secretName] = $secretValue
                Write-Host "    ✓ Retrieved successfully" -ForegroundColor Green
            }
            else {
                Write-Warning "    Secret not found or empty: $secretName"
            }
        }
        catch {
            Write-Warning "    Failed to retrieve secret $secretName : $_"
        }
    }

    Write-Host "`n=========================================="
    Write-Host "Retrieved $($secrets.Count) secret(s)" -ForegroundColor Green
    Write-Host "=========================================="

    # Return as hashtable
    return $secrets
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Failed to retrieve secrets!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    throw
}

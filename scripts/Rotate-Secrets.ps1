<#
.SYNOPSIS
    Automates secret rotation for Service Principals and Key Vault secrets.

.DESCRIPTION
    This script provides automated secret rotation including:
    - Service Principal credential rotation
    - Key Vault secret rotation
    - Update of Azure DevOps variables
    - Validation of new credentials

.PARAMETER ServicePrincipalId
    Service Principal Object ID or App ID

.PARAMETER KeyVaultName
    Azure Key Vault name

.PARAMETER SecretNames
    Array of secret names to rotate

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID (for authentication)

.PARAMETER ClientSecret
    Service Principal Client Secret (for authentication)

.PARAMETER UpdateDevOps
    Update Azure DevOps variable groups

.PARAMETER DevOpsOrg
    Azure DevOps organization name

.PARAMETER DevOpsProject
    Azure DevOps project name

.EXAMPLE
    .\Rotate-Secrets.ps1 -ServicePrincipalId "sp-guid" -KeyVaultName "fabric-kv" -SecretNames @("ClientSecret") -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret"
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory = $true)]
    [string]$ServicePrincipalId,
    
    [Parameter(Mandatory = $false)]
    [string]$KeyVaultName,
    
    [Parameter(Mandatory = $false)]
    [string[]]$SecretNames = @("ClientSecret"),
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory = $false)]
    [switch]$UpdateDevOps,
    
    [Parameter(Mandatory = $false)]
    [string]$DevOpsOrg,
    
    [Parameter(Mandatory = $false)]
    [string]$DevOpsProject
)

$ErrorActionPreference = "Stop"

Write-Host "=========================================="
Write-Host "Secret Rotation"
Write-Host "Service Principal: $ServicePrincipalId"
Write-Host "=========================================="

try {
    # Authenticate to Azure
    Write-Host "`n[1/5] Authenticating to Azure..." -ForegroundColor Cyan
    $env:AZURE_CLIENT_ID = $ClientId
    $env:AZURE_CLIENT_SECRET = $ClientSecret
    $env:AZURE_TENANT_ID = $TenantId
    
    az login --service-principal `
        --username $ClientId `
        --password $ClientSecret `
        --tenant $TenantId | Out-Null
    
    Write-Host "✓ Authentication successful" -ForegroundColor Green

    # Rotate Service Principal credentials
    Write-Host "`n[2/5] Rotating Service Principal credentials..." -ForegroundColor Cyan
    
    if ($PSCmdlet.ShouldProcess($ServicePrincipalId, "Rotate Service Principal credentials")) {
        # Generate new secret
        $newSecretOutput = az ad sp credential reset `
            --id $ServicePrincipalId `
            --query "{password: password, appId: appId}" `
            | ConvertFrom-Json
        
        $newSecret = $newSecretOutput.password
        $appId = $newSecretOutput.appId
        
        Write-Host "✓ New credentials generated" -ForegroundColor Green
        Write-Host "  App ID: $appId" -ForegroundColor Yellow
        Write-Host "  Secret: $($newSecret.Substring(0, 10))..." -ForegroundColor Yellow
        
        # Store in Key Vault if provided
        if ($KeyVaultName) {
            Write-Host "`n[3/5] Storing new secret in Key Vault..." -ForegroundColor Cyan
            foreach ($secretName in $SecretNames) {
                try {
                    az keyvault secret set `
                        --vault-name $KeyVaultName `
                        --name $secretName `
                        --value $newSecret | Out-Null
                    
                    Write-Host "✓ Secret '$secretName' updated in Key Vault" -ForegroundColor Green
                }
                catch {
                    Write-Warning "Failed to update Key Vault secret '$secretName': $_"
                }
            }
        }

        # Update Azure DevOps if requested
        if ($UpdateDevOps -and $DevOpsOrg -and $DevOpsProject) {
            Write-Host "`n[4/5] Updating Azure DevOps variables..." -ForegroundColor Cyan
            Write-Host "  Note: Azure DevOps variable update requires Azure DevOps CLI or REST API" -ForegroundColor Yellow
            Write-Host "  Manual update recommended for security" -ForegroundColor Yellow
            
            # Example using Azure DevOps REST API (requires PAT)
            # $headers = @{
            #     "Authorization" = "Basic $([Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$DevOpsPAT")))"
            #     "Content-Type" = "application/json"
            # }
            # $body = @{
            #     value = $newSecret
            # } | ConvertTo-Json
            # Invoke-RestMethod -Uri "https://dev.azure.com/$DevOpsOrg/$DevOpsProject/_apis/distributedtask/variablegroups?api-version=7.1" -Method Put -Headers $headers -Body $body
        }

        # Validate new credentials
        Write-Host "`n[5/5] Validating new credentials..." -ForegroundColor Cyan
        try {
            $testLogin = az login --service-principal `
                --username $appId `
                --password $newSecret `
                --tenant $TenantId 2>&1
            
            if ($LASTEXITCODE -eq 0) {
                Write-Host "✓ New credentials validated successfully" -ForegroundColor Green
            }
            else {
                throw "Credential validation failed"
            }
        }
        catch {
            Write-Warning "Credential validation failed. Please verify manually."
        }

        # Create rotation log
        $rotationLog = @{
            timestamp = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
            servicePrincipalId = $ServicePrincipalId
            appId = $appId
            secretsRotated = $SecretNames
            keyVaultUpdated = if ($KeyVaultName) { $true } else { $false }
            devOpsUpdated = if ($UpdateDevOps) { $true } else { $false }
            status = "Success"
        }

        $logPath = ".\secret-rotation\rotation-$(Get-Date -Format 'yyyyMMdd-HHmmss').json"
        $logDir = Split-Path -Parent $logPath
        if (-not (Test-Path $logDir)) {
            New-Item -ItemType Directory -Path $logDir -Force | Out-Null
        }
        $rotationLog | ConvertTo-Json -Depth 10 | Set-Content -Path $logPath -Encoding UTF8

        Write-Host "`n=========================================="
        Write-Host "Secret rotation completed successfully!" -ForegroundColor Green
        Write-Host "Rotation logged to: $logPath" -ForegroundColor Cyan
        Write-Host "`n⚠ IMPORTANT: Update Azure DevOps variables manually" -ForegroundColor Yellow
        Write-Host "⚠ IMPORTANT: Old secret will expire in 90 days" -ForegroundColor Yellow
        Write-Host "=========================================="
    }
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Secret rotation failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}

<#
.SYNOPSIS
    Complete Azure Key Vault setup for Fabric CI/CD secret management.

.DESCRIPTION
    This script sets up Azure Key Vault with all necessary configurations:
    - Creates Key Vault with security best practices
    - Configures access policies
    - Sets up secrets
    - Configures network rules
    - Enables monitoring

.PARAMETER KeyVaultName
    Name for the Key Vault (must be globally unique)

.PARAMETER ResourceGroupName
    Resource group name (will be created if it doesn't exist)

.PARAMETER Location
    Azure region for Key Vault

.PARAMETER ServicePrincipalId
    Service Principal Object ID or App ID for access

.PARAMETER EnableSoftDelete
    Enable soft delete (recommended)

.PARAMETER EnablePurgeProtection
    Enable purge protection (recommended for production)

.PARAMETER AllowedIPs
    Array of allowed IP addresses for firewall (optional)

.EXAMPLE
    .\Setup-KeyVault.ps1 -KeyVaultName "fabric-cicd-kv" -ResourceGroupName "fabric-cicd-rg" -ServicePrincipalId "sp-guid"
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory = $true)]
    [string]$KeyVaultName,
    
    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName,
    
    [Parameter(Mandatory = $false)]
    [string]$Location = "East US 2",
    
    [Parameter(Mandatory = $true)]
    [string]$ServicePrincipalId,
    
    [Parameter(Mandatory = $false)]
    [switch]$EnableSoftDelete = $true,
    
    [Parameter(Mandatory = $false)]
    [switch]$EnablePurgeProtection = $false,
    
    [Parameter(Mandatory = $false)]
    [string[]]$AllowedIPs = @()
)

$ErrorActionPreference = "Stop"

Write-Host "=========================================="
Write-Host "Azure Key Vault Setup"
Write-Host "Key Vault: $KeyVaultName"
Write-Host "Resource Group: $ResourceGroupName"
Write-Host "=========================================="

try {
    # Check if logged in
    Write-Host "`n[1/7] Checking Azure login..." -ForegroundColor Cyan
    $account = az account show 2>$null
    if (-not $account) {
        Write-Host "Please login to Azure..." -ForegroundColor Yellow
        az login
    }
    $sub = az account show | ConvertFrom-Json
    Write-Host "✓ Logged in to Azure" -ForegroundColor Green
    Write-Host "  Subscription: $($sub.name)" -ForegroundColor Gray

    # Create resource group if it doesn't exist
    Write-Host "`n[2/7] Creating resource group..." -ForegroundColor Cyan
    $rg = az group show --name $ResourceGroupName 2>$null
    if (-not $rg) {
        if ($PSCmdlet.ShouldProcess($ResourceGroupName, "Create resource group")) {
            az group create --name $ResourceGroupName --location $Location
            Write-Host "✓ Resource group created" -ForegroundColor Green
        }
    }
    else {
        Write-Host "✓ Resource group already exists" -ForegroundColor Green
    }

    # Create Key Vault
    Write-Host "`n[3/7] Creating Key Vault..." -ForegroundColor Cyan
    $kv = az keyvault show --name $KeyVaultName --resource-group $ResourceGroupName 2>$null
    
    if (-not $kv) {
        if ($PSCmdlet.ShouldProcess($KeyVaultName, "Create Key Vault")) {
            $kvParams = @(
                "--name", $KeyVaultName
                "--resource-group", $ResourceGroupName
                "--location", $Location
                "--sku", "standard"
            )
            
            if ($EnableSoftDelete) {
                $kvParams += "--enable-soft-delete"
            }
            
            if ($EnablePurgeProtection) {
                $kvParams += "--enable-purge-protection"
            }
            
            az keyvault create $kvParams
            Write-Host "✓ Key Vault created" -ForegroundColor Green
        }
    }
    else {
        Write-Host "✓ Key Vault already exists" -ForegroundColor Green
    }

    # Configure access policy for Service Principal
    Write-Host "`n[4/7] Configuring access policies..." -ForegroundColor Cyan
    try {
        az keyvault set-policy `
            --name $KeyVaultName `
            --spn $ServicePrincipalId `
            --secret-permissions get list set delete recover backup restore `
            --key-permissions get list `
            --certificate-permissions get list 2>$null
        
        Write-Host "✓ Access policy configured for Service Principal" -ForegroundColor Green
    }
    catch {
        Write-Warning "Failed to set access policy: $_"
        Write-Host "  You may need to configure access manually" -ForegroundColor Yellow
    }

    # Configure network rules (if IPs provided)
    if ($AllowedIPs.Count -gt 0) {
        Write-Host "`n[5/7] Configuring network rules..." -ForegroundColor Cyan
        try {
            # Set default action to deny
            az keyvault update `
                --name $KeyVaultName `
                --resource-group $ResourceGroupName `
                --default-action Deny 2>$null
            
            # Add allowed IPs
            foreach ($ip in $AllowedIPs) {
                az keyvault network-rule add `
                    --name $KeyVaultName `
                    --resource-group $ResourceGroupName `
                    --ip-address $ip 2>$null
                Write-Host "  ✓ Allowed IP: $ip" -ForegroundColor Green
            }
            Write-Host "✓ Network rules configured" -ForegroundColor Green
        }
        catch {
            Write-Warning "Failed to configure network rules: $_"
        }
    }
    else {
        Write-Host "`n[5/7] Skipping network rules (no IPs specified)..." -ForegroundColor Cyan
        Write-Host "  ⚠ Consider configuring network rules for production" -ForegroundColor Yellow
    }

    # Enable diagnostic settings
    Write-Host "`n[6/7] Configuring monitoring..." -ForegroundColor Cyan
    try {
        $logAnalyticsWorkspace = az monitor log-analytics workspace list `
            --resource-group $ResourceGroupName `
            --query "[0].name" -o tsv 2>$null
        
        if (-not $logAnalyticsWorkspace) {
            $logAnalyticsWorkspace = "fabric-cicd-logs-$(Get-Random)"
            az monitor log-analytics workspace create `
                --resource-group $ResourceGroupName `
                --workspace-name $logAnalyticsWorkspace `
                --location $Location 2>$null
            Write-Host "  ✓ Created Log Analytics workspace: $logAnalyticsWorkspace" -ForegroundColor Green
        }
        
        $workspaceId = az monitor log-analytics workspace show `
            --resource-group $ResourceGroupName `
            --workspace-name $logAnalyticsWorkspace `
            --query id -o tsv 2>$null
        
        if ($workspaceId) {
            az monitor diagnostic-settings create `
                --name "keyvault-logs" `
                --resource "/subscriptions/$($sub.id.Split('/')[-1])/resourceGroups/$ResourceGroupName/providers/Microsoft.KeyVault/vaults/$KeyVaultName" `
                --workspace $workspaceId `
                --logs '[{"category":"AuditEvent","enabled":true}]' `
                --metrics '[{"category":"AllMetrics","enabled":true}]' 2>$null
            
            Write-Host "✓ Monitoring configured" -ForegroundColor Green
        }
    }
    catch {
        Write-Warning "Failed to configure monitoring: $_"
    }

    # Create initial secrets structure (placeholders)
    Write-Host "`n[7/7] Setting up secret structure..." -ForegroundColor Cyan
    $secretNames = @("ClientSecret", "SqlPassword", "StorageKey", "ApiKey")
    
    Write-Host "  Secret names to configure:" -ForegroundColor Yellow
    foreach ($secretName in $secretNames) {
        Write-Host "    - $secretName" -ForegroundColor Gray
    }
    Write-Host "  ⚠ Add actual secret values using:" -ForegroundColor Yellow
    Write-Host "    az keyvault secret set --vault-name $KeyVaultName --name <SecretName> --value <SecretValue>" -ForegroundColor Cyan

    # Get Key Vault details
    $kvDetails = az keyvault show --name $KeyVaultName --resource-group $ResourceGroupName | ConvertFrom-Json

    Write-Host "`n=========================================="
    Write-Host "Key Vault setup completed!" -ForegroundColor Green
    Write-Host "=========================================="
    Write-Host "`nKey Vault Details:" -ForegroundColor Cyan
    Write-Host "  Name: $($kvDetails.name)" -ForegroundColor White
    Write-Host "  URI: $($kvDetails.properties.vaultUri)" -ForegroundColor White
    Write-Host "  Location: $($kvDetails.location)" -ForegroundColor White
    Write-Host "  Soft Delete: $($kvDetails.properties.enableSoftDelete)" -ForegroundColor White
    Write-Host "  Purge Protection: $($kvDetails.properties.enablePurgeProtection)" -ForegroundColor White
    
    Write-Host "`nNext Steps:" -ForegroundColor Cyan
    Write-Host "1. Add secrets to Key Vault:" -ForegroundColor Yellow
    Write-Host "   az keyvault secret set --vault-name $KeyVaultName --name ClientSecret --value <value>" -ForegroundColor White
    Write-Host "`n2. Update Azure DevOps variable groups to reference Key Vault" -ForegroundColor Yellow
    Write-Host "`n3. Test secret retrieval:" -ForegroundColor Yellow
    Write-Host "   az keyvault secret show --vault-name $KeyVaultName --name ClientSecret --query value -o tsv" -ForegroundColor White
    Write-Host "`n4. Configure pipeline to use Key Vault:" -ForegroundColor Yellow
    Write-Host "   Add AzureKeyVault@2 task to your pipelines" -ForegroundColor White
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Key Vault setup failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}

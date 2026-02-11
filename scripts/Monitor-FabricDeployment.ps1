<#
.SYNOPSIS
    Monitors Fabric deployment health and sends alerts.

.DESCRIPTION
    This script provides comprehensive monitoring of Fabric deployments including:
    - Health checks
    - Performance metrics
    - Cost tracking
    - Alert generation
    - Integration with monitoring systems

.PARAMETER WorkspaceId
    Target Fabric workspace ID

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.PARAMETER AlertWebhook
    Webhook URL for alerts (Teams, Slack, etc.)

.PARAMETER MetricsOutput
    Output format for metrics (JSON, CSV, AzureMonitor)

.EXAMPLE
    .\Monitor-FabricDeployment.ps1 -WorkspaceId "workspace-guid" -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret" -AlertWebhook "https://webhook.url"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$WorkspaceId,
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory = $false)]
    [string]$AlertWebhook,
    
    [Parameter(Mandatory = $false)]
    [ValidateSet("JSON", "CSV", "AzureMonitor")]
    [string]$MetricsOutput = "JSON"
)

$ErrorActionPreference = "Stop"

# Import helper functions
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptPath\Authenticate-Azure.ps1"

Write-Host "=========================================="
Write-Host "Fabric Deployment Monitoring"
Write-Host "Workspace ID: $WorkspaceId"
Write-Host "=========================================="

$metrics = @{
    timestamp = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
    workspaceId = $WorkspaceId
    health = "Unknown"
    metrics = @{}
    alerts = @()
}

function Send-Alert {
    param(
        [string]$Severity,
        [string]$Message,
        [object]$Details = $null
    )
    
    $alert = @{
        timestamp = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        severity = $Severity
        message = $Message
        details = $Details
    }
    
    $metrics.alerts += $alert
    
    Write-Host "[$Severity] $Message" -ForegroundColor $(switch ($Severity) {
        "Critical" { "Red" }
        "Warning" { "Yellow" }
        "Info" { "Cyan" }
        default { "White" }
    })
    
    # Send to webhook if configured
    if ($AlertWebhook) {
        try {
            $body = @{
                text = "[$Severity] Fabric Deployment Alert"
                facts = @(
                    @{ name = "Workspace"; value = $WorkspaceId }
                    @{ name = "Message"; value = $Message }
                    @{ name = "Time"; value = $alert.timestamp }
                )
            } | ConvertTo-Json
            
            Invoke-RestMethod -Uri $AlertWebhook -Method Post -Body $body -ContentType "application/json" -ErrorAction SilentlyContinue
        }
        catch {
            Write-Warning "Failed to send alert to webhook: $_"
        }
    }
}

try {
    # Authenticate to Azure
    Write-Host "`n[1/5] Authenticating to Azure..." -ForegroundColor Cyan
    $accessToken = Get-AzureAccessToken -TenantId $TenantId -ClientId $ClientId -ClientSecret $ClientSecret
    Write-Host "✓ Authentication successful" -ForegroundColor Green

    # Prepare headers for API calls
    $headers = @{
        "Authorization" = "Bearer $accessToken"
        "Content-Type" = "application/json"
    }

    # Get workspace information
    Write-Host "`n[2/5] Collecting workspace metrics..." -ForegroundColor Cyan
    $workspaceUrl = "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId"
    $workspace = Invoke-RestMethod -Uri $workspaceUrl -Method Get -Headers $headers
    
    $metrics.workspaceName = $workspace.displayName
    $metrics.workspaceState = $workspace.state
    $metrics.capacityId = $workspace.capacityId

    # Health check
    if ($workspace.state -eq "Active") {
        $metrics.health = "Healthy"
        Send-Alert -Severity "Info" -Message "Workspace is active and healthy"
    }
    else {
        $metrics.health = "Unhealthy"
        Send-Alert -Severity "Critical" -Message "Workspace state is not active: $($workspace.state)"
    }

    # Get workspace items
    Write-Host "`n[3/5] Analyzing workspace items..." -ForegroundColor Cyan
    $itemsUrl = "$workspaceUrl/items"
    $allItems = @()
    $continuationToken = $null
    
    do {
        $requestUrl = $itemsUrl
        if ($continuationToken) {
            $requestUrl += "?continuationToken=$continuationToken"
        }
        
        $response = Invoke-RestMethod -Uri $requestUrl -Method Get -Headers $headers
        $allItems += $response.value
        $continuationToken = $response.continuationToken
    } while ($continuationToken)

    $metrics.metrics.totalItems = $allItems.Count
    $itemsByType = $allItems | Group-Object -Property type
    foreach ($group in $itemsByType) {
        $metrics.metrics["items_$($group.Name)"] = $group.Count
    }

    # Performance metrics
    Write-Host "`n[4/5] Measuring performance..." -ForegroundColor Cyan
    $perfStart = Get-Date
    $testResponse = Invoke-RestMethod -Uri $workspaceUrl -Method Get -Headers $headers
    $perfDuration = (Get-Date) - $perfStart
    
    $metrics.metrics.apiResponseTimeMs = [math]::Round($perfDuration.TotalMilliseconds, 2)
    
    if ($perfDuration.TotalMilliseconds -gt 3000) {
        Send-Alert -Severity "Warning" -Message "API response time is slow: $([math]::Round($perfDuration.TotalMilliseconds))ms"
    }

    # Capacity monitoring
    Write-Host "`n[5/5] Monitoring capacity..." -ForegroundColor Cyan
    if ($workspace.capacityId) {
        $metrics.metrics.hasCapacity = $true
        Send-Alert -Severity "Info" -Message "Workspace has capacity assigned: $($workspace.capacityId)"
    }
    else {
        $metrics.metrics.hasCapacity = $false
        Send-Alert -Severity "Warning" -Message "Workspace does not have capacity assigned"
    }

    # Save metrics
    $metricsPath = ".\monitoring\metrics-$(Get-Date -Format 'yyyyMMdd-HHmmss').json"
    $metricsDir = Split-Path -Parent $metricsPath
    if (-not (Test-Path $metricsDir)) {
        New-Item -ItemType Directory -Path $metricsDir -Force | Out-Null
    }

    switch ($MetricsOutput) {
        "JSON" {
            $metrics | ConvertTo-Json -Depth 10 | Set-Content -Path $metricsPath -Encoding UTF8
        }
        "CSV" {
            $csvPath = $metricsPath -replace '\.json$', '.csv'
            $csvData = @()
            $csvData += [PSCustomObject]@{
                Timestamp = $metrics.timestamp
                WorkspaceId = $metrics.workspaceId
                Health = $metrics.health
                TotalItems = $metrics.metrics.totalItems
                ResponseTimeMs = $metrics.metrics.apiResponseTimeMs
            }
            $csvData | Export-Csv -Path $csvPath -NoTypeInformation
        }
        "AzureMonitor" {
            # In real implementation, send to Azure Monitor
            Write-Host "Azure Monitor integration not implemented" -ForegroundColor Yellow
            $metrics | ConvertTo-Json -Depth 10 | Set-Content -Path $metricsPath -Encoding UTF8
        }
    }

    Write-Host "`n=========================================="
    Write-Host "Monitoring Summary" -ForegroundColor Cyan
    Write-Host "  Health: $($metrics.health)" -ForegroundColor $(if ($metrics.health -eq "Healthy") { "Green" } else { "Red" })
    Write-Host "  Total Items: $($metrics.metrics.totalItems)" -ForegroundColor White
    Write-Host "  API Response Time: $($metrics.metrics.apiResponseTimeMs)ms" -ForegroundColor White
    Write-Host "  Alerts: $($metrics.alerts.Count)" -ForegroundColor $(if ($metrics.alerts.Count -gt 0) { "Yellow" } else { "Green" })
    Write-Host "=========================================="
    Write-Host "Metrics saved to: $metricsPath" -ForegroundColor Cyan

    # Exit with error if critical alerts
    $criticalAlerts = $metrics.alerts | Where-Object { $_.severity -eq "Critical" }
    if ($criticalAlerts) {
        Write-Host "`nCritical alerts detected!" -ForegroundColor Red
        exit 1
    }
}
catch {
    Send-Alert -Severity "Critical" -Message "Monitoring failed: $_"
    Write-Host "`n=========================================="
    Write-Host "Monitoring failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}

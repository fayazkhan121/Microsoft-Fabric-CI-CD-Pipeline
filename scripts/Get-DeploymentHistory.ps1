<#
.SYNOPSIS
    Retrieves and displays deployment history.

.DESCRIPTION
    This script provides a comprehensive view of deployment history including:
    - Deployment versions
    - Deployment status
    - Rollback points
    - Deployment metrics

.PARAMETER WorkspaceId
    Target Fabric workspace ID

.PARAMETER HistoryPath
    Path to deployment history directory

.PARAMETER Format
    Output format (Table, JSON, CSV)

.EXAMPLE
    .\Get-DeploymentHistory.ps1 -WorkspaceId "workspace-guid" -Format "Table"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$WorkspaceId,
    
    [Parameter(Mandatory = $false)]
    [string]$HistoryPath = ".\deployment-history",
    
    [Parameter(Mandatory = $false)]
    [ValidateSet("Table", "JSON", "CSV")]
    [string]$Format = "Table"
)

$ErrorActionPreference = "Stop"

Write-Host "=========================================="
Write-Host "Deployment History"
Write-Host "=========================================="

try {
    if (-not (Test-Path $HistoryPath)) {
        Write-Warning "Deployment history directory not found: $HistoryPath"
        Write-Host "No deployment history available." -ForegroundColor Yellow
        return
    }

    # Get all deployment history files
    $historyFiles = Get-ChildItem -Path $HistoryPath -Filter "*.json" | Sort-Object LastWriteTime -Descending
    
    if ($historyFiles.Count -eq 0) {
        Write-Host "No deployment history found." -ForegroundColor Yellow
        return
    }

    $deployments = @()
    
    foreach ($file in $historyFiles) {
        try {
            $deployment = Get-Content $file.FullName -Raw | ConvertFrom-Json
            $deployments += [PSCustomObject]@{
                Timestamp = $deployment.timestamp
                Version = $deployment.version
                Environment = $deployment.environment
                WorkspaceId = $deployment.workspaceId
                Status = $deployment.status
                Strategy = $deployment.strategy
                File = $file.Name
            }
        }
        catch {
            Write-Warning "Failed to parse deployment file: $($file.Name)"
        }
    }

    # Filter by workspace if provided
    if ($WorkspaceId) {
        $deployments = $deployments | Where-Object { $_.WorkspaceId -eq $WorkspaceId }
    }

    # Display results
    switch ($Format) {
        "Table" {
            Write-Host "`nDeployment History:" -ForegroundColor Cyan
            $deployments | Format-Table -AutoSize
        }
        "JSON" {
            $deployments | ConvertTo-Json -Depth 10
        }
        "CSV" {
            $csvPath = "deployment-history-$(Get-Date -Format 'yyyyMMdd-HHmmss').csv"
            $deployments | Export-Csv -Path $csvPath -NoTypeInformation
            Write-Host "History exported to: $csvPath" -ForegroundColor Green
        }
    }

    # Summary
    Write-Host "`nSummary:" -ForegroundColor Cyan
    Write-Host "  Total Deployments: $($deployments.Count)" -ForegroundColor White
    $successCount = ($deployments | Where-Object { $_.Status -eq "Success" }).Count
    $failedCount = ($deployments | Where-Object { $_.Status -eq "Failed" }).Count
    Write-Host "  Successful: $successCount" -ForegroundColor Green
    Write-Host "  Failed: $failedCount" -ForegroundColor $(if ($failedCount -gt 0) { "Red" } else { "Green" })
}
catch {
    Write-Host "`nFailed to retrieve deployment history!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    exit 1
}

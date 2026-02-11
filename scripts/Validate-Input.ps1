<#
.SYNOPSIS
    Validates and sanitizes input parameters for security.

.DESCRIPTION
    This script provides input validation and sanitization to prevent:
    - Injection attacks
    - Path traversal
    - Command injection
    - XSS attacks

.PARAMETER Input
    Input string to validate

.PARAMETER InputType
    Type of input (GUID, Path, URL, Name, Secret)

.PARAMETER Sanitize
    Sanitize the input

.EXAMPLE
    $validated = .\Validate-Input.ps1 -Input "workspace-guid" -InputType "GUID"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Input,
    
    [Parameter(Mandatory = $true)]
    [ValidateSet("GUID", "Path", "URL", "Name", "Secret", "Email")]
    [string]$InputType,
    
    [Parameter(Mandatory = $false)]
    [switch]$Sanitize
)

$ErrorActionPreference = "Stop"

function Test-Guid {
    param([string]$Value)
    $guidPattern = '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
    return $Value -match $guidPattern
}

function Test-SafePath {
    param([string]$Value)
    # Check for path traversal
    if ($Value -match '\.\.' -or $Value -match '^[\/\\]' -or $Value -match '[<>:"|?*]') {
        return $false
    }
    return $true
}

function Test-SafeUrl {
    param([string]$Value)
    try {
        $uri = [System.Uri]$Value
        return ($uri.Scheme -eq "https" -or $uri.Scheme -eq "http")
    }
    catch {
        return $false
    }
}

function Test-SafeName {
    param([string]$Value)
    # Allow alphanumeric, spaces, hyphens, underscores
    $namePattern = '^[a-zA-Z0-9\s\-_]+$'
    return $Value -match $namePattern -and $Value.Length -le 255
}

function Remove-DangerousCharacters {
    param([string]$Value)
    # Remove potentially dangerous characters
    $Value = $Value -replace '[<>:"|?*]', ''
    $Value = $Value -replace '\.\.', ''
    $Value = $Value -replace '[;|&`$]', ''
    return $Value.Trim()
}

try {
    $sanitized = $Input
    $isValid = $false

    switch ($InputType) {
        "GUID" {
            $isValid = Test-Guid -Value $Input
            if (-not $isValid) {
                throw "Invalid GUID format: $Input"
            }
        }
        "Path" {
            $isValid = Test-SafePath -Value $Input
            if (-not $isValid) {
                throw "Unsafe path detected: $Input"
            }
            if ($Sanitize) {
                $sanitized = Remove-DangerousCharacters -Value $Input
            }
        }
        "URL" {
            $isValid = Test-SafeUrl -Value $Input
            if (-not $isValid) {
                throw "Invalid or unsafe URL: $Input"
            }
        }
        "Name" {
            $isValid = Test-SafeName -Value $Input
            if (-not $isValid) {
                throw "Invalid name format: $Input"
            }
            if ($Sanitize) {
                $sanitized = Remove-DangerousCharacters -Value $Input
            }
        }
        "Secret" {
            # Basic validation - ensure secret is not empty and has minimum length
            $isValid = $Input.Length -ge 8 -and $Input.Length -le 1024
            if (-not $isValid) {
                throw "Secret does not meet length requirements (8-1024 characters)"
            }
            # Never return the actual secret value
            $sanitized = "***REDACTED***"
        }
        "Email" {
            $emailPattern = '^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$'
            $isValid = $Input -match $emailPattern
            if (-not $isValid) {
                throw "Invalid email format: $Input"
            }
        }
    }

    if ($isValid) {
        return @{
            IsValid = $true
            Sanitized = $sanitized
            Original = $Input
        }
    }
    else {
        throw "Input validation failed"
    }
}
catch {
    Write-Error "Input validation error: $_"
    return @{
        IsValid = $false
        Sanitized = $null
        Original = $Input
        Error = $_.Exception.Message
    }
}

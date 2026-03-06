<#
.SYNOPSIS
  Local runner for subscription-scope Bicep deployment (enterprise pattern).
  - Creates/updates the Resource Group via subscription-scope wrapper
  - Validates phases 1..3 first, then deploys phases 1..3 sequentially

.REQUIREMENTS
  - Azure CLI installed
  - az login completed
  - Bicep available via az bicep

USAGE
  Validate only:
    .\deploy-all.ps1 -Environment dev -Location eastus2

  Validate + Deploy:
    .\deploy-all.ps1 -Environment dev -Location eastus2 -Deploy

  Target subscription:
    .\deploy-all.ps1 -Environment dev -Location eastus2 -SubscriptionId "<subId>" -Deploy
#>

[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet("dev","uat","prd")]
  [string] $Environment,

  [Parameter(Mandatory = $true)]
  [string] $Location,

  [Parameter(Mandatory = $false)]
  [string] $SubscriptionId,

  [Parameter(Mandatory = $false)]
  [switch] $Deploy
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Assert-AzCli {
  $az = Get-Command az -ErrorAction SilentlyContinue
  if (-not $az) { throw "Azure CLI (az) not found. Install Azure CLI and try again." }
}

function Assert-AzLogin {
  $account = az account show --only-show-errors 2>$null | ConvertFrom-Json
  if (-not $account) { throw "Not logged in. Run: az login" }
}

function Select-Subscription([string] $subId) {
  if ([string]::IsNullOrWhiteSpace($subId)) { return }
  az account set --subscription $subId --only-show-errors | Out-Null
}

function Get-Paths {
  $root = (Resolve-Path ".").Path
  $templateFile = Join-Path $root "infra\main.sub.bicep"

  $paramFileName =
    if ($Environment -eq "dev") { "main.dev.bicepparam" }
    elseif ($Environment -eq "uat") { "main.uat.bicepparam" }
    else { "main.prd.bicepparam" }

  $paramFile = Join-Path $root ("infra\" + $paramFileName)

  if (-not (Test-Path $templateFile)) { throw "Template file not found: $templateFile" }
  if (-not (Test-Path $paramFile)) { throw "Param file not found: $paramFile" }

  return @{ Template = $templateFile; Params = $paramFile }
}

function Validate-Phase([int] $phase, [string] $loc, [string] $template, [string] $params) {
  Write-Host ""
  Write-Host ("VALIDATE Phase {0}" -f $phase)

  az deployment sub validate `
    --location $loc `
    --template-file $template `
    --parameters $params `
    --parameters enablePhase1=$($phase -ge 1) enablePhase2=$($phase -ge 2) enablePhase3=$($phase -ge 3) enablePhase4=$($phase -ge 4) `
    --only-show-errors | Out-Null

  Write-Host ("Phase {0} validation OK" -f $phase)
}

function Deploy-Phase([int] $phase, [string] $loc, [string] $template, [string] $params) {
  $deploymentName = ("gct-{0}-phase{1}-{2}" -f $Environment, $phase, (Get-Date -Format "yyyyMMdd-HHmmss"))

  Write-Host ""
  Write-Host ("DEPLOY Phase {0} (deployment name: {1})" -f $phase, $deploymentName)

  az deployment sub create `
    --name $deploymentName `
    --location $loc `
    --template-file $template `
    --parameters $params `
    --parameters enablePhase1=$($phase -ge 1) enablePhase2=$($phase -ge 2) enablePhase3=$($phase -ge 3) enablePhase4=$($phase -ge 4) `
    --only-show-errors | Out-Null

  Write-Host ("Phase {0} deployment OK" -f $phase)
}

# Main
Assert-AzCli
Assert-AzLogin
Select-Subscription $SubscriptionId

$paths = Get-Paths
$templateFile = $paths.Template
$paramFile = $paths.Params

Write-Host "Environment : $Environment"
Write-Host "Location    : $Location"
Write-Host "Template    : $templateFile"
Write-Host "Params      : $paramFile"
Write-Host ("Mode        : {0}" -f ($(if ($Deploy) { "DEPLOY" } else { "VALIDATE ONLY" })))

# Validate all first
Validate-Phase -phase 1 -loc $Location -template $templateFile -params $paramFile
Validate-Phase -phase 2 -loc $Location -template $templateFile -params $paramFile
Validate-Phase -phase 3 -loc $Location -template $templateFile -params $paramFile

if (-not $Deploy) {
  Write-Host ""
  Write-Host "Validation complete. No deployment executed."
  Write-Host "To deploy, run with -Deploy."
  exit 0
}

# Deploy sequentially
Deploy-Phase -phase 1 -loc $Location -template $templateFile -params $paramFile
Deploy-Phase -phase 2 -loc $Location -template $templateFile -params $paramFile
Deploy-Phase -phase 3 -loc $Location -template $templateFile -params $paramFile

Write-Host ""
Write-Host "All phases deployed successfully."
Write-Host "Note: If Phase 3 enables AFD Private Link to APIM, approve the pending request in APIM after Phase 3."

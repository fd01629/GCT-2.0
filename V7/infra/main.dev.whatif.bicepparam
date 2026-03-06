using 'main.bicep'

// ============================================================================
// GCT Dev Environment Parameters — WHAT-IF (dummy values for placeholders)
// Resource Group: rg-gct-dev-eus2-001
// ============================================================================

param environment = 'dev'
param location = 'eastus2'

// SQL — AAD-only auth
param sqlAdminPassword = readEnvironmentVariable('SQL_ADMIN_PASSWORD', 'WhatIfDummy@1234')
param sqlAadAdminObjectId = '00000000-0000-0000-0000-000000000000'
param sqlAadAdminName = 'GCT-SQL-Admins'

// Networking
param hubVnetId = '/subscriptions/29d31122-36da-45ab-b192-8d723c3454d9/resourceGroups/rg-hub-dummy/providers/Microsoft.Network/virtualNetworks/HV_HUB_TAG_SCU_PRD'
param enableDdosProtection = false

// APIM
param apimPublisherEmail = 'gct-dev-admin@fulcrumdigital.com'

// Skip governance modules — account lacks Resource Policy Contributor
param deployGovernance = false

// Tags
param tags = {
  ApplicationName: 'GCT'
  ApplicationOwner: 'GCT-Platform-Team'
  BusinessUnit: 'PDP'
  Environment: 'Development'
  SLATier: 'Tier3'
  ManagedBy: 'Bicep'
  Ticket: 'GCT-INFRA-001'
}

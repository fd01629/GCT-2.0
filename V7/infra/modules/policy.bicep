// ============================================================================
// MODULE: policy.bicep
// Phase 4 — Governance Guardrails
// Addresses: Gap #16 (Azure Policy assignments at resource group scope)
// Note: Microsoft.Security resources are in defender.bicep (subscription scope)
// ============================================================================

@description('Environment identifier')
@allowed(['dev', 'uat', 'prd'])
param environment string

@description('Primary location')
param location string

@description('Tags')
param tags object

// ============================================================================
// VARIABLES
// ============================================================================

var env = environment

// Built-in Policy Definition IDs
var policyIds = {
  // Deny public network access
  denyPublicStorageAccounts: '/providers/Microsoft.Authorization/policyDefinitions/b2982f36-99f2-4db5-8eff-283140c09693'
  denyPublicSql: '/providers/Microsoft.Authorization/policyDefinitions/1b8ca024-1d5c-4dec-8995-b1a932b41780'
  denyPublicKeyVault: '/providers/Microsoft.Authorization/policyDefinitions/405c5871-3e91-4644-8a63-58e19d68ff5b'
  denyPublicAppServices: '/providers/Microsoft.Authorization/policyDefinitions/1b5ef780-c53c-4a64-87f3-bb9c8c8094ba'

  // Require private endpoints
  requirePeStorage: '/providers/Microsoft.Authorization/policyDefinitions/6edd7eda-6dd8-40f7-810d-67160c639cd9'
  requirePeSql: '/providers/Microsoft.Authorization/policyDefinitions/7698e800-9299-47a6-b3b6-5a0fee576eed'
  requirePeKeyVault: '/providers/Microsoft.Authorization/policyDefinitions/a6abeaec-4d90-4a02-805f-6b26c4d3fbe9'

  // TLS enforcement
  requireTls12Storage: '/providers/Microsoft.Authorization/policyDefinitions/fe83a0eb-a853-422d-aff8-318a299bdb7d'
  requireTls12Sql: '/providers/Microsoft.Authorization/policyDefinitions/32e6bbec-16b6-44c2-be37-c5b672d103cf'

  // Managed Identity enforcement
  requireManagedIdentity: '/providers/Microsoft.Authorization/policyDefinitions/0da106f2-4ca3-48e8-bc85-c638fe6aea8f'
}

// ============================================================================
// AZURE POLICY ASSIGNMENTS — Gap #16 (resource group scope)
// ============================================================================

// Deny public access on Storage Accounts
resource policyDenyPublicStorage 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'deny-public-storage-${env}'
  location: location
  properties: {
    policyDefinitionId: policyIds.denyPublicStorageAccounts
    displayName: 'Deny public network access on Storage Accounts'
    description: 'Gap #9: Enforce private-only access on all storage accounts'
    enforcementMode: environment == 'dev' ? 'DoNotEnforce' : 'Default'
    parameters: {}
  }
}

// Deny public access on SQL Server
resource policyDenyPublicSql 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'deny-public-sql-${env}'
  location: location
  properties: {
    policyDefinitionId: policyIds.denyPublicSql
    displayName: 'Deny public network access on SQL Server'
    description: 'Gap #12: Enforce private-only access on SQL'
    enforcementMode: environment == 'dev' ? 'DoNotEnforce' : 'Default'
    parameters: {}
  }
}

// Deny public access on Key Vault
resource policyDenyPublicKv 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'deny-public-kv-${env}'
  location: location
  properties: {
    policyDefinitionId: policyIds.denyPublicKeyVault
    displayName: 'Deny public network access on Key Vault'
    description: 'Gap #10: Enforce private-only access on Key Vault'
    enforcementMode: environment == 'dev' ? 'DoNotEnforce' : 'Default'
    parameters: {}
  }
}

// Require TLS 1.2+ on Storage
resource policyRequireTlsStorage 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'require-tls12-storage-${env}'
  location: location
  properties: {
    policyDefinitionId: policyIds.requireTls12Storage
    displayName: 'Require TLS 1.2+ on Storage Accounts'
    description: 'Positive finding B: Enforce TLS 1.2 minimum'
    enforcementMode: 'Default'
    parameters: {}
  }
}

// Require TLS 1.2+ on SQL
resource policyRequireTlsSql 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'require-tls12-sql-${env}'
  location: location
  properties: {
    policyDefinitionId: policyIds.requireTls12Sql
    displayName: 'Require TLS 1.2+ on SQL Server'
    description: 'Positive finding B: Enforce TLS 1.2 minimum'
    enforcementMode: 'Default'
    parameters: {}
  }
}

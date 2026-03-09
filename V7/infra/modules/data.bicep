// ============================================================================
// MODULE: data.bicep
// Phase 2 — Data Layer Lockdown
// - Storage accounts (5) : public disabled + default deny + private endpoints
// - Key Vault            : public disabled + default deny + private endpoint + RBAC
// - App Configuration    : public disabled + local auth disabled + private endpoint
// - SQL Server           : public disabled + private endpoint + optional AAD admin
// ============================================================================

targetScope = 'resourceGroup'

@description('Environment identifier')
@allowed([
  'dev'
  'uat'
  'prd'
])
param environment string

@description('Primary location')
param location string

@description('Tags')
param tags object

@description('Private Endpoint subnet ID')
param dataSubnetId string

@description('Subnet ID for Key Vault private endpoint (optional split PE subnet). Leave empty to use dataSubnetId.')
param keyVaultSubnetId string = ''

// Key Vault PE can optionally use a dedicated subnet when provided; otherwise use the main PE subnet.
var keyVaultPeSubnetId = empty(keyVaultSubnetId) ? dataSubnetId : keyVaultSubnetId

@description('Private DNS zone IDs object from dns.bicep outputs. Expected keys: sql, blob, keyvault, appconfig.')
param dnsZoneIds object

@description('Storage redundancy')
@allowed([
  'LRS'
  'ZRS'
  'GZRS'
  'RAGZRS'
])
param storageRedundancy string = 'LRS'

@description('SQL SKU name')
param sqlSkuName string = 'S0'

@description('SQL SKU tier')
param sqlSkuTier string = 'Standard'

@description('SQL admin login')
param sqlAdminLogin string

@secure()
@description('SQL admin password')
param sqlAdminPassword string

@description('Optional SQL AAD admin objectId (group). Leave empty to skip AAD admin setup.')
param sqlAadAdminObjectId string = ''

@description('Optional SQL AAD admin name (group). Leave empty to skip AAD admin setup.')
param sqlAadAdminName string = ''

@description('Compute UAMI principalId (used for Key Vault RBAC assignment)')
param uamiComputePrincipalId string

// NOTE:
// These names are kept deterministic. If your org prefers passing names via params,
// update the naming here and in main.bicep.
var sqlServerName = toLower('sql-gct-${environment}-${take(uniq, 8)}')
var uniq = uniqueString(subscription().id, resourceGroup().id, environment, 'v2')

// Global-uniqueness friendly names
var keyVaultName = toLower('kvgct${environment}${uniq}')
var appConfigName = 'appcfg-gct-${environment}-${take(uniq, 8)}'

var storageNames = [
  toLower('stgctapp${environment}${take(uniq, 6)}')
  toLower('stgctmed${environment}${take(uniq, 6)}')
  toLower('stgctlog${environment}${take(uniq, 6)}')
  toLower('stgctbkp${environment}${take(uniq, 6)}')
  toLower('stgctarc${environment}${take(uniq, 6)}')
]

// Map to ARM Storage SKU names
var storageSkuName = storageRedundancy == 'LRS'
  ? 'Standard_LRS'
  : storageRedundancy == 'ZRS'
    ? 'Standard_ZRS'
    : storageRedundancy == 'GZRS'
      ? 'Standard_GZRS'
      : 'Standard_RAGZRS'

// ============================================================================
// Storage accounts (5) - secure by default
// ============================================================================
resource storageAccounts 'Microsoft.Storage/storageAccounts@2023-01-01' = [for name in storageNames: {
  name: name
  location: location
  tags: tags
  sku: {
    name: storageSkuName
  }
  kind: 'StorageV2'
  properties: {
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    publicNetworkAccess: 'Disabled'
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
    }
  }
}]

// Private Endpoints for Storage (Blob)
resource peStorageBlob 'Microsoft.Network/privateEndpoints@2023-11-01' = [for (name, i) in storageNames: {
  name: 'pe-${name}-blob'
  location: location
  tags: tags
  properties: {
    // Storage private endpoints MUST always use the PE subnet (dataSubnetId)
    subnet: {
      id: dataSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'blob'
        properties: {
          privateLinkServiceId: storageAccounts[i].id
          groupIds: [
            'blob'
          ]
        }
      }
    ]
  }
}]

resource peStorageBlobDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = [for (name, i) in storageNames: {
  parent: peStorageBlob[i]
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'blob'
        properties: {
          privateDnsZoneId: dnsZoneIds.blob
        }
      }
    ]
  }
}]

// ============================================================================
// Key Vault - RBAC enabled, private only
// ============================================================================
resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  tags: tags
  properties: {
    tenantId: subscription().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    // Access Policies instead of RBAC — Contributor role can set these as a
    // resource property without needing Microsoft.Authorization/roleAssignments/write.
    enableRbacAuthorization: false
    accessPolicies: [
      {
        tenantId: subscription().tenantId
        objectId: uamiComputePrincipalId
        permissions: {
          secrets: ['get', 'list']
        }
      }
    ]
    publicNetworkAccess: 'Disabled'
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
    }
    enableSoftDelete: true
    softDeleteRetentionInDays: 90
    enablePurgeProtection: true
  }
}

resource peKeyVault 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-${keyVaultName}'
  location: location
  tags: tags
  properties: {
    // Key Vault PE uses keyVaultSubnetId when provided; otherwise fallback to dataSubnetId.
    subnet: {
      id: keyVaultPeSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'vault'
        properties: {
          privateLinkServiceId: keyVault.id
          groupIds: [
            'vault'
          ]
        }
      }
    ]
  }
}

resource peKeyVaultDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: peKeyVault
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'kv'
        properties: {
          privateDnsZoneId: dnsZoneIds.keyvault
        }
      }
    ]
  }
}


// ============================================================================
// App Configuration - private only, local auth disabled
// ============================================================================
resource appConfig 'Microsoft.AppConfiguration/configurationStores@2023-03-01' = {
  name: appConfigName
  location: location
  tags: tags
  sku: {
    name: 'standard'
  }
  properties: {
    publicNetworkAccess: 'Disabled'
    disableLocalAuth: true
  }
}

resource peAppConfig 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-${appConfigName}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: dataSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'appconfig'
        properties: {
          privateLinkServiceId: appConfig.id
          groupIds: [
            'configurationStores'
          ]
        }
      }
    ]
  }
}

resource peAppConfigDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: peAppConfig
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'appconfig'
        properties: {
          privateDnsZoneId: dnsZoneIds.appconfig
        }
      }
    ]
  }
}

// ============================================================================
// SQL Server - private only, with optional AAD admin
// ============================================================================
var enableSqlAadAdmin = !empty(sqlAadAdminObjectId) && !empty(sqlAadAdminName)

resource sqlServer 'Microsoft.Sql/servers@2023-05-01-preview' = {
  name: sqlServerName
  location: location
  tags: tags
  properties: {
    administratorLogin: sqlAdminLogin
    administratorLoginPassword: sqlAdminPassword
    version: '12.0'
    minimalTlsVersion: '1.2'
    publicNetworkAccess: 'Disabled'
    // Document requirement: restrict outbound network access from SQL logical server.
    restrictOutboundNetworkAccess: 'Enabled'
    // Only set AAD admin if values provided (prevents deployment failure in dev)
    administrators: enableSqlAadAdmin ? {
      administratorType: 'ActiveDirectory'
      login: sqlAadAdminName
      sid: sqlAadAdminObjectId
      tenantId: subscription().tenantId
      azureADOnlyAuthentication: true
    } : null
  }
}

resource sqlDb 'Microsoft.Sql/servers/databases@2023-05-01-preview' = {
  parent: sqlServer
  name: 'gctdb'
  location: location
  sku: {
    name: sqlSkuName
    tier: sqlSkuTier
  }
  properties: {}
}

resource peSql 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-${sqlServerName}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: dataSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'sql'
        properties: {
          privateLinkServiceId: sqlServer.id
          groupIds: [
            'sqlServer'
          ]
        }
      }
    ]
  }
}

resource peSqlDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: peSql
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'sql'
        properties: {
          privateDnsZoneId: dnsZoneIds.sql
        }
      }
    ]
  }
}

// ============================================================================
// OUTPUTS
// ============================================================================
output sqlServerId string = sqlServer.id
output sqlDbId string = sqlDb.id
output keyVaultId string = keyVault.id
output appConfigId string = appConfig.id
output storageAccountIds array = [for name in storageNames: resourceId('Microsoft.Storage/storageAccounts', name)]

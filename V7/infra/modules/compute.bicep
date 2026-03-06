targetScope = 'resourceGroup'

@allowed([
  'dev'
  'uat'
  'prd'
])
param environment string

param location string
param tags object

// Expected keys: web, func, data, apim (subnet resource IDs)
param subnetIds object

// Expected keys: web, blob, file, queue, table (private DNS zone IDs)
param dnsZoneIds object

param uamiComputeId string
param uamiComputePrincipalId string
param uamiApimId string

@description('Web App Service Plan SKU name for non-prod (override to avoid regional quota limits, e.g. P1v2)')
param webAspSkuName string = 'S1'

@description('Web App Service Plan SKU tier for non-prod (e.g. Standard, PremiumV2)')
param webAspSkuTier string = 'Standard'

@description('Function App Service Plan SKU name for non-prod (override to avoid ElasticPremium quota, e.g. P1v2)')
param funcAspSkuName string = 'EP1'

@description('Function App Service Plan SKU tier for non-prod (e.g. ElasticPremium, PremiumV2)')
param funcAspSkuTier string = 'ElasticPremium'

var aspName = 'asp-gct-${environment}-001'
var webApp1Name = 'app-web-gct-${environment}-001'
var webApp2Name = 'app-web-gct-${environment}-002'
var func1Name = 'func-orderproc-gct-${environment}-001'
var func2Name = 'func-pwg-gct-${environment}-001'
var uniq = uniqueString(subscription().id, resourceGroup().id, environment)

var apimName = toLower('apim-gct-${environment}-${take(uniq, 6)}')

// ---------------------------------------------------------------------------
// App Service Plan (Web)
// ---------------------------------------------------------------------------
resource appServicePlan 'Microsoft.Web/serverfarms@2023-01-01' = {
  name: aspName
  location: location
  tags: tags
  sku: {
    name: environment == 'prd' ? 'P1v3' : webAspSkuName
    tier: environment == 'prd' ? 'PremiumV3' : webAspSkuTier
    capacity: environment == 'prd' ? 2 : 1
  }
  properties: {}
}

// ---------------------------------------------------------------------------
// Web Apps (private only)
// ---------------------------------------------------------------------------
resource webApp1 'Microsoft.Web/sites@2023-01-01' = {
  name: webApp1Name
  location: location
  tags: tags
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${uamiComputeId}': {}
    }
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: true
    publicNetworkAccess: 'Disabled'
    siteConfig: {
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      vnetRouteAllEnabled: true
    }
  }
}

resource webApp2 'Microsoft.Web/sites@2023-01-01' = {
  name: webApp2Name
  location: location
  tags: tags
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${uamiComputeId}': {}
    }
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: true
    publicNetworkAccess: 'Disabled'
    siteConfig: {
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      vnetRouteAllEnabled: true
    }
  }
}

// VNet Integration
resource webApp1Vnet 'Microsoft.Web/sites/networkConfig@2023-01-01' = {
  parent: webApp1
  name: 'virtualNetwork'
  properties: {
    subnetResourceId: subnetIds.web
  }
}

resource webApp2Vnet 'Microsoft.Web/sites/networkConfig@2023-01-01' = {
  parent: webApp2
  name: 'virtualNetwork'
  properties: {
    subnetResourceId: subnetIds.web
  }
}

// Private Endpoint + DNS (Web 1)
resource peWeb1 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-${webApp1Name}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetIds.data
    }
    privateLinkServiceConnections: [
      {
        name: 'sites'
        properties: {
          privateLinkServiceId: webApp1.id
          groupIds: [
            'sites'
          ]
        }
      }
    ]
  }
}

resource peWeb1Dns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: peWeb1
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'web'
        properties: {
          privateDnsZoneId: dnsZoneIds.web
        }
      }
    ]
  }
}

// Private Endpoint + DNS (Web 2)
resource peWeb2 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-${webApp2Name}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetIds.data
    }
    privateLinkServiceConnections: [
      {
        name: 'sites'
        properties: {
          privateLinkServiceId: webApp2.id
          groupIds: [
            'sites'
          ]
        }
      }
    ]
  }
}

resource peWeb2Dns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: peWeb2
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'web'
        properties: {
          privateDnsZoneId: dnsZoneIds.web
        }
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// Functions
// ---------------------------------------------------------------------------
resource funcPlan 'Microsoft.Web/serverfarms@2023-01-01' = {
  name: '${aspName}-func'
  location: location
  tags: tags
  sku: {
    name: environment == 'prd' ? 'EP2' : funcAspSkuName
    tier: environment == 'prd' ? 'ElasticPremium' : funcAspSkuTier
    capacity: 1
  }
  properties: {}
}

// Function runtime storage (private only)
resource funcStorage 'Microsoft.Storage/storageAccounts@2023-01-01' = {
  name: toLower('stgfunc${uniqueString(resourceGroup().id, environment)}')
  location: location
  tags: tags
  sku: {
    name: 'Standard_LRS'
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
}

// Correct connection string for AzureWebJobsStorage
var funcStorageConnString = 'DefaultEndpointsProtocol=https;AccountName=${funcStorage.name};AccountKey=${funcStorage.listKeys().keys[0].value};EndpointSuffix=core.windows.net'

// Function App 1
resource func1 'Microsoft.Web/sites@2023-01-01' = {
  name: func1Name
  location: location
  tags: tags
  kind: 'functionapp'
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${uamiComputeId}': {}
    }
  }
  properties: {
    serverFarmId: funcPlan.id
    httpsOnly: true
    publicNetworkAccess: 'Disabled'
    siteConfig: {
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      vnetRouteAllEnabled: true
      appSettings: [
        {
          name: 'AzureWebJobsStorage'
          value: funcStorageConnString
        }
        {
          name: 'FUNCTIONS_EXTENSION_VERSION'
          value: '~4'
        }
        {
          name: 'FUNCTIONS_WORKER_RUNTIME'
          value: 'dotnet-isolated'
        }
      ]
    }
  }
  dependsOn: [
    funcStorage
  ]
}

// Function App 2
resource func2 'Microsoft.Web/sites@2023-01-01' = {
  name: func2Name
  location: location
  tags: tags
  kind: 'functionapp'
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${uamiComputeId}': {}
    }
  }
  properties: {
    serverFarmId: funcPlan.id
    httpsOnly: true
    publicNetworkAccess: 'Disabled'
    siteConfig: {
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      vnetRouteAllEnabled: true
      appSettings: [
        {
          name: 'AzureWebJobsStorage'
          value: funcStorageConnString
        }
        {
          name: 'FUNCTIONS_EXTENSION_VERSION'
          value: '~4'
        }
        {
          name: 'FUNCTIONS_WORKER_RUNTIME'
          value: 'dotnet-isolated'
        }
      ]
    }
  }
  dependsOn: [
    funcStorage
  ]
}

// VNet Integration for Functions
resource func1Vnet 'Microsoft.Web/sites/networkConfig@2023-01-01' = {
  parent: func1
  name: 'virtualNetwork'
  properties: {
    subnetResourceId: subnetIds.func
  }
}

resource func2Vnet 'Microsoft.Web/sites/networkConfig@2023-01-01' = {
  parent: func2
  name: 'virtualNetwork'
  properties: {
    subnetResourceId: subnetIds.func
  }
}

// Private Endpoints for functions (sites)
resource peFunc1 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-${func1Name}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetIds.data
    }
    privateLinkServiceConnections: [
      {
        name: 'sites'
        properties: {
          privateLinkServiceId: func1.id
          groupIds: [
            'sites'
          ]
        }
      }
    ]
  }
}

resource peFunc1Dns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: peFunc1
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'web'
        properties: {
          privateDnsZoneId: dnsZoneIds.web
        }
      }
    ]
  }
}

resource peFunc2 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-${func2Name}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetIds.data
    }
    privateLinkServiceConnections: [
      {
        name: 'sites'
        properties: {
          privateLinkServiceId: func2.id
          groupIds: [
            'sites'
          ]
        }
      }
    ]
  }
}

resource peFunc2Dns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: peFunc2
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'web'
        properties: {
          privateDnsZoneId: dnsZoneIds.web
        }
      }
    ]
  }
}

// Private Endpoint for function storage (blob) so runtime works without public access
resource peFuncStorageBlob 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-${funcStorage.name}-blob'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetIds.data
    }
    privateLinkServiceConnections: [
      {
        name: 'blob'
        properties: {
          privateLinkServiceId: funcStorage.id
          groupIds: [
            'blob'
          ]
        }
      }
    ]
  }
}

resource peFuncStorageBlobDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: peFuncStorageBlob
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
}

// Additional Private Endpoints for function storage
resource peFuncStorageFile 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-${funcStorage.name}-file'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetIds.data
    }
    privateLinkServiceConnections: [
      {
        name: 'file'
        properties: {
          privateLinkServiceId: funcStorage.id
          groupIds: [
            'file'
          ]
        }
      }
    ]
  }
}

resource peFuncStorageFileDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: peFuncStorageFile
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'file'
        properties: {
          privateDnsZoneId: dnsZoneIds.file
        }
      }
    ]
  }
}

resource peFuncStorageQueue 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-${funcStorage.name}-queue'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetIds.data
    }
    privateLinkServiceConnections: [
      {
        name: 'queue'
        properties: {
          privateLinkServiceId: funcStorage.id
          groupIds: [
            'queue'
          ]
        }
      }
    ]
  }
}

resource peFuncStorageQueueDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: peFuncStorageQueue
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'queue'
        properties: {
          privateDnsZoneId: dnsZoneIds.queue
        }
      }
    ]
  }
}

resource peFuncStorageTable 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-${funcStorage.name}-table'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetIds.data
    }
    privateLinkServiceConnections: [
      {
        name: 'table'
        properties: {
          privateLinkServiceId: funcStorage.id
          groupIds: [
            'table'
          ]
        }
      }
    ]
  }
}

resource peFuncStorageTableDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: peFuncStorageTable
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'table'
        properties: {
          privateDnsZoneId: dnsZoneIds.table
        }
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// APIM (Internal VNet mode) — must be on dedicated APIM subnet
// ---------------------------------------------------------------------------
resource apim 'Microsoft.ApiManagement/service@2024-05-01' = {
  name: apimName
  location: location
  tags: tags
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${uamiApimId}': {}
    }
  }
  sku: {
    name: environment == 'prd' ? 'Premium' : 'Developer'
    capacity: environment == 'prd' ? 2 : 1
  }
  properties: {
    publisherEmail: 'noreply@example.com'
    publisherName: 'GCT'
    virtualNetworkType: 'Internal'
    virtualNetworkConfiguration: {
      subnetResourceId: subnetIds.apim
    }
    // NOTE: Removed 'protocols' because Bicep type schema flags it as invalid for ApiManagementServiceProperties.
    customProperties: {
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Security.Protocols.Tls10': 'False'
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Security.Protocols.Tls11': 'False'
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Security.Protocols.Ssl30': 'False'
    }
  }
}

output apimId string = apim.id
output apimHostname string = '${apim.name}.azure-api.net'
output apimGatewayUrl string = apim.properties.gatewayUrl
output webApp1Hostname string = webApp1.properties.defaultHostName
output webApp2Hostname string = webApp2.properties.defaultHostName

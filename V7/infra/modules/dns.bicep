// ============================================================================
// MODULE: dns.bicep
// Phase 1 — Private DNS Zones for Private Endpoints
// Creates 9 private DNS zones and links them to the spoke VNet
// ============================================================================

targetScope = 'resourceGroup'

@description('Spoke VNet resource ID')
param vnetId string

@description('Tags')
param tags object

var zones = [
  'privatelink.database.windows.net'
  'privatelink.blob.core.windows.net'
  'privatelink.file.core.windows.net'
  'privatelink.table.core.windows.net'
  'privatelink.queue.core.windows.net'
  'privatelink.vaultcore.azure.net'
  'privatelink.azconfig.io'
  'privatelink.azurewebsites.net'
  'privatelink.azure-api.net'
]

resource privateDnsZones 'Microsoft.Network/privateDnsZones@2020-06-01' = [for zoneName in zones: {
  name: zoneName
  location: 'global'
  tags: tags
}]

resource vnetLinks 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = [for (zoneName, i) in zones: {
  parent: privateDnsZones[i]
  name: 'link-${uniqueString(vnetId)}'
  location: 'global'
  properties: {
    virtualNetwork: {
      id: vnetId
    }
    registrationEnabled: false
  }
}]

output zones array = zones

output zoneIds object = {
  sql: privateDnsZones[0].id
  blob: privateDnsZones[1].id
  file: privateDnsZones[2].id
  table: privateDnsZones[3].id
  queue: privateDnsZones[4].id
  keyvault: privateDnsZones[5].id
  appconfig: privateDnsZones[6].id
  web: privateDnsZones[7].id
  apim: privateDnsZones[8].id
}

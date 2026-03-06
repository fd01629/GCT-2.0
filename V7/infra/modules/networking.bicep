targetScope = 'resourceGroup'

@allowed(['dev', 'uat', 'prd'])
param environment string

param location string
param tags object

param hubVnetId string = ''
param hubUseRemoteGateways bool = true
param enableDdosProtection bool = false

@allowed(['nat', 'firewall'])
param egressMode string = 'nat'

@description('VNet address prefix (example: 10.110.232.0/22)')
param vnetAddressPrefix string

@description('Subnet prefixes object (must fit inside vnetAddressPrefix)')
param subnetPrefixes object
// keys: api, apim, web, func, data, keyvault, firewall, bastion

var vnetName = 'vnet-gct-${environment}-001'

resource ddosPlan 'Microsoft.Network/ddosProtectionPlans@2023-11-01' = if (enableDdosProtection) {
  name: 'ddos-gct-${environment}-001'
  location: location
  tags: tags
  properties: {}
}

resource nsgApi 'Microsoft.Network/networkSecurityGroups@2023-11-01' = {
  name: 'nsg-api-gct-${environment}-001'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Deny-Internet-Inbound'
        properties: {
          priority: 4096
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: 'Internet'
          destinationAddressPrefix: '*'
        }
      }
    ]
  }
}
resource nsgApim 'Microsoft.Network/networkSecurityGroups@2023-11-01' = {
  name: 'nsg-apim-gct-${environment}-001'
  location: location
  tags: tags
  properties: {
    securityRules: [
      // Required for APIM Developer/Premium with Internal VNet — without these activation hangs
      {
        name: 'Allow-APIM-Management'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: '3443'
          sourceAddressPrefix: 'ApiManagement'
          destinationAddressPrefix: 'VirtualNetwork'
        }
      }
      {
        name: 'Allow-APIM-LB'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: '6390'
          sourceAddressPrefix: 'AzureLoadBalancer'
          destinationAddressPrefix: 'VirtualNetwork'
        }
      }
      {
        name: 'Deny-Internet-Inbound'
        properties: {
          priority: 4096
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: 'Internet'
          destinationAddressPrefix: '*'
        }
      }
    ]
  }
}
resource nsgWeb 'Microsoft.Network/networkSecurityGroups@2023-11-01' = {
  name: 'nsg-web-gct-${environment}-001'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Deny-Internet-Inbound'
        properties: {
          priority: 4096
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: 'Internet'
          destinationAddressPrefix: '*'
        }
      }
    ]
  }
}
resource nsgFunc 'Microsoft.Network/networkSecurityGroups@2023-11-01' = {
  name: 'nsg-func-gct-${environment}-001'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Deny-Internet-Inbound'
        properties: {
          priority: 4096
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: 'Internet'
          destinationAddressPrefix: '*'
        }
      }
    ]
  }
}
resource nsgData 'Microsoft.Network/networkSecurityGroups@2023-11-01' = {
  name: 'nsg-data-gct-${environment}-001'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Deny-Internet-Inbound'
        properties: {
          priority: 4096
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: 'Internet'
          destinationAddressPrefix: '*'
        }
      }
    ]
  }
}
resource nsgKeyvault 'Microsoft.Network/networkSecurityGroups@2023-11-01' = {
  name: 'nsg-kv-gct-${environment}-001'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Deny-Internet-Inbound'
        properties: {
          priority: 4096
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: 'Internet'
          destinationAddressPrefix: '*'
        }
      }
    ]
  }
}

// ============================================================================
// NAT Gateway (created here so subnet association happens in ONE VNet write)
// ============================================================================
resource natPublicIp 'Microsoft.Network/publicIPAddresses@2023-11-01' = if (egressMode == 'nat') {
  name: 'pip-nat-gct-${environment}-001'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: { publicIPAllocationMethod: 'Static' }
}

resource natGateway 'Microsoft.Network/natGateways@2023-11-01' = if (egressMode == 'nat') {
  name: 'nat-gct-${environment}-001'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: {
    publicIpAddresses: [ { id: natPublicIp.id } ]
    idleTimeoutInMinutes: 10
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' = {
  name: vnetName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        vnetAddressPrefix
      ]
    }
    ddosProtectionPlan: enableDdosProtection ? { id: ddosPlan.id } : null
    enableDdosProtection: enableDdosProtection
    subnets: [
      // API subnet (can be used for integration components; NOT for APIM)
      {
        name: 'snet-api-gct-${environment}-001'
        properties: {
          addressPrefix: subnetPrefixes.api
          networkSecurityGroup: { id: nsgApi.id }
          natGateway: egressMode == 'nat' ? { id: natGateway.id } : null
        }
      }

      // APIM subnet (NO Microsoft.Web delegation)
      {
        name: 'snet-apim-gct-${environment}-001'
        properties: {
          addressPrefix: subnetPrefixes.apim
          networkSecurityGroup: { id: nsgApim.id }
        }
      }

      // Web subnet (delegated for App Service VNet integration)
      {
        name: 'snet-web-gct-${environment}-001'
        properties: {
          addressPrefix: subnetPrefixes.web
          networkSecurityGroup: { id: nsgWeb.id }
          natGateway: egressMode == 'nat' ? { id: natGateway.id } : null
          delegations: [
            {
              name: 'delegation-web'
              properties: { serviceName: 'Microsoft.Web/serverFarms' }
            }
          ]
        }
      }

      // Function subnet (delegated for App Service VNet integration)
      {
        name: 'snet-func-gct-${environment}-001'
        properties: {
          addressPrefix: subnetPrefixes.func
          networkSecurityGroup: { id: nsgFunc.id }
          natGateway: egressMode == 'nat' ? { id: natGateway.id } : null
          delegations: [
            {
              name: 'delegation-func'
              properties: { serviceName: 'Microsoft.Web/serverFarms' }
            }
          ]
        }
      }

      // Private Endpoint subnet
      {
        name: 'snet-data-gct-${environment}-001'
        properties: {
          addressPrefix: subnetPrefixes.data
          networkSecurityGroup: { id: nsgData.id }
          privateEndpointNetworkPolicies: 'Disabled'
        }
      }

      // Key Vault PE subnet (optional split, kept)
      {
        name: 'snet-keyvault-gct-${environment}-001'
        properties: {
          addressPrefix: subnetPrefixes.keyvault
          networkSecurityGroup: { id: nsgKeyvault.id }
          privateEndpointNetworkPolicies: 'Disabled'
        }
      }

      {
        name: 'AzureFirewallSubnet'
        properties: { addressPrefix: subnetPrefixes.firewall }
      }

      {
        name: 'AzureBastionSubnet'
        properties: { addressPrefix: subnetPrefixes.bastion }
      }
    ]
  }
}

resource hubPeering 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2023-11-01' = if (!empty(hubVnetId)) {
  parent: vnet
  name: 'peer-to-hub'
  properties: {
    remoteVirtualNetwork: { id: hubVnetId }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
    useRemoteGateways: hubUseRemoteGateways
  }
}

output vnetId string = vnet.id
output vnetName string = vnet.name
output natGatewayId string = egressMode == 'nat' ? natGateway.id : ''

output nsgIds object = {
  api: nsgApi.id
  web: nsgWeb.id
  func: nsgFunc.id
}

output subnetIds object = {
  api: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, 'snet-api-gct-${environment}-001')
  apim: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, 'snet-apim-gct-${environment}-001')
  web: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, 'snet-web-gct-${environment}-001')
  func: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, 'snet-func-gct-${environment}-001')
  data: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, 'snet-data-gct-${environment}-001')
  keyvault: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, 'snet-keyvault-gct-${environment}-001')
  firewall: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, 'AzureFirewallSubnet')
  bastion: resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, 'AzureBastionSubnet')
}
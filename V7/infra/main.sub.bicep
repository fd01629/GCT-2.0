targetScope = 'subscription'

// ============================================================================
// main.sub.bicep
// Subscription-scope wrapper:
// 1) Creates/updates the Resource Group
// 2) Deploys infra/main.bicep (resourceGroup scope) into that RG
// ============================================================================

@description('Environment identifier')
@allowed(['dev','uat','prd'])
param environment string

@description('Resource Group name to create/use')
param resourceGroupName string

@description('Primary location')
param location string

@description('Tags')
param tags object

// ---------------------------------------------------------------------------
// Phase toggles
// ---------------------------------------------------------------------------
param enablePhase1 bool = true
param enablePhase2 bool = true
param enablePhase3 bool = true
param enablePhase4 bool = false
param enablePolicyAssignments bool = false   // Requires Resource Policy Contributor or Owner
param enableDefender bool = false            // Requires Security Admin or Owner at subscription scope

// ---------------------------------------------------------------------------
// Network CIDRs
// ---------------------------------------------------------------------------
@description('VNet address prefix (example: 10.110.232.0/22)')
param vnetAddressPrefix string

@description('Subnet prefixes object. Must be inside the vnetAddressPrefix.')
param subnetPrefixes object

// ---------------------------------------------------------------------------
// Optional hub peering / DDoS
// ---------------------------------------------------------------------------
param hubVnetId string = ''
param enableDdosProtection bool = false

// ---------------------------------------------------------------------------
// Egress
// ---------------------------------------------------------------------------
@allowed(['nat','firewall'])
param egressMode string = 'nat'

@allowed(['Basic','Standard','Premium'])
param firewallPolicyTier string = 'Standard'

param allowedEgressFqdns array = []

// ---------------------------------------------------------------------------
// Front Door Private Link to origin
// ---------------------------------------------------------------------------
param enablePrivateLinkToOrigin bool = true
param privateLinkLocation string = location
param privateLinkRequestMessage string = 'Azure Front Door private connectivity request'

// ---------------------------------------------------------------------------
// WAF
// ---------------------------------------------------------------------------
@allowed(['Detection','Prevention'])
param wafMode string = 'Detection'

@description('Enable Bot Protection in WAF (Bot Manager ruleset)')
param enableBotProtection bool = true

@description('Optional allowlist for Stripe webhook source IPs/CIDRs (applies in WAF custom rule)')
param stripeWebhookAllowedIpCidrs array = []

// ---------------------------------------------------------------------------
// App Service Plan SKUs (overridable to work around regional quota limits)
// ---------------------------------------------------------------------------
@description('Web App Service Plan SKU name for non-prod environments (e.g. S1, P1v2)')
param webAspSkuName string = 'S1'

@description('Web App Service Plan SKU tier for non-prod environments (e.g. Standard, PremiumV2)')
param webAspSkuTier string = 'Standard'

@description('Function App Service Plan SKU name for non-prod environments (e.g. EP1, P1v2)')
param funcAspSkuName string = 'EP1'

@description('Function App Service Plan SKU tier for non-prod environments (e.g. ElasticPremium, PremiumV2)')
param funcAspSkuTier string = 'ElasticPremium'

// ---------------------------------------------------------------------------
// SQL / Storage
// ---------------------------------------------------------------------------
param sqlAdminLogin string = 'gctadmin'

@secure()
param sqlAdminPassword string

param sqlAadAdminObjectId string
param sqlAadAdminName string

param sqlSkuName string = 'S0'
param sqlSkuTier string = 'Standard'

@allowed(['LRS','ZRS','GZRS','RAGZRS'])
param storageRedundancy string = 'LRS'

// ---------------------------------------------------------------------------
// Resource Group (create/update)
// ---------------------------------------------------------------------------
resource rg 'Microsoft.Resources/resourceGroups@2022-09-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

// ---------------------------------------------------------------------------
// RG-scope deployment
// ---------------------------------------------------------------------------
module rgDeployment 'main.bicep' = {
  name: 'gct-${environment}-rg-deploy'
  scope: resourceGroup(resourceGroupName)
  params: {
    environment: environment
    location: location
    tags: tags

    enablePhase1: enablePhase1
    enablePhase2: enablePhase2
    enablePhase3: enablePhase3
    enablePhase4: enablePhase4
    enablePolicyAssignments: enablePolicyAssignments
    enableDefender: enableDefender

    vnetAddressPrefix: vnetAddressPrefix
    subnetPrefixes: subnetPrefixes

    hubVnetId: hubVnetId
    enableDdosProtection: enableDdosProtection

    egressMode: egressMode
    firewallPolicyTier: firewallPolicyTier
    allowedEgressFqdns: allowedEgressFqdns

    enablePrivateLinkToOrigin: enablePrivateLinkToOrigin
    privateLinkLocation: privateLinkLocation
    privateLinkRequestMessage: privateLinkRequestMessage

    wafMode: wafMode
    enableBotProtection: enableBotProtection
    stripeWebhookAllowedIpCidrs: stripeWebhookAllowedIpCidrs

    sqlAdminLogin: sqlAdminLogin
    sqlAdminPassword: sqlAdminPassword
    sqlAadAdminObjectId: sqlAadAdminObjectId
    sqlAadAdminName: sqlAadAdminName
    sqlSkuName: sqlSkuName
    sqlSkuTier: sqlSkuTier

    storageRedundancy: storageRedundancy

    webAspSkuName: webAspSkuName
    webAspSkuTier: webAspSkuTier
    funcAspSkuName: funcAspSkuName
    funcAspSkuTier: funcAspSkuTier
  }
  dependsOn: [
    rg
  ]
}

output resourceGroupId string = rg.id
output frontDoorEndpoint string = rgDeployment.outputs.frontDoorEndpoint
output apimGatewayUrl string = rgDeployment.outputs.apimGatewayUrl
output firewallPrivateIp string = rgDeployment.outputs.firewallPrivateIp

// ============================================================================
// MODULE: security.bicep
// Phase 3 — Edge Security
// - Azure Front Door Premium
// - WAF Policy (Detection for dev, Prevention for uat/prd by default)
// - Route all traffic to APIM origin
// ============================================================================

targetScope = 'resourceGroup'

@description('Environment identifier')
@allowed([
  'dev'
  'uat'
  'prd'
])
param environment string

@description('Primary location (not used by AFD resources, kept for consistency)')
param location string

@description('Tags')
param tags object

@description('APIM resource ID (origin)')
param apimId string

@description('APIM hostname or gateway hostname (origin host)')
param apimHostname string

@description('Enable Front Door Premium Private Link to APIM origin (required when APIM is Internal + publicNetworkAccess Disabled)')
param enablePrivateLinkToOrigin bool = true

@description('Private Link location for the origin (usually same region as APIM)')
param privateLinkLocation string = location

@description('Private Link request message shown during approval')
param privateLinkRequestMessage string = 'Azure Front Door private connectivity request'

@description('WAF Mode')
@allowed([
  'Detection'
  'Prevention'
])
param wafMode string = 'Detection'

@description('Enable Bot Protection (Microsoft Bot Manager managed rule set)')
param enableBotProtection bool = true

@description('Optional allowlist for Stripe webhook source IPs/CIDRs. When provided, WAF will ALLOW these before other rules.')
param stripeWebhookAllowedIpCidrs array = []

// Deterministic names
var uniq = uniqueString(subscription().id, resourceGroup().id, environment)
var afdProfileName = toLower('afdgct${environment}${uniq}')
var afdEndpointName = toLower('afdegct${environment}${uniq}')

// ============================================================================
// Front Door Premium Profile + Endpoint
// ============================================================================
resource afdProfile 'Microsoft.Cdn/profiles@2023-05-01' = {
  name: afdProfileName
  location: 'global'
  tags: tags
  sku: {
    name: 'Premium_AzureFrontDoor'
  }
  properties: {}
}

resource afdEndpoint 'Microsoft.Cdn/profiles/afdEndpoints@2023-05-01' = {
  parent: afdProfile
  name: afdEndpointName
  location: 'global'
  properties: {
    enabledState: 'Enabled'
  }
}

// ============================================================================
// WAF Policy (OWASP + optional Bot Manager + optional Stripe allowlist rule)
// ============================================================================
resource wafPolicy 'Microsoft.Network/frontdoorWebApplicationFirewallPolicies@2024-02-01' = {
  name: toLower('wafgct${environment}${uniq}')
  location: 'global'
  tags: tags
  sku: {
    name: 'Premium_AzureFrontDoor'
  }
  properties: {
    policySettings: {
      enabledState: 'Enabled'
      mode: wafMode
    }

    // NOTE: Bicep type definitions for MatchCondition in this resource can be strict.
    // We keep the ARM-intent (multiple CIDRs) and cast the match condition to any()
    // to avoid compile-time blocking.
    customRules: {
      rules: (length(stripeWebhookAllowedIpCidrs) > 0) ? [
        {
          name: 'AllowStripeWebhookIPs'
          priority: 1
          ruleType: 'MatchRule'
          action: 'Allow'
          matchConditions: [
            any({
              matchVariable: 'RemoteAddr'
              operator: 'IPMatch'
              matchValue: stripeWebhookAllowedIpCidrs
              transforms: []
            })
          ]
        }
      ] : []
    }

    managedRules: {
      managedRuleSets: concat(
        [
          {
            ruleSetType: 'Microsoft_DefaultRuleSet'
            ruleSetVersion: '2.1'
          }
        ],
        enableBotProtection ? [
          {
            ruleSetType: 'Microsoft_BotManagerRuleSet'
            ruleSetVersion: '1.1'
          }
        ] : []
      )
    }
  }
}

// ============================================================================
// Origin Group + Origin (APIM)
// ============================================================================
var originHost = replace(replace(apimHostname, 'https://', ''), 'http://', '')

resource originGroup 'Microsoft.Cdn/profiles/originGroups@2023-05-01' = {
  parent: afdProfile
  name: 'og-apim'
  properties: {
    healthProbeSettings: {
      probePath: '/'
      probeProtocol: 'Https'
      probeRequestType: 'GET'
      probeIntervalInSeconds: 120
    }
    loadBalancingSettings: {
      sampleSize: 4
      successfulSamplesRequired: 3
      additionalLatencyInMilliseconds: 50
    }
  }
}

resource origin 'Microsoft.Cdn/profiles/originGroups/origins@2023-05-01' = {
  parent: originGroup
  name: 'apim-origin'
  properties: {
    hostName: originHost
    httpPort: 80
    httpsPort: 443
    originHostHeader: originHost

    sharedPrivateLinkResource: enablePrivateLinkToOrigin ? {
      privateLink: {
        id: apimId
      }
      // APIM groupId for AFD Private Link is commonly 'Gateway'
      groupId: 'Gateway'
      privateLinkLocation: privateLinkLocation
      requestMessage: privateLinkRequestMessage
    } : null

    priority: 1
    weight: 1000
    enabledState: 'Enabled'
  }
}

// ============================================================================
// Route - send all traffic to APIM origin group
// ============================================================================
resource route 'Microsoft.Cdn/profiles/afdEndpoints/routes@2023-05-01' = {
  parent: afdEndpoint
  name: 'route-default'
  properties: {
    originGroup: {
      id: originGroup.id
    }
    supportedProtocols: [
      'Https'
    ]
    patternsToMatch: [
      '/*'
    ]
    forwardingProtocol: 'HttpsOnly'
    httpsRedirect: 'Enabled'
    linkToDefaultDomain: 'Enabled'
  }
  dependsOn: [
    origin
  ]
}

// ============================================================================
// Security Policy association (WAF -> endpoint)
// ============================================================================
resource securityPolicy 'Microsoft.Cdn/profiles/securityPolicies@2023-05-01' = {
  parent: afdProfile
  name: 'sp-${environment}-001'
  properties: {
    parameters: {
      type: 'WebApplicationFirewall'
      wafPolicy: {
        id: wafPolicy.id
      }
      associations: [
        {
          domains: [
            {
              id: afdEndpoint.id
            }
          ]
          patternsToMatch: [
            '/*'
          ]
        }
      ]
    }
  }
  dependsOn: [
    route
  ]
}

// ============================================================================
// OUTPUTS
// ============================================================================
output frontDoorEndpoint string = '${afdEndpoint.name}.azurefd.net'
output wafPolicyId string = wafPolicy.id

using './main.sub.bicep'

param environment = 'dev'
param location = 'eastus2'

param resourceGroupName = 'rg-gct-dev-001'


param enablePrivateLinkToOrigin = false
param privateLinkLocation = 'eastus2'
param privateLinkRequestMessage = 'Azure Front Door private connectivity request'
param tags = {
  ApplicationName: 'GCT 2'
  ApplicationOwner: 'ISStaff@PDPGROUPINC.COM'
  BusinessUnit: '1103 PDP Group, Incorporated'
  CompanyCode: '1103 PDP Group, Incorporated'
  DeploymentDate: 'N/A'
  environment: 'Development'
  Owner: 'it-admin@amyntagroup.com'
  SLATier: '3'
  Ticket: 'N/A'
  Workload: 'GCT 2 Dev Site'
}

param enablePhase1 = true
param enablePhase2 = true
param enablePhase3 = false
param enablePhase4 = true
param enablePolicyAssignments = false   // Needs Resource Policy Contributor — not available with Contributor role
param enableDefender = false            // Needs Security Admin — not available with Contributor role

// -----------------------
// Network CIDRs (DEV)
// -----------------------
param vnetAddressPrefix = '10.110.232.0/22'

param subnetPrefixes = {
  api: '10.110.232.0/28'
  apim: '10.110.232.16/28'
  web: '10.110.232.112/28'
  func: '10.110.232.64/28'
  data: '10.110.234.0/24'
  keyvault: '10.110.232.128/28'
  firewall: '10.110.232.192/26'
  bastion: '10.110.233.0/26'
}

// Optional hub peering
param hubVnetId = ''
param enableDdosProtection = false

// Egress (DEV recommended: NAT)
param egressMode = 'nat'
param firewallPolicyTier = 'Basic'

param allowedEgressFqdns = [
  'api.stripe.com'
  'api.fedex.com'
  'secure.shippingapis.com'
]

// WAF
param wafMode = 'Detection'

// Bot protection + Stripe webhook allowlisting
param enableBotProtection = true
param stripeWebhookAllowedIpCidrs = [
  // Example:
  // '3.18.12.63/32'
]

// SQL (replace secure values)
param sqlAdminLogin = 'gctadmin'
param sqlAdminPassword = 'GctDev@2026$ecure!1'
param sqlAadAdminObjectId = ''  // Empty to skip AAD admin setup
param sqlAadAdminName = 'GCT-SQL-Admins'
param sqlSkuName = 'S0'
param sqlSkuTier = 'Standard'

// Storage
param storageRedundancy = 'LRS'

// App Service Plan SKUs for Dev.
// PremiumV2 quota = 0 in Bicep_POC_FD. Using S1/EP1 (Standard/ElasticPremium).
// If these also hit quota, run: az vm list-usage --location eastus2 --output table
// and update to a SKU with available limit, or request quota via Azure Portal.
param webAspSkuName = 'S1'
param webAspSkuTier = 'Standard'
param funcAspSkuName = 'EP1'
param funcAspSkuTier = 'ElasticPremium'

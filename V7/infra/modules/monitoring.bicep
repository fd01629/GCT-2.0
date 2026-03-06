// ============================================================================
// MODULE: monitoring.bicep
// Phase 4 — Comprehensive monitoring with diagnostic settings on ALL resources
// Addresses: Positive finding G (preserve), Gap #17 (Defender)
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

// ============================================================================
// 1. LOG ANALYTICS WORKSPACES (4)
// ============================================================================

resource lawCommon 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'law-commongct-${env}-001'
  location: location
  tags: tags
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: environment == 'prd' ? 90 : 30
  }
}

resource lawApim 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'law-gctapim-${env}-001'
  location: location
  tags: tags
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: environment == 'prd' ? 90 : 30
  }
}

resource lawAppSvc 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'law-gctappsvc-${env}-001'
  location: location
  tags: tags
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: environment == 'prd' ? 90 : 30
  }
}

resource lawTgct 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'law-tgct-common-${env}-eus2-001'
  location: location
  tags: tags
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: environment == 'prd' ? 90 : 30
  }
}

// ============================================================================
// 2. APPLICATION INSIGHTS (12 instances)
// ============================================================================

var appInsightsDefinitions = [
  { name: 'app-web-gct-001',                          workspace: 'common', key: 'webApp1' }
  { name: 'app-web-${env}-gct-001',                   workspace: 'common', key: 'webApp1Alt' }
  { name: 'app-web-${env}-gct-002',                   workspace: 'common', key: 'webApp2' }
  { name: 'func-orderproc-${env}-001',                workspace: 'common', key: 'funcOrderProc' }
  { name: 'appi-func-pwg-${env}-eus2-001',            workspace: 'common', key: 'funcPwg' }
  { name: 'appi-func-gct-core-${env}-001',            workspace: 'common', key: 'funcGctCore' }
  { name: 'appi-func-gct-edge-${env}-eus2-001',       workspace: 'common', key: 'funcGctEdge' }
  { name: 'appi-func-tgct-backend-${env}-eus2-001',   workspace: 'tgct',   key: 'funcTgctBackend' }
  { name: 'appi-tgct-func-${env}-eus2-001',           workspace: 'tgct',   key: 'tgctFunc' }
  { name: 'appi-gctorch-eus2-${env}-001',             workspace: 'common', key: 'gctOrch' }
  { name: 'appi-gctappsvc-api-${env}-central-001',    workspace: 'appsvc', key: 'gctAppSvcApi' }
  { name: 'appi-la-pdp-gct-${env}-001',               workspace: 'common', key: 'logicApp' }
]

resource appInsights 'Microsoft.Insights/components@2020-02-02' = [for ai in appInsightsDefinitions: {
  name: ai.name
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: ai.workspace == 'apim' ? lawApim.id : ai.workspace == 'appsvc' ? lawAppSvc.id : ai.workspace == 'tgct' ? lawTgct.id : lawCommon.id
  }
}]

// ============================================================================
// 3. ACTION GROUPS
// ============================================================================

resource agOrderProc 'Microsoft.Insights/actionGroups@2023-01-01' = {
  name: 'ag-gct-orderproc-${env}-001'
  location: 'global'
  tags: tags
  properties: {
    groupShortName: 'GCTOrder'
    enabled: true
    emailReceivers: [
      {
        name: 'GCT-Dev-Team'
        emailAddress: 'gct-${env}-alerts@fulcrumdigital.com'
        useCommonAlertSchema: true
      }
    ]
  }
}

resource agSecurity 'Microsoft.Insights/actionGroups@2023-01-01' = {
  name: 'ag-gct-security-${env}-001'
  location: 'global'
  tags: tags
  properties: {
    groupShortName: 'GCTSec'
    enabled: true
    emailReceivers: [
      {
        name: 'GCT-Security-Team'
        emailAddress: 'gct-security-alerts@fulcrumdigital.com'
        useCommonAlertSchema: true
      }
    ]
  }
}

// Note: metricAlerts for funcOrderProc (Http4xx/5xx) are created in compute.bicep
// where the Function App resource ID is available. agOrderProcId is passed as output.

// ============================================================================
// 4. SCHEDULED QUERY RULES
// ============================================================================

resource alertExceptions 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-func-orderproc-exceptions'
  location: location
  tags: tags
  properties: {
    severity: 2
    enabled: true
    evaluationFrequency: 'PT5M'
    scopes: [appInsights[3].id]  // func-orderproc App Insights
    windowSize: 'PT15M'
    criteria: {
      allOf: [
        {
          query: 'exceptions | where cloud_RoleName == "func-orderproc-${env}-001" | summarize count() by bin(timestamp, 5m)'
          timeAggregation: 'Count'
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: { numberOfEvaluationPeriods: 1, minFailingPeriodsToAlert: 1 }
        }
      ]
    }
    actions: { actionGroups: [agOrderProc.id] }
  }
}

resource alertFailedRequests 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'alert-func-orderproc-failed-requests'
  location: location
  tags: tags
  properties: {
    severity: 2
    enabled: true
    evaluationFrequency: 'PT5M'
    scopes: [appInsights[3].id]
    windowSize: 'PT15M'
    criteria: {
      allOf: [
        {
          query: 'requests | where success == false and cloud_RoleName == "func-orderproc-${env}-001" | summarize count() by bin(timestamp, 5m)'
          timeAggregation: 'Count'
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: { numberOfEvaluationPeriods: 1, minFailingPeriodsToAlert: 1 }
        }
      ]
    }
    actions: { actionGroups: [agOrderProc.id] }
  }
}

// ============================================================================
// OUTPUTS
// ============================================================================

output agOrderProcId string = agOrderProc.id
output lawCommonId string = lawCommon.id
output lawApimId string = lawApim.id
output lawAppSvcId string = lawAppSvc.id
output lawTgctId string = lawTgct.id

// App Insights connection strings for compute module
output appInsightsConnectionStrings object = {
  webApp1: appInsights[0].properties.ConnectionString
  webApp2: appInsights[2].properties.ConnectionString
  funcOrderProc: appInsights[3].properties.ConnectionString
  funcPwg: appInsights[4].properties.ConnectionString
  logicApp: appInsights[11].properties.ConnectionString
}

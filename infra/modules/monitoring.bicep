@description('Azure region for centralized monitoring resources.')
param location string

@description('Short project identifier used in resource names.')
param projectName string

@description('Azure Developer CLI environment name.')
param environment string

@description('Resource tags applied to supported resources.')
param tags object

var workspaceName = 'log-${projectName}-${environment}'
var dcrName = 'dcr-${projectName}-linux-${environment}'
var actionGroupName = 'ag-${projectName}-${environment}'

module workspace 'br/public:avm/res/operational-insights/workspace:0.16.1' = {
  name: 'deploy-${workspaceName}'
  params: {
    name: workspaceName
    location: location
    skuName: 'PerGB2018'
    dataRetention: 30
    dailyQuotaGb: '1'
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
    tags: tags
  }
}

module dataCollectionRule 'br/public:avm/res/insights/data-collection-rule:0.11.0' = {
  name: 'deploy-${dcrName}'
  params: {
    name: dcrName
    location: location
    dataCollectionRuleProperties: {
      kind: 'Linux'
      dataSources: {
        performanceCounters: [
          {
            name: 'linuxPerf'
            streams: [
              'Microsoft-Perf'
            ]
            samplingFrequencyInSeconds: 60
            counterSpecifiers: [
              '\\Processor(*)\\% Processor Time'
              '\\Memory(*)\\Available MBytes Memory'
              '\\Logical Disk(*)\\% Used Space'
              '\\Network(*)\\Total Bytes Transmitted'
            ]
          }
        ]
        syslog: [
          {
            name: 'linuxSyslog'
            streams: [
              'Microsoft-Syslog'
            ]
            facilityNames: [
              'auth'
              'authpriv'
              'daemon'
              'syslog'
              'user'
            ]
            logLevels: [
              'Warning'
              'Error'
              'Critical'
              'Alert'
              'Emergency'
            ]
          }
        ]
      }
      destinations: {
        logAnalytics: [
          {
            name: 'centralWorkspace'
            workspaceResourceId: workspace.outputs.resourceId
          }
        ]
      }
      dataFlows: [
        {
          streams: [
            'Microsoft-Perf'
            'Microsoft-Syslog'
          ]
          destinations: [
            'centralWorkspace'
          ]
        }
      ]
    }
    tags: tags
  }
}

module actionGroup 'br/public:avm/res/insights/action-group:0.8.0' = {
  name: 'deploy-${actionGroupName}'
  params: {
    name: actionGroupName
    groupShortName: 'lvm2ha'
    location: 'global'
    tags: tags
  }
}

resource missingHeartbeatAlert 'Microsoft.Insights/scheduledQueryRules@2023-12-01' = {
  name: 'alert-${projectName}-missing-heartbeat-${environment}'
  location: location
  tags: tags
  kind: 'LogAlert'
  properties: {
    displayName: 'Linux VM heartbeat missing'
    description: 'Fires when fewer than four VM scale set instances report during a 15-minute window.'
    severity: 2
    enabled: true
    evaluationFrequency: 'PT5M'
    scopes: [
      workspace.outputs.resourceId
    ]
    windowSize: 'PT15M'
    criteria: {
      allOf: [
        {
          query: 'Heartbeat | where TimeGenerated > ago(15m) | summarize HealthyComputers=dcount(Computer)'
          timeAggregation: 'Count'
          operator: 'LessThan'
          threshold: 4
          failingPeriods: {
            numberOfEvaluationPeriods: 1
            minFailingPeriodsToAlert: 1
          }
        }
      ]
    }
    autoMitigate: true
    actions: {
      actionGroups: [
        actionGroup.outputs.resourceId
      ]
    }
  }
}

resource workbook 'Microsoft.Insights/workbooks@2023-06-01' = {
  name: guid(resourceGroup().id, projectName, environment, 'workbook')
  location: location
  kind: 'shared'
  tags: tags
  properties: {
    displayName: 'Linux VM Two-Region Secure HA'
    category: 'workbook'
    serializedData: string({
      version: 'Notebook/1.0'
      items: [
        {
          type: 1
          content: {
            json: '# Two-region health\nCentral view of VM heartbeats, Syslog, and firewall diagnostics.'
          }
        }
        {
          type: 3
          content: {
            version: 'KqlItem/1.0'
            query: 'Heartbeat | where TimeGenerated > ago(30m) | summarize LastSeen=max(TimeGenerated) by Computer, _ResourceId'
            size: 0
            title: 'Recent VM heartbeats'
            queryType: 0
            resourceType: 'microsoft.operationalinsights/workspaces'
          }
        }
      ]
      fallbackResourceIds: [
        workspace.outputs.resourceId
      ]
    })
  }
}

@description('Resource ID of the Log Analytics workspace.')
output workspaceResourceId string = workspace.outputs.resourceId

@description('Name of the Log Analytics workspace.')
output workspaceName string = workspace.outputs.name

@description('Resource ID of the Linux data collection rule.')
output dataCollectionRuleResourceId string = dataCollectionRule.outputs.resourceId

@description('Resource ID of the monitoring workbook.')
output workbookResourceId string = workbook.id

@description('Principal ID; the workspace has no managed identity.')
output principalId string = ''
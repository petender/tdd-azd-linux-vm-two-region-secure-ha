targetScope = 'resourceGroup'

@description('Azure Developer CLI environment name.')
@minLength(2)
param environment string

@description('Primary Azure region.')
param primaryLocation string = 'eastus2'

@description('Secondary Azure region.')
param secondaryLocation string = 'westus3'

@description('SSH public key used through the private Azure Bastion path.')
@secure()
@minLength(80)
param sshPublicKey string

@description('Principal ID of the azd deployer, populated by Azure Developer CLI.')
param principalId string = ''

@description('Number of VM instances deployed in each region.')
@minValue(2)
param instanceCountPerRegion int = 2

@description('Virtual machine SKU deployed in each region.')
param vmSku string = 'Standard_D2ls_v7'

var projectName = 'lvm2ha'
var uniqueSuffix = uniqueString(resourceGroup().id)
var primaryVnetName = 'vnet-${projectName}-eus2-${environment}'
var secondaryVnetName = 'vnet-${projectName}-wus3-${environment}'
var tags = {
  Environment: environment
  ManagedBy: 'Bicep'
  Project: 'linux-vm-two-region-secure-ha'
  SecurityControl: 'Ignore'
}

resource resourceGroupTags 'Microsoft.Resources/tags@2024-03-01' = {
  name: 'default'
  properties: {
    tags: tags
  }
}

module monitoring 'modules/monitoring.bicep' = {
  name: 'deploy-monitoring'
  params: {
    location: primaryLocation
    projectName: projectName
    environment: environment
    tags: tags
  }
}

module primaryStamp 'modules/regional-stamp.bicep' = {
  name: 'deploy-stamp-eastus2'
  params: {
    location: primaryLocation
    regionCode: 'eus2'
    projectName: projectName
    environment: environment
    vnetAddressPrefix: '10.20.0.0/16'
    firewallSubnetPrefix: '10.20.0.0/26'
    bastionSubnetPrefix: '10.20.1.0/26'
    workloadSubnetPrefix: '10.20.2.0/24'
    firewallPrivateIpAddress: '10.20.0.4'
    loadBalancerPrivateIpAddress: '10.20.2.4'
    adminSourcePrefix: '10.20.1.0/26'
    deployBastionSubnet: true
    dataCollectionRuleResourceId: monitoring.outputs.dataCollectionRuleResourceId
    logAnalyticsWorkspaceResourceId: monitoring.outputs.workspaceResourceId
    sshPublicKey: sshPublicKey
    instanceCount: instanceCountPerRegion
    vmSku: vmSku
    tags: tags
  }
}

module secondaryStamp 'modules/regional-stamp.bicep' = {
  name: 'deploy-stamp-westus3'
  params: {
    location: secondaryLocation
    regionCode: 'wus3'
    projectName: projectName
    environment: environment
    vnetAddressPrefix: '10.30.0.0/16'
    firewallSubnetPrefix: '10.30.0.0/26'
    bastionSubnetPrefix: '10.30.1.0/26'
    workloadSubnetPrefix: '10.30.2.0/24'
    firewallPrivateIpAddress: '10.30.0.4'
    loadBalancerPrivateIpAddress: '10.30.2.4'
    adminSourcePrefix: '10.20.1.0/26'
    deployBastionSubnet: false
    dataCollectionRuleResourceId: monitoring.outputs.dataCollectionRuleResourceId
    logAnalyticsWorkspaceResourceId: monitoring.outputs.workspaceResourceId
    sshPublicKey: sshPublicKey
    instanceCount: instanceCountPerRegion
    vmSku: vmSku
    tags: tags
  }
}

resource primaryVnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: primaryVnetName
}

resource secondaryVnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: secondaryVnetName
}

resource primaryToSecondaryPeering 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = {
  parent: primaryVnet
  name: 'peer-to-westus3'
  properties: {
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: false
    allowGatewayTransit: false
    useRemoteGateways: false
    remoteVirtualNetwork: {
      id: secondaryVnet.id
    }
  }
  dependsOn: [
    primaryStamp
    secondaryStamp
  ]
}

resource secondaryToPrimaryPeering 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = {
  parent: secondaryVnet
  name: 'peer-to-eastus2'
  properties: {
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: false
    allowGatewayTransit: false
    useRemoteGateways: false
    remoteVirtualNetwork: {
      id: primaryVnet.id
    }
  }
  dependsOn: [
    primaryStamp
    secondaryStamp
  ]
}

var bastionPublicIpName = 'pip-bas-${projectName}-${environment}'
var bastionName = 'bas-${projectName}-${environment}'

module bastionPublicIp 'br/public:avm/res/network/public-ip-address:0.13.0' = {
  name: 'deploy-${bastionPublicIpName}'
  params: {
    name: bastionPublicIpName
    location: primaryLocation
    skuName: 'Standard'
    skuTier: 'Regional'
    publicIPAllocationMethod: 'Static'
    availabilityZones: [
      1
      2
      3
    ]
    tags: tags
  }
}

module bastion 'br/public:avm/res/network/bastion-host:0.8.2' = {
  name: 'deploy-${bastionName}'
  params: {
    name: bastionName
    location: primaryLocation
    skuName: 'Standard'
    virtualNetworkResourceId: primaryVnet.id
    bastionSubnetPublicIpResourceId: bastionPublicIp.outputs.resourceId
    enableIpConnect: true
    scaleUnits: 2
    diagnosticSettings: [
      {
        name: 'diag-${bastionName}'
        workspaceResourceId: monitoring.outputs.workspaceResourceId
        logCategoriesAndGroups: [
          {
            categoryGroup: 'allLogs'
          }
        ]
      }
    ]
    tags: tags
  }
  dependsOn: [
    primaryToSecondaryPeering
    secondaryToPrimaryPeering
  ]
}

module globalRouting 'modules/global-routing.bicep' = {
  name: 'deploy-global-routing'
  params: {
    uniqueSuffix: uniqueSuffix
    projectName: projectName
    environment: environment
    primaryPublicIpResourceId: primaryStamp.outputs.firewallPublicIpResourceId
    secondaryPublicIpResourceId: secondaryStamp.outputs.firewallPublicIpResourceId
    logAnalyticsWorkspaceResourceId: monitoring.outputs.workspaceResourceId
    tags: tags
  }
}

@description('Public Traffic Manager URL for the active-active demonstration.')
output SERVICE_URL string = 'http://${globalRouting.outputs.dnsName}'

@description('Traffic Manager DNS name.')
output TRAFFIC_MANAGER_DNS_NAME string = globalRouting.outputs.dnsName

@description('Name of the centralized Log Analytics workspace.')
output LOG_ANALYTICS_WORKSPACE_NAME string = monitoring.outputs.workspaceName

@description('Resource ID of the monitoring workbook.')
output WORKBOOK_RESOURCE_ID string = monitoring.outputs.workbookResourceId

@description('Name of the primary regional VM scale set.')
output PRIMARY_VMSS_NAME string = primaryStamp.outputs.vmScaleSetName

@description('Name of the secondary regional VM scale set.')
output SECONDARY_VMSS_NAME string = secondaryStamp.outputs.vmScaleSetName

@description('Name of the Azure Bastion host.')
output BASTION_NAME string = bastion.outputs.name

@description('Whether azd supplied a deployer principal identifier.')
output DEPLOYER_PRINCIPAL_CONFIGURED bool = !empty(principalId)

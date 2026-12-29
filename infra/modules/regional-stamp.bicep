@description('Azure region for this deployment stamp.')
param location string

@description('Short Azure region code used in resource names.')
param regionCode string

@description('Short project identifier used in resource names.')
param projectName string

@description('Azure Developer CLI environment name.')
param environment string

@description('Virtual network address prefix.')
param vnetAddressPrefix string

@description('Azure Firewall subnet address prefix; must be /26 or larger.')
param firewallSubnetPrefix string

@description('Azure Bastion subnet address prefix; deployed only in the primary region.')
param bastionSubnetPrefix string

@description('Workload subnet address prefix.')
param workloadSubnetPrefix string

@description('Static private IP address assigned to Azure Firewall.')
param firewallPrivateIpAddress string

@description('Static private IP address assigned to the internal load balancer.')
param loadBalancerPrivateIpAddress string

@description('Private Azure Bastion subnet prefix permitted to use SSH.')
param adminSourcePrefix string

@description('Whether to create AzureBastionSubnet in this regional VNet.')
param deployBastionSubnet bool

@description('Resource ID of the Linux data collection rule.')
param dataCollectionRuleResourceId string

@description('Resource ID of the centralized Log Analytics workspace.')
param logAnalyticsWorkspaceResourceId string

@description('SSH public key for private administration through Azure Bastion.')
param sshPublicKey string

@description('Resource tags applied to supported resources.')
param tags object

@description('Number of virtual machine instances in the regional scale set.')
@minValue(2)
param instanceCount int = 2

@description('Virtual machine SKU used by the regional scale set.')
param vmSku string = 'Standard_D2s_v5'

var nsgName = 'nsg-${projectName}-${regionCode}-${environment}'
var routeTableName = 'rt-${projectName}-${regionCode}-${environment}'
var vnetName = 'vnet-${projectName}-${regionCode}-${environment}'
var firewallPolicyName = 'afwp-${projectName}-${regionCode}-${environment}'
var firewallName = 'afw-${projectName}-${regionCode}-${environment}'
var firewallPublicIpName = 'pip-${firewallName}'
var loadBalancerName = 'lbi-${projectName}-${regionCode}-${environment}'
var workloadSubnetName = 'snet-workload-${regionCode}'
var vmScaleSetName = 'vmss-${projectName}-${regionCode}-${environment}'

module networkSecurityGroup 'br/public:avm/res/network/network-security-group:0.5.3' = {
  name: 'deploy-${nsgName}'
  params: {
    name: nsgName
    location: location
    securityRules: [
      {
        name: 'Allow-Firewall-HTTP'
        properties: {
          access: 'Allow'
          direction: 'Inbound'
          priority: 100
          protocol: 'Tcp'
          sourceAddressPrefix: firewallSubnetPrefix
          sourcePortRange: '*'
          destinationAddressPrefix: workloadSubnetPrefix
          destinationPortRange: '80'
        }
      }
      {
        name: 'Allow-AzureLoadBalancer-Probe'
        properties: {
          access: 'Allow'
          direction: 'Inbound'
          priority: 110
          protocol: 'Tcp'
          sourceAddressPrefix: 'AzureLoadBalancer'
          sourcePortRange: '*'
          destinationAddressPrefix: workloadSubnetPrefix
          destinationPortRange: '80'
        }
      }
      {
        name: 'Allow-Bastion-SSH'
        properties: {
          access: 'Allow'
          direction: 'Inbound'
          priority: 120
          protocol: 'Tcp'
          sourceAddressPrefix: adminSourcePrefix
          sourcePortRange: '*'
          destinationAddressPrefix: workloadSubnetPrefix
          destinationPortRange: '22'
        }
      }
      {
        name: 'Deny-All-Inbound'
        properties: {
          access: 'Deny'
          direction: 'Inbound'
          priority: 4096
          protocol: '*'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
    diagnosticSettings: [
      {
        name: 'diag-${nsgName}'
        workspaceResourceId: logAnalyticsWorkspaceResourceId
        logCategoriesAndGroups: [
          {
            categoryGroup: 'allLogs'
          }
        ]
      }
    ]
    tags: tags
  }
}

module routeTable 'br/public:avm/res/network/route-table:0.5.0' = {
  name: 'deploy-${routeTableName}'
  params: {
    name: routeTableName
    location: location
    disableBgpRoutePropagation: true
    routes: [
      {
        name: 'default-via-firewall'
        properties: {
          addressPrefix: '0.0.0.0/0'
          nextHopType: 'VirtualAppliance'
          nextHopIpAddress: firewallPrivateIpAddress
        }
      }
    ]
    tags: tags
  }
}

module virtualNetwork 'br/public:avm/res/network/virtual-network:0.10.2' = {
  name: 'deploy-${vnetName}'
  params: {
    name: vnetName
    location: location
    addressPrefixes: [
      vnetAddressPrefix
    ]
    subnets: concat([
      {
        name: 'AzureFirewallSubnet'
        addressPrefix: firewallSubnetPrefix
      }
      {
        name: workloadSubnetName
        addressPrefix: workloadSubnetPrefix
        networkSecurityGroupResourceId: networkSecurityGroup.outputs.resourceId
        routeTableResourceId: routeTable.outputs.resourceId
        defaultOutboundAccess: false
      }
    ], deployBastionSubnet ? [
      {
        name: 'AzureBastionSubnet'
        addressPrefix: bastionSubnetPrefix
      }
    ] : [])
    tags: tags
  }
}

module firewallPublicIp 'br/public:avm/res/network/public-ip-address:0.13.0' = {
  name: 'deploy-${firewallPublicIpName}'
  params: {
    name: firewallPublicIpName
    location: location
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

module loadBalancer 'br/public:avm/res/network/load-balancer:0.8.0' = {
  name: 'deploy-${loadBalancerName}'
  params: {
    name: loadBalancerName
    location: location
    skuName: 'Standard'
    skuTier: 'Regional'
    frontendIPConfigurations: [
      {
        name: 'frontend-private'
        subnetResourceId: '${virtualNetwork.outputs.resourceId}/subnets/${workloadSubnetName}'
        privateIPAddress: loadBalancerPrivateIpAddress
      }
    ]
    backendAddressPools: [
      {
        name: 'backend-vmss'
      }
    ]
    probes: [
      {
        name: 'probe-http-healthz'
        protocol: 'Http'
        port: 80
        requestPath: '/healthz'
        intervalInSeconds: 5
        numberOfProbes: 2
      }
    ]
    loadBalancingRules: [
      {
        name: 'rule-http'
        frontendIPConfigurationName: 'frontend-private'
        backendAddressPoolName: 'backend-vmss'
        probeName: 'probe-http-healthz'
        protocol: 'Tcp'
        frontendPort: 80
        backendPort: 80
        enableFloatingIP: false
        idleTimeoutInMinutes: 4
        loadDistribution: 'Default'
        disableOutboundSnat: true
      }
    ]
    diagnosticSettings: [
      {
        name: 'diag-${loadBalancerName}'
        workspaceResourceId: logAnalyticsWorkspaceResourceId
        metricCategories: [
          {
            category: 'AllMetrics'
          }
        ]
      }
    ]
    tags: tags
  }
}

module firewallPolicy 'br/public:avm/res/network/firewall-policy:0.3.6' = {
  name: 'deploy-${firewallPolicyName}'
  params: {
    name: firewallPolicyName
    location: location
    tier: 'Standard'
    threatIntelMode: 'Alert'
    ruleCollectionGroups: [
      {
        name: 'rcg-workload'
        priority: 200
        ruleCollections: [
          {
            name: 'rc-dnat-http'
            priority: 100
            ruleCollectionType: 'FirewallPolicyNatRuleCollection'
            action: {
              type: 'Dnat'
            }
            rules: [
              {
                name: 'dnat-http-to-load-balancer'
                ruleType: 'NatRule'
                ipProtocols: [
                  'TCP'
                ]
                sourceAddresses: [
                  '*'
                ]
                destinationAddresses: [
                  firewallPublicIp.outputs.ipAddress
                ]
                destinationPorts: [
                  '80'
                ]
                translatedAddress: loadBalancerPrivateIpAddress
                translatedPort: '80'
              }
            ]
          }
          {
            name: 'rc-monitor-egress'
            priority: 200
            ruleCollectionType: 'FirewallPolicyFilterRuleCollection'
            action: {
              type: 'Allow'
            }
            rules: [
              {
                name: 'allow-required-fqdns'
                ruleType: 'ApplicationRule'
                sourceAddresses: [
                  workloadSubnetPrefix
                ]
                protocols: [
                  {
                    protocolType: 'Https'
                    port: 443
                  }
                  {
                    protocolType: 'Http'
                    port: 80
                  }
                ]
                targetFqdns: [
                  '*.ubuntu.com'
                  '*.canonical.com'
                  '*.azure.com'
                  '*.azure.net'
                  '*.microsoft.com'
                  '*.microsoftonline.com'
                  '*.windows.net'
                ]
              }
            ]
          }
        ]
      }
    ]
    tags: tags
  }
}

module azureFirewall 'br/public:avm/res/network/azure-firewall:0.11.1' = {
  name: 'deploy-${firewallName}'
  params: {
    name: firewallName
    location: location
    azureSkuTier: 'Standard'
    virtualNetworkResourceId: virtualNetwork.outputs.resourceId
    publicIPResourceID: firewallPublicIp.outputs.resourceId
    firewallPrivateIpAddress: firewallPrivateIpAddress
    firewallPolicyId: firewallPolicy.outputs.resourceId
    availabilityZones: [
      1
      2
      3
    ]
    threatIntelMode: 'Alert'
    diagnosticSettings: [
      {
        name: 'diag-${firewallName}'
        workspaceResourceId: logAnalyticsWorkspaceResourceId
        logCategoriesAndGroups: [
          {
            categoryGroup: 'allLogs'
          }
        ]
        metricCategories: [
          {
            category: 'AllMetrics'
          }
        ]
      }
    ]
    tags: tags
  }
}

var cloudInit = '''#cloud-config
package_update: true
packages:
  - nginx
write_files:
  - path: /etc/nginx/sites-available/default
    permissions: '0644'
    content: |
      server {
        listen 80 default_server;
        server_name _;
        location = /healthz {
          access_log off;
          add_header Content-Type text/plain;
          return 200 'healthy\n';
        }
        location / {
          root /var/www/html;
          index index.html;
        }
      }
  - path: /usr/local/sbin/render-region-page
    permissions: '0755'
    content: |
      #!/usr/bin/env bash
      cat > /var/www/html/index.html <<EOF
      <!doctype html>
      <html lang="en">
      <head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Linux VM HA</title></head>
      <body style="font-family: sans-serif; margin: 3rem; max-width: 46rem">
      <h1>Linux VM two-region secure HA</h1>
      <dl><dt>Region</dt><dd>__LOCATION__</dd><dt>Scale set</dt><dd>__VMSS__</dd><dt>Host</dt><dd>$(hostname)</dd></dl>
      <p>Traffic Manager routed this request through Azure Firewall and a regional internal load balancer.</p>
      </body></html>
      EOF
runcmd:
  - /usr/local/sbin/render-region-page
  - systemctl enable nginx
  - systemctl restart nginx
'''
var cloudInitWithRegion = replace(cloudInit, '__LOCATION__', location)
var renderedCloudInit = replace(cloudInitWithRegion, '__VMSS__', vmScaleSetName)

module vmScaleSet 'br/public:avm/res/compute/virtual-machine-scale-set:0.11.1' = {
  name: 'deploy-${vmScaleSetName}'
  params: {
    name: vmScaleSetName
    location: location
    orchestrationMode: 'Uniform'
    skuName: vmSku
    skuCapacity: instanceCount
    availabilityZones: [
      1
      2
      3
    ]
    zoneBalance: true
    singlePlacementGroup: false
    overprovision: false
    upgradePolicyMode: 'Automatic'
    securityType: 'TrustedLaunch'
    secureBootEnabled: true
    vTpmEnabled: true
    osType: 'Linux'
    imageReference: {
      publisher: 'Canonical'
      offer: 'ubuntu-24_04-lts'
      sku: 'server'
      version: 'latest'
    }
    osDisk: {
      createOption: 'FromImage'
      caching: 'ReadWrite'
      diskSizeGB: 30
      deleteOption: 'Delete'
      managedDisk: {
        storageAccountType: 'StandardSSD_LRS'
      }
    }
#disable-next-line use-secure-value-for-secure-inputs
    adminUsername: 'azureuser'
#disable-next-line use-secure-value-for-secure-inputs
    adminPassword: uniqueString(resourceGroup().id, vmScaleSetName, 'password-disabled')
    disablePasswordAuthentication: true
    publicKeys: [
      {
        path: '/home/azureuser/.ssh/authorized_keys'
        keyData: sshPublicKey
      }
    ]
    customData: renderedCloudInit
    provisionVMAgent: true
    enableAutomaticUpdates: true
    patchMode: 'ImageDefault'
    bootDiagnosticEnabled: true
    managedIdentities: {
      systemAssigned: true
    }
    nicConfigurations: [
      {
        name: 'nic-primary'
        enableAcceleratedNetworking: false
        ipConfigurations: [
          {
            name: 'ipconfig-primary'
            properties: {
              primary: true
              privateIPAddressVersion: 'IPv4'
              subnet: {
                id: '${virtualNetwork.outputs.resourceId}/subnets/${workloadSubnetName}'
              }
              loadBalancerBackendAddressPools: [
                {
                  id: resourceId('Microsoft.Network/loadBalancers/backendAddressPools', loadBalancerName, 'backend-vmss')
                }
              ]
            }
          }
        ]
      }
    ]
    extensionHealthConfig: {
      enabled: true
      protocol: 'http'
      port: 80
      requestPath: '/healthz'
      intervalInSeconds: 5
      numberOfProbes: 2
      gracePeriod: 600
    }
    automaticRepairsPolicyEnabled: true
    gracePeriod: 'PT30M'
    diagnosticSettings: [
      {
        name: 'diag-${vmScaleSetName}'
        workspaceResourceId: logAnalyticsWorkspaceResourceId
        metricCategories: [
          {
            category: 'AllMetrics'
          }
        ]
      }
    ]
    tags: tags
  }
  dependsOn: [
    azureFirewall
    loadBalancer
  ]
}

resource vmScaleSetExisting 'Microsoft.Compute/virtualMachineScaleSets@2024-11-01' existing = {
  name: vmScaleSetName
}

resource azureMonitorAgent 'Microsoft.Compute/virtualMachineScaleSets/extensions@2024-11-01' = {
  parent: vmScaleSetExisting
  name: 'AzureMonitorLinuxAgent'
  properties: {
    publisher: 'Microsoft.Azure.Monitor'
    type: 'AzureMonitorLinuxAgent'
    typeHandlerVersion: '1.36'
    autoUpgradeMinorVersion: true
    enableAutomaticUpgrade: true
  }
  dependsOn: [
    vmScaleSet
  ]
}

resource dataCollectionRuleAssociation 'Microsoft.Insights/dataCollectionRuleAssociations@2024-03-11' = {
  name: 'assoc-${vmScaleSetName}'
  scope: vmScaleSetExisting
  properties: {
    dataCollectionRuleId: dataCollectionRuleResourceId
    description: 'Collect Linux performance counters and warning-or-higher Syslog with Azure Monitor Agent.'
  }
  dependsOn: [
    azureMonitorAgent
  ]
}

resource dataCollectionRule 'Microsoft.Insights/dataCollectionRules@2023-03-11' existing = {
  name: last(split(dataCollectionRuleResourceId, '/'))
}

resource monitoringMetricsPublisher 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(dataCollectionRule.id, vmScaleSetName, '3913510d-42f4-4e42-8a64-420c390055eb')
  scope: dataCollectionRule
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '3913510d-42f4-4e42-8a64-420c390055eb')
    principalId: vmScaleSet.outputs.?systemAssignedMIPrincipalId ?? ''
    principalType: 'ServicePrincipal'
  }
}

@description('Resource ID of the regional virtual network.')
output resourceId string = virtualNetwork.outputs.resourceId

@description('Name of the regional virtual network.')
output resourceName string = virtualNetwork.outputs.name

@description('Name of the regional virtual network.')
output virtualNetworkName string = virtualNetwork.outputs.name

@description('Resource ID of the Azure Firewall public IP address.')
output firewallPublicIpResourceId string = firewallPublicIp.outputs.resourceId

@description('Name of the regional virtual machine scale set.')
output vmScaleSetName string = vmScaleSet.outputs.name

@description('System-assigned managed identity principal ID.')
output principalId string = vmScaleSet.outputs.?systemAssignedMIPrincipalId ?? ''
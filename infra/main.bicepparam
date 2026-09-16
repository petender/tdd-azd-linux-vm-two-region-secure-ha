using 'main.bicep'

param environment = readEnvironmentVariable('AZURE_ENV_NAME', 'lvm2ha-demo')
param primaryLocation = readEnvironmentVariable('AZURE_LOCATION', 'eastus2')
param secondaryLocation = readEnvironmentVariable('AZURE_SECONDARY_LOCATION', 'westus3')
param principalId = readEnvironmentVariable('AZURE_PRINCIPAL_ID', '')
param sshPublicKey = readEnvironmentVariable('AZURE_SSH_PUBLIC_KEY', '')
param instanceCountPerRegion = 2
param vmSku = 'Standard_D2ls_v7'

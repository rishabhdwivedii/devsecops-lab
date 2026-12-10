param location string = resourceGroup().location
param keyVaultName string
param webAppName string

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  properties: {
    tenantId: subscription().tenantId
    sku: { family: 'A', name: 'standard' }
    enableRbacAuthorization: true
    // LAB FINDING (IaC): purge protection is off. Fix: enablePurgeProtection: true
    enableSoftDelete: true
  }
}

resource plan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: '${webAppName}-plan'
  location: location
  kind: 'linux'
  sku: { name: 'B1' }
  properties: { reserved: true }
}

resource web 'Microsoft.Web/sites@2023-12-01' = {
  name: webAppName
  location: location
  properties: {
    serverFarmId: plan.id
    // LAB FINDING (IaC): HTTP allowed and weak TLS. Fix: httpsOnly: true, minTlsVersion: '1.2'
    httpsOnly: false
    siteConfig: {
      linuxFxVersion: 'NODE|20-lts'
      minTlsVersion: '1.0'
    }
  }
}

output webAppUrl string = 'https://${web.properties.defaultHostName}'

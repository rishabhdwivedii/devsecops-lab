# AZ-400 Lab: DevSecOps pipeline that blocks insecure code

Learning path: [Implement security and validate code bases for compliance](https://learn.microsoft.com/en-us/training/paths/az-400-implement-security-validate-code-bases-compliance/)

Time: about 90 minutes. Cost: a few cents (Basic App Service plan plus Key Vault). Delete the resource group at the end.

This repo already contains every lab file described in section 5. Fork or clone it, then start at Step 0.

## 1. What you will build

A small, deliberately vulnerable Node.js app, plus a set of automated security gates. Each gate catches one class of problem before the code ships.

```mermaid
flowchart LR
    Dev["Developer pushes code"] --> GH["GitHub repo"]

    subgraph GitHub_Security["GitHub (runs on every push / PR)"]
        SS["Secret scanning + push protection"]
        DB["Dependabot alerts + updates"]
        DR["Dependency review (PR gate)"]
        CQ["CodeQL (SAST)"]
    end

    GH --> SS
    GH --> DB
    GH --> DR
    GH --> CQ

    GH -->|"trigger"| ADO["Azure Pipelines"]

    subgraph ADO_Pipeline["Azure Pipelines"]
        B["Build + test (secret from variable group)"]
        M["Microsoft Security DevOps (IaC scan, fails build)"]
        D["Optional: deploy + OWASP ZAP (DAST)"]
        B --> M --> D
    end

    ADO --> B
    SS --> DFC["Defender for Cloud: DevOps security"]
    CQ --> DFC
    DB --> DFC
    M --> DFC
    D --> AS["Azure App Service"]
```

Which gate catches what:

| Risk | Gate | Where it runs | Planted example |
|---|---|---|---|
| Leaked credentials | Secret scanning, push protection | GitHub | A fake token you commit |
| Vulnerable or non-compliant libraries | Dependabot, dependency review | GitHub | `lodash@4.17.15`, `express@4.17.1` |
| Insecure code you wrote | CodeQL (SAST) | GitHub Actions | SQL injection in `/user`, XSS in `/hello` |
| Insecure infrastructure | Microsoft Security DevOps (IaC) | Azure Pipelines | `httpsOnly: false`, TLS 1.0, no purge protection |
| Insecure running app | OWASP ZAP baseline (DAST, optional) | Azure Pipelines | The deployed site |
| Central visibility | Defender for Cloud DevOps security | Azure portal | All of the above in one view |

## 2. Definitions

| Term | Meaning |
|---|---|
| DevSecOps | Security checks built into the delivery pipeline ("shift left"), not bolted on at the end. |
| SAST | Static Application Security Testing: analyzes source code without running it. CodeQL is SAST. |
| DAST | Dynamic Application Security Testing: attacks the running app from outside. OWASP ZAP is DAST. |
| SCA | Software Composition Analysis: finds known vulnerabilities and bad licences in third-party dependencies. Dependabot and dependency review are SCA. |
| IaC scanning | Checks infrastructure code (Bicep, Terraform, ARM) for insecure settings before it is deployed. |
| Secret scanning | Detects credentials (tokens, keys) committed to a repo. Push protection blocks the push before it lands. |
| GitHub Advanced Security (GHAS) | The GitHub feature set for code scanning, secret scanning and dependency review. Free for public repos, licensed for private. |
| CodeQL | GitHub's code analysis engine. It treats code as a database and queries it for vulnerability patterns. |
| Dependabot | Opens alerts and pull requests when a dependency has a known vulnerability or update. |
| Microsoft Security DevOps (MSDO) | An Azure DevOps and GitHub extension that runs several open-source scanners (template analyzer, Checkov, Trivy and others) and can fail the build. |
| Variable group | An Azure DevOps library object that holds shared variables. Secret variables are masked in logs. |
| Service connection | A stored identity Azure DevOps uses to reach Azure or GitHub. Workload identity federation (WIF) means no stored secret. |
| Microsoft Defender for Cloud, DevOps security | Connects to GitHub or Azure DevOps and shows code, secret, dependency and IaC findings in the Azure portal. |
| Key Vault | Azure's secret store. This lab keeps one for the IaC scan only (see section 10). |

## 3. Prerequisites

- Azure subscription where you can create resources
- Azure DevOps organization and project (examples below use `https://dev.azure.com/risdwivedi` and project `project`)
- GitHub account (examples use `rishabhdwivedii`) with permission to create a repo
- Installed locally: Azure CLI, Git, Node.js 20, PowerShell

Set these once in your shell. Replace the values with yours.

```powershell
$SubscriptionId = '<subscription-id>'
$TenantId       = '<tenant-id>'
$AdoOrg         = 'https://dev.azure.com/risdwivedi'
$AdoProject     = 'project'
$GitHubUser     = 'rishabhdwivedii'
$RepoName       = 'devsecops-lab'
```

## 4. Lab flow

```mermaid
flowchart TD
    S0["Step 0: Sign in, select subscription"] --> S1["Step 1: Create the GitHub repo and push the lab files"]
    S1 --> S2["Step 2: Deploy Azure resources with Bicep"]
    S2 --> S3["Step 3: Create the ADO variable group with the secret"]
    S3 --> S4["Step 4: Create the ADO pipeline and authorize it"]
    S4 --> S5["Step 5: Turn on GitHub security features"]
    S5 --> S6["Step 6: Trigger each gate and review the findings"]
    S6 --> S7["Step 7: Connect Defender for Cloud"]
    S7 --> S8["Step 8: Fix the findings, pipeline goes green"]
    S8 --> S9["Step 9: Cleanup"]
```

## 5. The lab files and what each does

```
devsecops-lab/
  app/
    package.json               Old, vulnerable dependencies on purpose
    server.js                  Planted SQL injection, XSS; reads API_KEY from the environment
  infra/
    main.bicep                 Key Vault + App Service with insecure settings on purpose
  scripts/
    setup.ps1                  Creates the resource group and deploys main.bicep
  .github/
    dependabot.yml             Dependabot config for npm and GitHub Actions
    workflows/
      codeql.yml               CodeQL scan on push, PR and weekly
      dependency-review.yml    Fails PRs with high-severity or GPL dependencies
  azure-pipelines.yml          Build and test, MSDO IaC scan, optional deploy and ZAP
```

How the secret is handled: `server.js` never contains the secret. It reads `process.env.API_KEY`. The pipeline maps the masked variable `api-key` from the variable group into that environment variable.

How the IaC gate works: the `MicrosoftSecurityDevOps@1` task runs the Template Analyzer against `infra/main.bicep`. With `break: true` it fails the build when it finds High or Critical results.

## 6. Step by step

### Step 0: Sign in and select the subscription

```powershell
az login --tenant $TenantId
az account set --subscription $SubscriptionId
az extension add --name azure-devops
az devops configure -d organization=$AdoOrg project=$AdoProject
```

What it does: points the Azure CLI and Azure DevOps CLI at the right subscription, org and project, so later commands need no extra flags.

### Step 1: Create the GitHub repo and push

1. Fork this repo, or create your own empty repo named `devsecops-lab` (public if you want free GHAS features, with no README, .gitignore or licence) and push these files to it:

```powershell
git clone https://github.com/rishabhdwivedii/devsecops-lab.git
cd devsecops-lab
git remote set-url origin https://github.com/$GitHubUser/$RepoName.git
git push -u origin main
```

Why GitHub: secret scanning, Dependabot, CodeQL and the Defender connector all live there. Azure Pipelines builds from the GitHub repo.

### Step 2: Deploy Azure resources

```powershell
.\scripts\setup.ps1
```

What it does: creates `rg-devsecops-lab` and deploys `infra/main.bicep` (Key Vault and Linux App Service). Note the names it prints: `kv-devsecops-<n>` and `app-devsecops-<n>`. Put the web app name into the `webAppName` variable at the top of `azure-pipelines.yml`.

### Step 3: Create the variable group with the secret

```powershell
az pipelines variable-group create --name devsecops-lab-secrets --authorize true --variables placeholder=1
$gid = az pipelines variable-group list --group-name devsecops-lab-secrets --query "[0].id" -o tsv
az pipelines variable-group variable create --group-id $gid --name api-key --value 'lab-demo-value-not-real' --secret true
az pipelines variable-group variable delete --group-id $gid --name placeholder --yes
```

What it does: stores `api-key` as a masked secret. (A group must be created with at least one variable, hence the placeholder.)

### Step 4: Create and authorize the pipeline

```powershell
# Find the existing GitHub service connection (create one in Project settings > Service connections if none)
az devops service-endpoint list --query "[?type=='github'].{name:name,id:id}" -o table

az pipelines create --name devsecops-lab `
  --repository "$GitHubUser/$RepoName" --repository-type github --branch main `
  --yml-path azure-pipelines.yml --service-connection <github-service-connection-id> `
  --skip-first-run true
```

The optional deploy stage needs an Azure Resource Manager service connection. Set its name in the `azureServiceConnection` variable in `azure-pipelines.yml`, then authorize it:

```powershell
az devops service-endpoint update --id <arm-connection-id> --enable-for-all true
```

Note: `--enable-for-all` lets every pipeline in the project use that connection. For a shared connection, authorize only this pipeline in Project settings > Service connections > Security instead.

### Step 5: Turn on GitHub security features

In the repo: Settings > Advanced Security (or Code security).

| Feature | Setting | Result |
|---|---|---|
| Dependency graph | Enable | Required for Dependabot and dependency review |
| Dependabot alerts and security updates | Enable | Alerts for old `lodash` and `express`, plus auto-PRs |
| Secret scanning and push protection | Enable | Blocks pushes that contain a recognized token |
| Code scanning | Use the committed `codeql.yml` | Alerts for SQL injection and XSS |

Add a branch protection rule on `main` requiring the `analyze` (CodeQL) and `dependency-review` checks.

### Step 6: Trigger each gate

```mermaid
flowchart LR
    T1["Commit a fake token"] --> R1["Push blocked or alert raised"]
    T2["Open PR adding a GPL package"] --> R2["Dependency review fails"]
    T3["Push to main"] --> R3["CodeQL alerts: SQLi, XSS"]
    T4["Run the pipeline"] --> R4["MSDO fails on Bicep findings"]
```

1. Secret scanning: commit a file containing a fake token in a real provider format and push. Push protection should block it. Remove the file from history afterwards.
2. Dependencies: open Security > Dependabot. Then open a PR that adds a GPL-licensed package; the dependency review check should fail.
3. CodeQL: open Security > Code scanning and review the alerts on `/user` (SQL injection) and `/hello` (XSS).
4. IaC: run the pipeline. The "Microsoft Security DevOps (IaC)" step fails with Template Analyzer errors (TA-000015, TA-000016, TA-000017, TA-000019, AZR-000355). That is the gate working.

### Step 7: Connect Defender for Cloud

1. Azure portal > Microsoft Defender for Cloud > Environment settings > Add environment > GitHub (and/or Azure DevOps).
2. Authorize your GitHub account and select the repo.
3. Open DevOps security and review findings from code scanning, secrets, dependencies and IaC in one place.

This replaces running separate container scans: the findings from GHAS and MSDO are surfaced centrally.

### Step 8: Fix the findings

| Finding | Fix |
|---|---|
| SQL injection (`server.js`) | Use a parameterized query: `db.all('SELECT * FROM users WHERE name = ?', [req.query.name], cb)` |
| XSS (`server.js`) | Escape output: `_.escape(req.query.name)` |
| Old dependencies | Merge the Dependabot PRs, or bump `lodash` to 4.17.21 or later and `express` to 4.21 or later |
| `httpsOnly: false` | `httpsOnly: true` |
| TLS 1.0 | `minTlsVersion: '1.2'` |
| Key Vault purge protection | `enablePurgeProtection: true` |

Push the fixes. CodeQL alerts close and the pipeline passes.

### Optional: DAST with OWASP ZAP

Set the `runDeployAndDast` variable to `true` in `azure-pipelines.yml`. The pipeline deploys to App Service and runs `zap-baseline.py` against the site, publishing the `zap-report` artifact. The deploy needs the ARM service connection from Step 4. The scan needs the site reachable from the build agent.

### Step 9: Cleanup

```powershell
az group delete -n rg-devsecops-lab --yes --no-wait
az pipelines delete --id <pipeline-id> --yes
az pipelines variable-group delete --group-id $gid --yes
```

Also remove the Defender for Cloud connector and, if you created one, the ARM service connection.

## 7. Verification checklist

- [ ] Pipeline run shows the secret as `***` in logs
- [ ] A fake token push is blocked or alerted
- [ ] Dependabot lists alerts for `lodash` and `express`
- [ ] Dependency review fails a PR with a GPL package
- [ ] CodeQL reports SQL injection and XSS
- [ ] MSDO step fails the build on the unfixed Bicep
- [ ] Defender for Cloud DevOps security lists the repo and findings
- [ ] After fixes, CodeQL alerts close and the pipeline is green

## 8. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Forbidden ... Public network access is disabled` when setting a Key Vault secret | A tenant policy forces Key Vault public access off, and enabling it is reverted | Keep the secret in the variable group (as this lab does), or use a self-hosted agent with a private endpoint |
| Run fails immediately with "service connection ... could not be found" | The connection name in the YAML is wrong or not authorized for the pipeline | Fix the name and authorize it (Step 4) |
| `az pipelines runs show` has `validationResults` and no timeline | The YAML failed validation before any job started | Read `validationResults[].message` |
| `az devops extension install` asks for `--publisher-id` and `--extension-id` | Different flag names than `show` | Use `--publisher-id ms-securitydevops --extension-id microsoft-security-devops-azdevops` (it may already be installed) |
| `--query "api-key.isSecret"` fails | A hyphen in a JMESPath key | Quote the key: `` --query "\"api-key\".isSecret" `` or drop `--query` |
| Bicep deploy works but CLI says `web` is not recognized | Wrong command | Use `az webapp show` |

## 9. Reference: AZ-400 topics covered

- Secrets and variable management in pipelines
- Secret scanning and push protection
- Software composition analysis and licence compliance
- Static application security testing with CodeQL
- Infrastructure-as-code security scanning
- Dynamic application security testing
- Security governance with Defender for Cloud

## 10. Notes on this tenant

The Key Vault deployed by Bicep is not read by the pipeline. It exists so the IaC scanner has a resource to flag. If your tenant allows public or private-endpoint access, you can swap the variable group for the `AzureKeyVault@2` task with `SecretsFilter: 'api-key'`.

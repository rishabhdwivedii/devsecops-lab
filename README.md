# DevSecOps lab: pipeline that blocks insecure code

Source of truth: GitHub (`github.com/rishabhdwivedii/devsecops-lab`). CI: Azure Pipelines in `dev.azure.com/risdwivedi/project`.

## 0. Setup
1. Create the GitHub repo `devsecops-lab` and push this folder.
2. Run `scripts/setup.ps1`. It creates the resource group, Key Vault and App Service.
3. Create the ADO variable group `devsecops-lab-secrets` with a secret variable `api-key`.
4. For the optional deploy stage, create an Azure Resource Manager service connection (workload identity federation, scoped to `rg-devsecops-lab`) (this lab reuses the existing `sc-az400-labs-wif`).
5. Install the **Microsoft Security DevOps** extension in the ADO org.
6. Pipelines > New pipeline > GitHub > this repo > existing `azure-pipelines.yml`. Update the variables at the top.

## 1. Secrets management
- The pipeline maps the secret `api-key` from the variable group into `API_KEY`. `server.js` has no hard-coded secret and reads `process.env.API_KEY`.
- Check: run the pipeline and confirm the secret is masked as `***` in logs.
- The Key Vault deployed by Bicep is kept for the IaC scan. This tenant forces Key Vault public network access off, so the pipeline can't read from it. To use `AzureKeyVault@2` instead, you'd need a vault reachable from the agent.

## 2. Secret scanning
- GitHub repo > Settings > Code security: enable **Secret scanning** and **Push protection**.
- Check: commit a fake GitHub token or Azure storage key format and watch the push get blocked or flagged.
- Optional: add `gitleaks` as a pre-commit hook.

## 3. Software composition analysis
- Enable **Dependency graph**, **Dependabot alerts** and **Dependabot security updates**. `.github/dependabot.yml` is included.
- Check: alerts appear for `lodash@4.17.15` and `express@4.17.1`.
- Open a PR that adds a GPL-licensed package. `dependency-review.yml` should fail it.
- Add a branch protection rule on `main` requiring the `dependency-review` and `CodeQL` checks.

## 4. SAST (CodeQL)
- `.github/workflows/codeql.yml` is included. Check Security > Code scanning for the SQL injection in `/user` and the XSS in `/hello`.
- Fix them in a PR (the fixes are in the code comments) and confirm the alerts close.

## 5. IaC scanning
- The MSDO step scans `infra/main.bicep` and fails the build (`break: true`).
- Fix `httpsOnly`, `minTlsVersion` and `enablePurgeProtection`, then re-run to go green.

## 6. Optional DAST
- Set `runDeployAndDast` to `true`. The pipeline deploys to App Service and runs a ZAP baseline scan, publishing `zap-report`.

## 7. Governance (Defender for Cloud)
- Azure portal > Microsoft Defender for Cloud > Environment settings > Add environment > **GitHub** (and/or **Azure DevOps**). Authorize the GitHub account and select the repo.
- Under **DevOps security**, review the findings (code scanning, secrets, dependencies, IaC).
- Prerequisite: **GitHub Advanced Security** must be on for the repo for CodeQL and secret findings. Private repos need a licence, public repos get it for free.

## Cleanup
`az group delete -n rg-devsecops-lab`, then remove the Defender for Cloud connector and the ADO service connection.

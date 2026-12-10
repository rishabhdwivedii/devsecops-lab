# AZ-400 Lab: DevSecOps pipeline that blocks insecure code

Learning path: [Implement security and validate code bases for compliance](https://learn.microsoft.com/en-us/training/paths/az-400-implement-security-validate-code-bases-compliance/)

Time: about 60 minutes. Cost: free (public GitHub repo, Azure DevOps free tier). No Azure resources are deployed.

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
    ADO --> B["Build + test (secret from variable group)"]

    SS --> DFC["Defender for Cloud: DevOps security"]
    CQ --> DFC
    DB --> DFC
```

Which gate catches what:

| Risk | Gate | Where it runs | Planted example |
|---|---|---|---|
| Hard-coded or leaked credentials | Variable group + secret scanning, push protection | Azure DevOps, GitHub | A fake token you commit |
| Vulnerable or non-compliant libraries | Dependabot, dependency review | GitHub | `lodash@4.17.15`, `express@4.17.1` |
| Insecure code you wrote | CodeQL (SAST) | GitHub Actions | SQL injection in `/user`, XSS in `/hello` |
| Central visibility | Defender for Cloud DevOps security | Azure portal | All of the above in one view |

## 2. Definitions

| Term | Meaning |
|---|---|
| DevSecOps | Security checks built into the delivery pipeline ("shift left"), not bolted on at the end. |
| SAST | Static Application Security Testing: analyzes source code without running it. CodeQL is SAST. |
| SCA | Software Composition Analysis: finds known vulnerabilities and bad licences in third-party dependencies. Dependabot and dependency review are SCA. |
| Secret scanning | Detects credentials (tokens, keys) committed to a repo. Push protection blocks the push before it lands. |
| GitHub Advanced Security (GHAS) | The GitHub feature set for code scanning, secret scanning and dependency review. Free for public repos, licensed for private. |
| CodeQL | GitHub's code analysis engine. It treats code as a database and queries it for vulnerability patterns. |
| Dependabot | Opens alerts and pull requests when a dependency has a known vulnerability or update. |
| Variable group | An Azure DevOps library object that holds shared variables. Secret variables are masked in logs. |
| Service connection | A stored identity Azure DevOps uses to reach an external service. This lab only needs one for GitHub. |
| Microsoft Defender for Cloud, DevOps security | Connects to GitHub or Azure DevOps and shows code, secret and dependency findings in the Azure portal. |

## 3. Prerequisites

- Azure subscription (only needed for the Defender for Cloud step)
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
    S1 --> S2["Step 2: Create the ADO variable group with the secret"]
    S2 --> S3["Step 3: Create the ADO pipeline"]
    S3 --> S4["Step 4: Turn on GitHub security features"]
    S4 --> S5["Step 5: Trigger each gate and review the findings"]
    S5 --> S6["Step 6: Connect Defender for Cloud"]
    S6 --> S7["Step 7: Fix the findings"]
    S7 --> S8["Step 8: Cleanup"]
```

## 5. The lab files and what each does

```
devsecops-lab/
  app/
    package.json               Old, vulnerable dependencies on purpose
    server.js                  Planted SQL injection and XSS; reads API_KEY from the environment
  .github/
    dependabot.yml             Dependabot config for npm and GitHub Actions
    workflows/
      codeql.yml               CodeQL scan on push, PR and weekly
      dependency-review.yml    Fails PRs with high-severity or GPL dependencies
  azure-pipelines.yml          Build and test, with the secret from the variable group
```

How the secret is handled: `server.js` never contains the secret. It reads `process.env.API_KEY`. The pipeline maps the masked variable `api-key` from the variable group into that environment variable. In production you would back the group with Azure Key Vault.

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

### Step 2: Create the variable group with the secret

```powershell
az pipelines variable-group create --name devsecops-lab-secrets --authorize true --variables placeholder=1
$gid = az pipelines variable-group list --group-name devsecops-lab-secrets --query "[0].id" -o tsv
az pipelines variable-group variable create --group-id $gid --name api-key --value 'lab-demo-value-not-real' --secret true
az pipelines variable-group variable delete --group-id $gid --name placeholder --yes
```

What it does: stores `api-key` as a masked secret. (A group must be created with at least one variable, hence the placeholder.)

### Step 3: Create the pipeline

```powershell
# Find the existing GitHub service connection (create one in Project settings > Service connections if none)
az devops service-endpoint list --query "[?type=='github'].{name:name,id:id}" -o table

az pipelines create --name devsecops-lab `
  --repository "$GitHubUser/$RepoName" --repository-type github --branch main `
  --yml-path azure-pipelines.yml --service-connection <github-service-connection-id> `
  --skip-first-run true

az pipelines run --name devsecops-lab --branch main
```

Check: the run succeeds and the "Install and test" log never shows the secret value.

### Step 4: Turn on GitHub security features

In the repo: Settings > Advanced Security (or Code security).

| Feature | Setting | Result |
|---|---|---|
| Dependency graph | Enable | Required for Dependabot and dependency review |
| Dependabot alerts and security updates | Enable | Alerts for old `lodash` and `express`, plus auto-PRs |
| Secret scanning and push protection | Enable | Blocks pushes that contain a recognized token |
| Code scanning | Use the committed `codeql.yml` | Alerts for SQL injection and XSS |

Add a branch protection rule on `main` requiring the `analyze` (CodeQL) and `dependency-review` checks.

### Step 5: Trigger each gate

```mermaid
flowchart LR
    T1["Commit a fake token"] --> R1["Push blocked or alert raised"]
    T2["Open PR adding a GPL package"] --> R2["Dependency review fails"]
    T3["Push to main"] --> R3["CodeQL alerts: SQLi, XSS"]
```

1. Secret scanning: commit a file containing a fake token in a real provider format and push. Push protection should block it. Remove the file from history afterwards.
2. Dependencies: open Security > Dependabot. Then open a PR that adds a GPL-licensed package; the dependency review check should fail.
3. CodeQL: open Security > Code scanning and review the alerts on `/user` (SQL injection) and `/hello` (XSS).

### Step 6: Connect Defender for Cloud

1. Azure portal > Microsoft Defender for Cloud > Environment settings > Add environment > GitHub (and/or Azure DevOps).
2. Authorize your GitHub account and select the repo.
3. Open DevOps security and review the code scanning, secret and dependency findings in one place.

### Step 7: Fix the findings

| Finding | Fix |
|---|---|
| SQL injection (`server.js`) | Use a parameterized query: `db.all('SELECT * FROM users WHERE name = ?', [req.query.name], cb)` |
| XSS (`server.js`) | Escape output: `_.escape(req.query.name)` |
| Old dependencies | Merge the Dependabot PRs, or bump `lodash` to 4.17.21 or later and `express` to 4.21 or later |

Push the fixes. The CodeQL alerts close and the Dependabot alerts clear.

### Step 8: Cleanup

```powershell
az pipelines delete --id <pipeline-id> --yes
az pipelines variable-group delete --group-id $gid --yes
```

Also remove the Defender for Cloud connector, and delete or archive the GitHub repo if you no longer need it.

## 7. Where to observe each thing

Repo: `https://github.com/rishabhdwivedii/devsecops-lab`. Replace the org, project and pipeline ID with yours if they differ.

| What | URL | What to look for |
|---|---|---|
| Security features on/off | https://github.com/rishabhdwivedii/devsecops-lab/settings/security_analysis | Dependabot, secret scanning, push protection enabled |
| Required checks on `main` | https://github.com/rishabhdwivedii/devsecops-lab/settings/branches | Branch rule requiring `analyze` and `dependency-review` |
| Secret scanning alerts | https://github.com/rishabhdwivedii/devsecops-lab/security/secret-scanning | Leaked-secret alerts and push-protection bypasses |
| Dependabot alerts | https://github.com/rishabhdwivedii/devsecops-lab/security/dependabot | Alerts for `lodash`, `express`, `minimist`; open and closed tabs |
| Code scanning (CodeQL) alerts | https://github.com/rishabhdwivedii/devsecops-lab/security/code-scanning | SQL injection, XSS, command injection; status moves to Fixed after a merge |
| Dependency graph | https://github.com/rishabhdwivedii/devsecops-lab/network/dependencies | The npm packages GitHub knows about |
| GitHub Actions runs | https://github.com/rishabhdwivedii/devsecops-lab/actions | CodeQL and Dependency review workflow runs |
| Pull requests (checks, Dependabot PRs) | https://github.com/rishabhdwivedii/devsecops-lab/pulls | Red or green checks on each PR |
| Azure Pipelines runs | https://dev.azure.com/risdwivedi/project/_build?definitionId=66 | Run result, step logs, `***` masking |
| Variable group (secret) | https://dev.azure.com/risdwivedi/project/_library?itemType=VariableGroups | `devsecops-lab-secrets` with a locked `api-key` |
| Service connections | https://dev.azure.com/risdwivedi/project/_settings/adminservices | The GitHub connection used by the pipeline |
| Defender for Cloud overview | https://portal.azure.com/#view/Microsoft_Azure_Security/SecurityMenuBlade/~/overview | Left menu: Environment settings (connectors), DevOps security (findings) |

## 8. Demo playbook: changes to make and what you should see

Run these from a clone of the repo. Each demo uses its own branch so `main` stays clean. Open pull requests from `https://github.com/rishabhdwivedii/devsecops-lab/compare/<branch>?expand=1`.

```mermaid
flowchart TD
    A["Create demo branch"] --> B["Make the change"]
    B --> C["Push the branch"]
    C --> D["Open a PR or run the pipeline"]
    D --> E["Observe the result at the URL from section 7"]
    E --> F["Delete the branch"]
```

### Demo A: secret masking in Azure Pipelines

```powershell
git checkout main; git pull; git checkout -b demo/secret-mask
```

Add this step under `steps:` in `azure-pipelines.yml`:

```yaml
          - script: echo "API_KEY is $API_KEY"
            displayName: Prove masking
            env:
              API_KEY: $(api-key)
```

```powershell
git commit -am "demo: print secret"; git push -u origin demo/secret-mask
az pipelines run --name devsecops-lab --branch demo/secret-mask
```

Observe: the pipeline run log for "Prove masking" prints `API_KEY is ***`. The pipeline only triggers on `main`, so run it manually as above. Clean up: `git checkout main; git branch -D demo/secret-mask; git push origin --delete demo/secret-mask`.

### Demo B: secret scanning and push protection

```powershell
git checkout main; git checkout -b demo/secret
$k = [Convert]::ToBase64String((1..64 | % { Get-Random -Maximum 256 }))
"AZURE_STORAGE_CONNECTION_STRING=DefaultEndpointsProtocol=https;AccountName=demo;AccountKey=$k;EndpointSuffix=core.windows.net" | Set-Content leaked.env
git add leaked.env; git commit -m "demo: add config"; git push -u origin demo/secret
```

Observe: the push is rejected with a `GH013: Repository rule violations ... Push cannot contain secrets` message. If it isn't blocked, check the secret scanning alerts page. If neither happens, the random value wasn't recognised. Create a short-lived GitHub personal access token in your own account, put it in the file instead, and push. Revoke it straight afterwards.

Clean up: `git reset --hard HEAD~1; git checkout main; git branch -D demo/secret`. If an alert was created, close it as "Used in tests".

### Demo C: dependency review blocks a vulnerable package

```powershell
git checkout main; git checkout -b demo/vuln-dep
cd app; npm pkg set dependencies.minimist=1.2.0; cd ..
git commit -am "demo: add vulnerable minimist"; git push -u origin demo/vuln-dep
```

Open the PR. Observe: the `Dependency review` check fails and lists `minimist@1.2.0` with its advisories (high or critical). The PR page shows it as a required check that blocks the merge. Close the PR without merging.

### Demo D: dependency review blocks a licence

Deterministic version that doesn't need a real GPL package. Make a new branch:

```powershell
git checkout main; git checkout -b demo/license
cd app; npm pkg set dependencies.chalk=4.1.2; cd ..
```

In `.github/workflows/dependency-review.yml`, change `deny-licenses:` to `MIT`. Then:

```powershell
git commit -am "demo: deny MIT, add chalk"; git push -u origin demo/license
```

Open the PR. Observe: `Dependency review` fails with a licence violation for `chalk` (MIT). This shows the licence policy mechanism without needing a real GPL package. Close the PR without merging.

### Demo E: CodeQL catches a new vulnerability in a PR

```powershell
git checkout main; git checkout -b demo/cmd-injection
```

Add to `app/server.js`, above `const port`:

```javascript
const { exec } = require('child_process');
app.get('/ping', (req, res) => {
  exec('ping -c 1 ' + req.query.host, (err, out) => res.send(out));
});
```

```powershell
git commit -am "demo: add ping endpoint"; git push -u origin demo/cmd-injection
```

Open the PR. Observe: the `CodeQL` / `analyze` check runs and reports a new "Uncontrolled command line" alert, annotated on the changed lines. The alert also appears under the code scanning page for the branch. Close the PR without merging.

### Demo F: fix the existing CodeQL findings

```powershell
git checkout main; git checkout -b fix/sqli-xss
```

In `app/server.js`, change the two vulnerable handlers:

```javascript
const sql = 'SELECT * FROM users WHERE name = ?';
db.all(sql, [req.query.name], (err, rows) => { ... });
```

```javascript
res.send('<h1>Hello ' + _.escape(req.query.name) + '</h1>');
```

```powershell
git commit -am "fix: parameterize query and escape output"; git push -u origin fix/sqli-xss
```

Open the PR and merge it once checks are green. Observe: after the CodeQL run on `main` finishes, the SQL injection and XSS alerts move to the Closed tab as "Fixed".

### Demo G: fix the vulnerable dependencies

```powershell
git checkout main; git pull; git checkout -b fix/deps
cd app; npm pkg set dependencies.lodash=4.17.21 dependencies.express=4.21.2; cd ..
git commit -am "fix: bump lodash and express"; git push -u origin fix/deps
```

Open the PR and merge it. Observe: the Dependabot alerts for these packages close, and the Azure Pipelines run on `main` still succeeds. You can also merge the PRs Dependabot opens by itself (pull requests page, filter by author `dependabot`).

### Demo H: Defender for Cloud

1. Open the Defender for Cloud overview URL from section 7 and go to Environment settings to confirm the GitHub connector is Connected.
2. Open DevOps security. Observe: the repo is listed with code scanning, secret and dependency finding counts that match GitHub. Findings can take some time to sync after a change.

## 9. Verification checklist

- [ ] Pipeline run succeeds and the secret is masked as `***` in logs
- [ ] A fake token push is blocked or alerted
- [ ] Dependabot lists alerts for `lodash` and `express`
- [ ] Dependency review fails a PR with a GPL package
- [ ] CodeQL reports SQL injection and XSS
- [ ] Defender for Cloud DevOps security lists the repo and findings
- [ ] After fixes, CodeQL alerts close

## 10. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Run fails immediately and no steps appear | The YAML failed validation before any job started | `az pipelines runs show --id <run-id>` and read `validationResults[].message` |
| "variable group ... could not be found or is not authorized" | The group isn't authorized for the pipeline | `az pipelines variable-group update --group-id $gid --authorize true` |
| `--query "api-key.isSecret"` fails | A hyphen in a JMESPath key | Quote the key, or drop `--query` |
| No Dependabot or CodeQL alerts | Features not enabled, or private repo without GHAS licence | Make the repo public or enable GHAS (Step 4) |

## 11. Reference: AZ-400 topics covered

- Secrets and variable management in pipelines
- Secret scanning and push protection
- Software composition analysis and licence compliance
- Static application security testing with CodeQL
- Security governance with Defender for Cloud

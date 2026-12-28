# 📄 MIGRATION REPORT TEMPLATE

Use the following content in `.github/ci-archive/MIGRATION-README.md` and as the Pull Request body:

````markdown
# 🚀 Azure DevOps to GitHub Actions Migration Report

## 📊 Migration Overview

| Metric          | Before (Azure DevOps) | After (GitHub Actions) |
| --------------- | --------------------- | ---------------------- |
| Pipeline Files  | X files               | Y workflows            |
| Pipeline Stages | X stages              | Y jobs                 |
| Pipeline Jobs   | X jobs                | Y jobs/Z steps         |
| Templates       | X templates           | Expanded inline        |

## 🔄 Conversion Diagram

```mermaid
graph LR
    A[Azure DevOps Pipeline] --> B[GitHub Actions Workflow]

    subgraph "Azure DevOps Structure"
        D1[Stage: Build]
        D2[Stage: Test]
        D3[Stage: Deploy]
        D4[Templates]
    end

    subgraph "GitHub Actions Structure"
        G1[Job: build]
        G2[Job: test]
        G3[Job: deploy]
        G4[Expanded inline]
    end

    D1 --> G1
    D2 --> G2
    D3 --> G3
    D4 --> G4
```

## 🔧 Key Transformations

### Stage/Job Conversions

- Azure DevOps stages → GitHub Actions jobs with `needs:` dependencies
- Azure DevOps jobs → GitHub Actions job steps
- Template expansions → Inline workflow code
- Pool specifications → `runs-on:` runner selections
- Azure DevOps tasks → Equivalent GitHub Actions or shell commands

### Task and Variable Mappings

- `NodeTool@0` → `actions/setup-node@v4`
- `DotNetCoreCLI@2` → `actions/setup-dotnet@v4` + `run` commands
- `PublishBuildArtifacts@1` → `actions/upload-artifact@v4`
- `DownloadBuildArtifacts@1` → `actions/download-artifact@v4`
- Variable groups → Environment variables and organization/repository secrets and variables
- Deployment environments → GitHub Actions environments with protection rules

### Structural Changes

- Expanded all template references inline
- Converted `dependsOn:` to `needs:` for job dependencies
- Enhanced security with proper secret and variable management
- Added environment protection rules for deployments
- Improved artifact management between jobs

## ✅ Validation Results

### Linting Results

```
[VALIDATION_OUTPUT_ACTIONLINT]
```

### Manual Verification Checklist

- [x] YAML syntax validated
- [x] All actions properly versioned
- [x] Job dependencies verified
- [x] Environment variables migrated
- [x] Secrets and variables properly referenced
- [x] Translated triggers match the original YAML (kept commented until switch-over)

## ⏯️ Triggers (inactive until switch-over)

The workflow currently runs **only manually** (`workflow_dispatch`). The original
triggers are translated and kept as comments under `workflow_dispatch:`, ready
to enable at switch-over.

| Azure DevOps trigger | GitHub equivalent (commented) | Confirmed? | Notes |
| -------------------- | ----------------------------- | ---------- | ----- |
| `trigger:` (or implicit CI on all branches) | `push:` ... | Not confirmed — YAML only | Pipeline settings can override YAML CI triggers |
| `pr:` / Azure Repos branch policy | `pull_request:` ... | Not confirmed — YAML only | Azure Repos PR validation comes from branch policies |
| `schedules:` | `schedule:` ... | Not confirmed — YAML only | GitHub runs schedules on the default branch only; no `always: false` equivalent |

[Mark a trigger "Confirmed" only if the Azure DevOps pipeline settings or branch
policies were supplied. Explain any trigger with no GitHub equivalent.]

## 🖥️ Runners

Runner mapping source: [task prompt / `.github/runner-mapping.yml` / knowledge base / none found]

| Job | Azure DevOps pool | OS source → OS | GitHub `runs-on` | Notes |
| --- | ----------------- | -------------- | ---------------- | ----- |
| build | `vmImage: ubuntu-latest` | — | `ubuntu-latest` | Microsoft-hosted |
| test | `Contoso-MDP-Main` | `ImageOverride -equals linux` → linux | group `contoso-vnet-runners`, labels `[contoso-linux-x64]` | Source Ubuntu 24.04 → GitHub Ubuntu latest |
| package | `Contoso-MDP-Main` | no demand → windows (**pool default from the runner mapping**; not visible in the YAML) | group `contoso-vnet-runners`, labels `[contoso-windows-x64]` | Source Windows Server 2025 → GitHub Windows latest |
| lint | `Contoso-Mixed` (self-hosted) | `Agent.OS -equals Linux` → linux | group `contoso-vnet-runners`, labels `[contoso-linux-x64]` | Moved from self-hosted agents (see below) |

For mapped jobs: preinstalled tools and versions may differ from the source
image, especially across OS versions, and `latest` images change over time.
Confirm this repository is allowed to use the runner group. [List any other
demands; GitHub-hosted runners do not have custom capabilities.]

[For jobs moved from a self-hosted or scale set pool:] Software installed on the
old agents will not be on the new runner unless the workflow installs it. The
job may also rely on files kept on the old machine (tools, caches, certificates,
working folders) or on network access, such as firewall rules or on-premises
hosts, that the new runner needs too. Other demands on these jobs: [list, or
"none"].

### ⚠️ Runner decisions needed

[Omit this section if every job has a runner. Otherwise list each job that has
`runs-on: runner-decision-required`, its Azure pool, and why: pool not in the
mapping, pool listed without a runner, OS unknown (for example a pool with
agents of both systems and no `Agent.OS` demand), job tied to one machine, or no
mapping supplied. These jobs cannot run until a runner is chosen. The actionlint
`unknown label "runner-decision-required"` finding above is expected.]

[For a job tied to one machine (`Agent.Name`, `Agent.ComputerName` or
`Agent.MachineName` demand):] This job asks for one specific agent. Such jobs
often change that machine itself (install software, update files, restart
services). On a fresh temporary runner it could report success without changing
anything, so it needs a decision about where it should run.
## 🔀 Switch-over checklist

Do these in order. The Azure DevOps pipeline keeps running from its unchanged
YAML until step 3.

1. [ ] **Test in non-production.** Merge this migration pull request first:
   GitHub offers a manual run only once the workflow file is on the default
   branch. Merging is safe, because the workflow has no active triggers and the
   Azure DevOps YAML is unchanged. Then run the workflow manually (Actions → Run
   workflow). [For deployment workflows:] **A manual run really deploys**; point
   it at a non-production environment. A manual run does **not** prove that the
   push, PR or schedule triggers work; check those on the first real runs after
   step 4.
2. [ ] **Update any required PR check.** Replace the Azure pipeline's check in
   branch protection, rulesets or Azure Repos branch policies with
   [new job names]. Do steps 2–4 in one short window.
3. [ ] **Disable the Azure DevOps pipeline** [pipeline name]. [For deployment
   pipelines:] **This must be done before step 4**, so Azure DevOps and GitHub
   can never both deploy.
4. [ ] **Switch-over change.** In one small PR, uncomment the triggers in
   [workflow file] and move the Azure DevOps YAML into `.github/ci-archive/`.
   Watch the first push, PR and schedule runs after it merges.

## 🔐 Security Improvements

- Migrated Azure DevOps variables and secrets to GitHub Secrets for secure credential management
- Migrated Azure DevOps configuration variables to GitHub Variables for non-sensitive settings
- Implemented least-privilege permissions model with GitHub token permissions
- Added security scanning integration with marketplace actions
- Enhanced artifact management with proper secret and variable handling
- Used verified marketplace actions for secure integrations
- Separated sensitive credentials into appropriate secret scopes

## 📈 Performance Enhancements

- Added intelligent caching for dependencies and build artifacts
- Optimized job parallelization where dependencies allow
- Reduced build time through efficient marketplace actions
- Implemented proper artifact sharing between jobs

## 🔗 Variable and Secret Requirements

### Required GitHub Secrets

- `DATABASE_CONNECTION_STRING` - Database connection string (from Azure DevOps variable groups)
- `API_KEY` - Application API key
- `DEPLOYMENT_TOKEN` - Deployment service token
- [List other project-specific secrets migrated from Azure DevOps]

### Required GitHub Variables

- `BUILD_CONFIGURATION` - Build configuration (Release/Debug)
- `API_ENDPOINT` - Application API endpoint
- `TARGET_ENVIRONMENT` - Deployment target environment
- [List other project-specific variables migrated from Azure DevOps]

## 🎯 Next Steps

1. **Configure secrets and variables** in GitHub repository settings
2. **Resolve any runner decisions** listed above
3. **Follow the switch-over checklist**: merge this pull request, then start with a manual run in non-production
4. **Monitor execution** for any runtime issues
5. **Update team documentation** with new workflow information
6. **Train team members** on GitHub Actions workflow process

## 📁 Original Azure DevOps Files

The original Azure DevOps pipeline files **remain in place, unchanged**, so the
Azure DevOps pipeline keeps working until switch-over. Step 4 of the switch-over
checklist moves them to `.github/ci-archive/`:

- `azure-pipelines.yml` → `.github/ci-archive/azure-pipelines.yml` (at switch-over)
- Pipeline templates used only by this pipeline → `.github/ci-archive/` with preserved structure (at switch-over)

## 📚 Migration Notes

[Include any specific notes about decisions made during migration,
 potential issues to watch for, or special considerations for this project]

---
*Migration completed by GitHub Copilot Azure DevOps Migration Agent*

````

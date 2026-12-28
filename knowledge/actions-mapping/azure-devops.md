# Azure DevOps to GitHub Actions Mapping Guide

This guide provides a mapping of common Azure DevOps Pipelines syntax and configurations to their equivalent GitHub Actions. Use this as a reference when migrating your CI/CD pipelines from Azure DevOps to GitHub Actions.

## Common Commands Mapping

| Azure DevOps Concept  | GitHub Actions Equivalent                               | Description                     |
| --------------------- | ------------------------------------------------------- | ------------------------------- |
| `trigger:` / `pr:` / `schedules:` | `workflow_dispatch:` + translated triggers as comments | Event triggers (see [Triggers and the two-step switch-over](#triggers-and-the-two-step-switch-over)) |
| `stages:`             | `jobs:` with `needs:`                                   | Multi-stage pipeline structure  |
| `jobs:`               | `jobs:`                                                 | Collection of execution units   |
| `steps:`              | `steps:`                                                | Individual tasks within a job   |
| `pool:`               | `runs-on:`                                              | Execution environment (see [Pool/Agent to Runner Mapping](#poolagent-to-runner-mapping)) |
| `pool: vmImage`       | `runs-on:`                                              | Virtual machine image selection |
| `variables:`          | `env:`                                                  | Environment variables           |
| `variables: - group:` | Organization/Repository secrets and variables           | Variable groups                 |
| `dependsOn:`          | `needs:`                                                | Job dependencies                |
| `condition:`          | `if:`                                                   | Conditional execution           |
| `task:`               | `uses:` or `run:`                                       | Task/action execution           |
| `script:`             | `run:`                                                  | Inline script execution         |
| `bash:`               | `run:` with `shell: bash`                               | Bash script execution           |
| `pwsh:`               | `run:` with `shell: pwsh`                               | PowerShell script execution     |
| `deployment:`         | `jobs:` with `environment:`                             | Deployment jobs                 |
| `environment:`        | `environment:`                                          | Deployment environment          |
| `strategy: matrix:`   | `strategy: matrix:`                                     | Matrix builds                   |
| `container:`          | `container:`                                            | Container jobs                  |
| `services:`           | `services:`                                             | Service containers              |
| `template:`           | Inline expansion                                        | Template references             |
| `parameters:`         | `inputs:` or `env:`                                     | Template parameters             |
| `resources:`          | `uses:` or manual setup                                 | Pipeline resources              |
| `artifact:`           | `actions/upload-artifact` / `actions/download-artifact` | Artifact management             |

## Azure DevOps Tasks to GitHub Actions Mapping

| Azure DevOps Task              | GitHub Actions Equivalent                      | Notes                        |
| ------------------------------ | ---------------------------------------------- | ---------------------------- |
| `NodeTool@0`                   | `actions/setup-node@v4`                        | Node.js setup                |
| `UseDotNet@2`                  | `actions/setup-dotnet@v4`                      | .NET Core setup              |
| `UsePythonVersion@0`           | `actions/setup-python@v5`                      | Python setup                 |
| `JavaToolInstaller@0`          | `actions/setup-java@v4`                        | Java setup                   |
| `GoTool@0`                     | `actions/setup-go@v5`                          | Go setup                     |
| `Npm@1`                        | `run: npm <command>`                           | NPM commands                 |
| `DotNetCoreCLI@2`              | `run: dotnet <command>`                        | .NET Core CLI commands       |
| `Maven@3`                      | `run: mvn <command>`                           | Maven commands               |
| `Gradle@2`                     | `run: gradle <command>`                        | Gradle commands              |
| `VSBuild@1`                    | `run: msbuild` or `microsoft/setup-msbuild@v1` | Visual Studio build          |
| `VSTest@2`                     | `run: vstest.console.exe`                      | Visual Studio test           |
| `PublishBuildArtifacts@1`      | `actions/upload-artifact@v4`                   | Publish artifacts            |
| `DownloadBuildArtifacts@1`     | `actions/download-artifact@v4`                 | Download artifacts           |
| `PublishTestResults@2`         | `actions/upload-artifact@v4` + test reporters  | Publish test results         |
| `PublishCodeCoverageResults@1` | `codecov/codecov-action@v4` or similar         | Code coverage                |
| `Docker@2`                     | `docker/build-push-action@v5`                  | Docker build and push        |
| `Kubernetes@1`                 | `azure/k8s-deploy@v4` or kubectl commands      | Kubernetes deployment        |
| `AzureCLI@2`                   | `azure/cli@v1` or `run: az <command>`          | Azure CLI commands           |
| `AzurePowerShell@5`            | `run:` with Azure PowerShell modules           | Azure PowerShell             |
| `AzureWebApp@1`                | `azure/webapps-deploy@v2`                      | Azure Web App deployment     |
| `AzureFunctionApp@1`           | `azure/functions-action@v1`                    | Azure Functions deployment   |
| `AzureRmWebAppDeployment@4`    | `azure/webapps-deploy@v2`                      | Azure App Service deployment |
| `GitHubRelease@1`              | `softprops/action-gh-release@v1`               | GitHub release creation      |
| `PowerShell@2`                 | `run:` with `shell: pwsh`                      | PowerShell script            |
| `Bash@3`                       | `run:` with `shell: bash`                      | Bash script                  |
| `CmdLine@2`                    | `run:`                                         | Command line script          |
| `CopyFiles@2`                  | `run: cp` or file operations                   | Copy files                   |
| `ArchiveFiles@2`               | `run: tar/zip` commands                        | Archive files                |
| `ExtractFiles@1`               | `run: unzip/tar` commands                      | Extract archives             |
| `DownloadSecureFile@1`         | Secure files as secrets                        | Secure file download         |
| `NuGetCommand@2`               | `run: nuget` commands                          | NuGet operations             |
| `NuGetToolInstaller@1`         | `nuget/setup-nuget@v1`                         | NuGet installer              |
| `Cache@2`                      | `actions/cache@v4`                             | Caching dependencies         |
| `SonarCloudPrepare@1`          | `SonarSource/sonarcloud-github-action@v2`      | SonarCloud analysis          |
| `SonarCloudAnalyze@1`          | Part of SonarCloud action                      | SonarCloud analysis          |

## Configuration Examples

### Basic Pipeline Structure

**Azure DevOps:**
```yaml
trigger:
  branches:
    include:
    - main

pool:
  vmImage: 'ubuntu-latest'

steps:
- task: NodeTool@0
  inputs:
    versionSpec: '16.x'

- script: |
    npm install
    npm test
  displayName: 'Build and Test'
```

**GitHub Actions:**
```yaml
name: CI

on:
  workflow_dispatch:
  # Switch-over: Azure DevOps triggers translated to GitHub syntax. Enable them
  # only after the Azure pipeline is disabled (see the migration report).
  # push:
  #   branches:
  #     - main

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - uses: actions/setup-node@v4
        with:
          node-version: '16.x'

      - name: Build and Test
        run: |
          npm install
          npm test
```

### Multi-Stage Pipeline with Dependencies

**Azure DevOps:**
```yaml
stages:
- stage: Build
  jobs:
  - job: BuildJob
    pool:
      vmImage: 'ubuntu-latest'
    steps:
    - script: echo "Building..."

- stage: Test
  dependsOn: Build
  jobs:
  - job: TestJob
    pool:
      vmImage: 'ubuntu-latest'
    steps:
    - script: echo "Testing..."

- stage: Deploy
  dependsOn: Test
  jobs:
  - deployment: DeployJob
    environment: 'production'
    strategy:
      runOnce:
        deploy:
          steps:
          - script: echo "Deploying..."
```

**GitHub Actions:**
```yaml
name: CI/CD

on:
  workflow_dispatch:
  # Switch-over: no `trigger:` in the Azure YAML means an implicit CI trigger
  # on every branch (branches only, not tags). Enable only after the Azure
  # pipeline is disabled.
  # push:
  #   branches:
  #     - '**'

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: echo "Building..."

  test:
    runs-on: ubuntu-latest
    needs: build
    steps:
      - uses: actions/checkout@v4
      - run: echo "Testing..."

  deploy:
    runs-on: ubuntu-latest
    needs: test
    environment: production
    steps:
      - uses: actions/checkout@v4
      - run: echo "Deploying..."
```

### Variable Groups and Secrets

**Azure DevOps:**
```yaml
variables:
- group: MyVariableGroup
- name: buildConfiguration
  value: 'Release'

steps:
- script: |
    echo "Configuration: $(buildConfiguration)"
    echo "Secret: $(secretVariable)"
```

**GitHub Actions:**
```yaml
env:
  BUILD_CONFIGURATION: 'Release'

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - run: |
          echo "Configuration: $BUILD_CONFIGURATION"
          echo "Secret: ${{ secrets.SECRET_VARIABLE }}"
```

### Matrix Builds

**Azure DevOps:**
```yaml
strategy:
  matrix:
    node_14:
      node_version: '14.x'
    node_16:
      node_version: '16.x'
    node_18:
      node_version: '18.x'

steps:
- task: NodeTool@0
  inputs:
    versionSpec: $(node_version)
```

**GitHub Actions:**
```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    strategy:
      matrix:
        node-version: [14.x, 16.x, 18.x]
    steps:
      - uses: actions/setup-node@v4
        with:
          node-version: ${{ matrix.node-version }}
```

### Template Expansion

**Azure DevOps Template:**
```yaml
# build-template.yml
parameters:
  buildConfiguration: 'Release'

steps:
- script: echo "Building with $(buildConfiguration)"
- task: DotNetCoreCLI@2
  inputs:
    command: 'build'
    configuration: ${{ parameters.buildConfiguration }}
```

**Azure DevOps Pipeline Using Template:**
```yaml
stages:
- stage: Build
  jobs:
  - job: BuildJob
    steps:
    - template: build-template.yml
      parameters:
        buildConfiguration: 'Release'
```

**GitHub Actions (Expanded Inline):**
```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Build
        run: echo "Building with Release"

      - name: Build with .NET
        run: dotnet build --configuration Release
```

### Service Containers

**Azure DevOps:**
```yaml
resources:
  containers:
  - container: redis
    image: redis

pool:
  vmImage: 'ubuntu-latest'

container: redis

services:
  postgres:
    image: postgres:13
    env:
      POSTGRES_PASSWORD: postgres

steps:
- script: echo "Using services..."
```

**GitHub Actions:**
```yaml
jobs:
  build:
    runs-on: ubuntu-latest

    services:
      redis:
        image: redis

      postgres:
        image: postgres:13
        env:
          POSTGRES_PASSWORD: postgres
        options: >-
          --health-cmd pg_isready
          --health-interval 10s
          --health-timeout 5s
          --health-retries 5

    steps:
      - uses: actions/checkout@v4
      - run: echo "Using services..."
```

### Artifact Publishing and Consumption

**Azure DevOps:**
```yaml
# Publishing job
steps:
- task: PublishBuildArtifacts@1
  inputs:
    PathtoPublish: '$(Build.ArtifactStagingDirectory)'
    ArtifactName: 'drop'

# Consuming job
steps:
- task: DownloadBuildArtifacts@1
  inputs:
    artifactName: 'drop'
    downloadPath: '$(System.ArtifactsDirectory)'
```

**GitHub Actions:**
```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: echo "Building..."

      - uses: actions/upload-artifact@v4
        with:
          name: drop
          path: dist/

  deploy:
    runs-on: ubuntu-latest
    needs: build
    steps:
      - uses: actions/download-artifact@v4
        with:
          name: drop
          path: dist/
```

## Triggers and the two-step switch-over

Azure DevOps may still read its YAML from the repository being migrated. If the
migration moved or deleted that YAML, merging it would break the live pipeline.
If the new workflow had live triggers, both systems would run, and for a
deployment pipeline both could deploy. Azure DevOps migrations therefore ship in
two changes:

1. **Migration change** (made by the migrator):
   - The workflow's only active trigger is `workflow_dispatch:`.
   - Every Azure DevOps trigger is translated to GitHub syntax and kept as
     comments directly under `workflow_dispatch:`, introduced by a
     `# Switch-over:` comment, ready to enable.
   - The original Azure DevOps YAML and its templates stay where they are,
     **unchanged**. Do not move, copy or edit them.
   - `.github/ci-archive/MIGRATION-README.md` and the PR body contain the
     switch-over checklist below.
2. **Switch-over change** (made later by the team, small): uncomment the
   triggers and move the Azure DevOps YAML into `.github/ci-archive/`. The
   migrator does not create this change.

The quality gate flags `TODO`, `FIXME`, `CHANGEME`, `PLACEHOLDER` and `XXX`
anywhere in a workflow file, comments included and in any letter case. Write
the trigger comments with `Switch-over:` wording and never use those words.

```yaml
on:
  workflow_dispatch:
  # Switch-over: Azure DevOps triggers translated to GitHub syntax.
  # Enable them only after the Azure pipeline is disabled (see the report).
  # push:
  #   branches:
  #     - main
  #     - 'release/**'
  #   paths-ignore:
  #     - 'docs/**'
  # schedule:
  #   - cron: '0 3 * * 1-5'
```

### Trigger translation

| Azure DevOps | Commented GitHub equivalent | Notes |
| --- | --- | --- |
| No `trigger:` key | `push: branches: ['**']` | Azure runs an **implicit CI trigger on every branch** when `trigger:` is absent. Never write a bare `push:`: in GitHub it also fires on tag pushes, which Azure's implicit trigger does not. |
| `trigger: none` | none | Write `# Switch-over: no CI trigger (trigger: none).` |
| `trigger:` list or `branches: include/exclude` | `push: branches:` / `branches-ignore:` | Includes only → `branches:`. Excludes only → `branches-ignore:`. Both → `branches:` with the excludes as `'!pattern'` entries after the includes (GitHub rejects `branches` and `branches-ignore` on the same event). GitHub's `*` does not match `/`; use `**` where the Azure pattern should cover nested branch names. |
| `paths: include/exclude` | `paths:` / `paths-ignore:` | Same rules as branches. If the Azure trigger has path filters but no branch or tag filters, also write `branches: ['**']`; GitHub does not apply path filters to tag pushes, so without it tag pushes would trigger the workflow. Azure path filters match a folder and everything below it, so `docs` or `docs/*` becomes `docs/**`. |
| `tags: include/exclude` | `push: tags:` | If the Azure trigger lists only tags, write only `tags:`. If it lists branches and tags, write both. |
| `batch: true` | none | No equivalent. Note it in the report; do not add `concurrency:` unless the source has it. |
| No `pr:` key | Depends on where the code lived | GitHub-hosted repo: implicit PR trigger on every branch → `pull_request:`. Azure Repos: `pr:` is ignored; PR validation comes from **branch policies**. |
| `pr: none` | none | |
| `pr: branches/paths` | `pull_request: branches/paths` | `drafts: false` has no trigger filter; note it in the report. |
| `schedules: - cron:` | `schedule: - cron:` | Both use UTC. GitHub runs schedules on the default branch only; Azure runs them on each listed branch. Azure's default `always: false` (run only if the code changed) has no equivalent. Note both in the report. |
| `resources.pipelines[].trigger` | `workflow_run:` | Only once the upstream pipeline is a GitHub workflow too. Note it in the report. |
| `resources.repositories[].trigger` | none | Note it in the report. |

### Triggers the YAML cannot show

The YAML is not always the full picture. Before writing the report, list every
trigger with whether it was confirmed:

- **CI and schedule overrides.** Pipeline settings can override the YAML CI
  trigger, and schedules defined in the UI replace YAML schedules.
- **Azure Repos PR validation.** It comes from branch policies (build
  validation), not from `pr:`. Those policies may also make the pipeline a
  required check.
- **Implicit triggers.** No `trigger:` key means CI on every branch; for GitHub
  repositories, no `pr:` key means PR builds for every branch.

The migrator sees only the repository. Unless the user supplied the Azure DevOps
pipeline settings and branch policies, mark these triggers as
**Not confirmed — YAML only** in the report.

### Deployment pipelines

A pipeline is a deployment pipeline if it has `deployment:` jobs or steps that
change an environment (for example `AzureWebApp@1`, `Kubernetes@1`, or
`AzureCLI@2` scripts that change resources). For these:

- A manual `workflow_dispatch` run **really deploys**. Keep the source's
  environments and branch conditions; do not loosen them.
- The Azure pipeline must be **disabled before** the GitHub triggers are
  enabled, so the two can never both deploy.

### Switch-over checklist (for the report, in this order)

1. **Test in non-production.** Merge the migration pull request first: GitHub
   offers a manual run only once the workflow file is on the default branch.
   Merging is safe, because the workflow has no active triggers and the Azure
   DevOps YAML is unchanged. Then run the workflow manually (Actions → Run
   workflow). A manual run of a deployment workflow really deploys, so point it
   at a non-production environment. A manual run proves steps, secrets and the
   runner; it does **not** prove that the push, PR or schedule triggers work.
   Check those on the first real runs after step 4.
2. **Update any required PR check.** Where branch protection, a ruleset or an
   Azure Repos branch policy requires the Azure pipeline's check, replace it
   with the new workflow's job name(s). Do steps 2–4 in one short window: until
   step 4 merges, PRs wait for a check that is not running yet. The switch-over
   PR itself does run it, because `pull_request` workflows run from the PR's
   version of the file.
3. **Disable the Azure pipeline** (pipeline settings → *Disabled*). For a
   deployment pipeline this must happen **before** step 4.
4. **Switch-over change.** In one small PR: uncomment the triggers and move the
   Azure DevOps YAML (and templates used only by this pipeline) into
   `.github/ci-archive/`. After merge, watch the first push, PR and schedule
   runs.

## Pool/Agent to Runner Mapping

Resolve the pool and demands for **each job**: a job's `pool:` overrides its
stage's, which overrides the pipeline's. Templates can set or pass pools too.
Then apply the first rule that matches:

1. **`pool: server`** (agentless job): no runner. Convert its tasks as their own
   rows describe (for example `ManualValidation@0` → environment approval).
2. **Microsoft-hosted** (`vmImage:`, with or without `name: Azure Pipelines`):
   use the `vmImage` table below.
3. **No pool anywhere**: Azure uses Microsoft-hosted `ubuntu-latest`, so use
   `runs-on: ubuntu-latest`. Pipeline settings can change the default pool, so
   list the job under runner notes as *not confirmed*.
4. **The job asks for one machine**: a demand on `Agent.Name`,
   `Agent.ComputerName` or `Agent.MachineName` (any letter case, any operator).
   Always a runner decision, even if the pool is mapped: such jobs often change
   that machine itself, and on a fresh temporary runner they could succeed
   without doing so.
5. **A pool listed in the runner mapping with a `runner:`**, whose job OS is
   known and that runner has an entry for it: use that entry (see below). This
   covers Managed DevOps Pools, self-hosted pools and scale set pools alike.
6. **Anything else is a runner decision.** That includes a pool not in the
   mapping, a pool listed without `runner:`, an unknown OS, a pool name from a
   variable or parameter that cannot be resolved from the source, retired
   Microsoft-hosted pool names such as `Hosted Ubuntu 1604` or `Hosted VS2017`,
   and no runner mapping at all. There is no catch-all rule for unlisted pools.

Never invent a runner group or label, reuse the Azure pool name as a runner
group, add `self-hosted`, `linux` or `x64`, or fall back to a standard
GitHub-hosted runner for a pool that is not Microsoft-hosted.

### Runner mapping (Managed DevOps Pools, self-hosted and scale set pools)

The YAML alone cannot show what a named pool is or which GitHub runner should
replace it. That comes from a private **runner mapping** file supplied by the
organization. Listing a pool with a `runner:` is the organization's decision to
move its jobs to that runner. The plugin ships only an example with invented
names: `runner-mapping.example.yml` in this skill (knowledge base:
`knowledge/patterns/azure-devops/runner-mapping.example.yml`).

**Format.** `runners:` defines each target runner once, per operating system.
Each `pools:` entry names an Azure DevOps pool and refers to a runner by key:

```yaml
version: 1
runners:
  vnet:
    linux:   { group: contoso-vnet-runners, labels: [contoso-linux-x64],   description: Ubuntu latest, VNet-connected }
    windows: { group: contoso-vnet-runners, labels: [contoso-windows-x64], description: Windows latest, VNet-connected }
pools:
  - name: Contoso-Build        # required; matched ignoring case
    type: self-hosted          # optional, for the report: managed-devops-pool, self-hosted or scale-set
    runner: vnet               # optional; without it the pool is listed but not mapped
    default_os: windows        # optional: linux or windows
    images: { linux: linux }   # optional, Managed DevOps Pools: ImageOverride value -> OS
    source_os: { windows: Windows Server 2022 }  # optional, for the report
    note: text                 # optional, for the report
```

**Where the migrator looks**, in this order. Use the first one found; do not merge
sources:

1. The task prompt: the mapping as inline YAML, or a path to a readable file.
2. `.github/runner-mapping.yml` in the repository being migrated.
3. Cloud agents that read the knowledge base only:
   `knowledge/patterns/azure-devops/runner-mapping.yml` in the knowledge base
   repository.

If none is found, or the file is not valid YAML with `version: 1`, treat it as
no mapping: every pool that is not Microsoft-hosted becomes a runner decision.
A `runner:` key missing from `runners:` makes that pool a runner decision. The
report says which source was used.

**Finding the job's operating system.** Read the job's `pool: demands:` (a
string or a list). Use the first of these that applies, ignoring letter case:

1. `ImageOverride -equals <value>`: look `<value>` up in the pool's `images`.
   A value not listed there, or a pool without `images`, makes the OS unknown.
2. `Agent.OS -equals <value>`: `Linux` → linux, `Windows_NT` → windows.
   Any other value (for example `Darwin`) has no mapped runner: unknown.
3. The pool's `default_os`. Say in the report that the pool default was used,
   because the YAML does not show it.

If both demands are present and disagree, or a value comes from a variable,
parameter or expression the source does not resolve, the OS is unknown. If no
step applies, the OS is unknown: pools with agents of both systems, or with no
agents, have no `default_os` and need the job to state its system. Never infer
the OS from the steps, script type, job name or agent records; Azure DevOps job
records can report the wrong OS for Managed DevOps Pool jobs.

**Writing the mapped runner.** Copy `group` and `labels` from
`runners.<runner>.<os>` exactly:

```yaml
jobs:
  build:
    # Azure pool Contoso-MDP-Main, ImageOverride linux -> VNet-connected runner
    runs-on:
      group: contoso-vnet-runners
      labels: [contoso-linux-x64]
```

actionlint does not know the names of GitHub-hosted larger runners and reports
`label "..." is unknown`. Declare exactly the labels taken from the mapping in
`.github/actionlint.yaml`, merging with any existing file. Despite its name, the
key only tells actionlint that the label exists:

```yaml
self-hosted-runner:
  labels:
    - contoso-linux-x64
```

**Writing a runner decision.** Convert the rest of the job fully, and use a
label that no runner has, so the job cannot run anywhere unintended. The comment
gives the reason:

```yaml
jobs:
  deploy:
    # Runner decision required: Azure pool "Contoso-Legacy" is not in the runner
    # mapping. See "Runner decisions needed" in the migration report.
    runs-on: runner-decision-required
```

Do **not** add `runner-decision-required` to `.github/actionlint.yaml`. The
actionlint `unknown label` finding for it is expected; paste it in the report
and do not change the label to make actionlint pass. The migration quality gate
ignores this one finding.

**Report notes for mapped jobs.**

- List the source OS or image (`source_os`) next to the GitHub runner
  (`description`). Preinstalled tools and versions may differ, especially across
  OS versions, and `latest` images change over time.
- For jobs moved from a **self-hosted or scale set pool**: software installed on
  the old agents will not be on the new runner unless the workflow installs it.
  The job may also rely on files kept on the old machine (tools, caches,
  certificates, working folders) or on network access, such as firewall rules
  or on-premises hosts, that the new runner needs too.
- List every other demand (custom capabilities); GitHub-hosted runners do not
  have them.
- Remind the team to confirm the repository may use the runner group; groups
  can exclude some repositories, such as public ones.

Pool names match the mapping's `name` ignoring case, whether the source uses
`pool: Name` or `pool: { name: Name }`.
## Condition/Expression Mapping

| Azure DevOps Condition                                                    | GitHub Actions Equivalent                |
| ------------------------------------------------------------------------- | ---------------------------------------- |
| `condition: succeeded()`                                                  | Default behavior (no `if:` needed)       |
| `condition: failed()`                                                     | `if: failure()`                          |
| `condition: always()`                                                     | `if: always()`                           |
| `condition: eq(variables['Build.SourceBranch'], 'refs/heads/main')`       | `if: github.ref == 'refs/heads/main'`    |
| `condition: and(succeeded(), eq(variables.isMain, true))`                 | `if: success() && env.IS_MAIN == 'true'` |
| `condition: or(eq(variables.isMaster, true), eq(variables.isMain, true))` | `if: env.IS_MASTER == 'true'             |  | env.IS_MAIN == 'true'` |

## Built-in Variables Mapping

| Azure DevOps Variable               | GitHub Actions Equivalent  |
| ----------------------------------- | -------------------------- |
| `$(Build.SourceBranch)`             | `${{ github.ref }}`        |
| `$(Build.SourceBranchName)`         | `${{ github.ref_name }}`   |
| `$(Build.SourceVersion)`            | `${{ github.sha }}`        |
| `$(Build.Repository.Name)`          | `${{ github.repository }}` |
| `$(Build.BuildId)`                  | `${{ github.run_id }}`     |
| `$(Build.BuildNumber)`              | `${{ github.run_number }}` |
| `$(Build.Reason)`                   | `${{ github.event_name }}` |
| `$(Build.SourcesDirectory)`         | `${{ github.workspace }}`  |
| `$(Agent.OS)`                       | `${{ runner.os }}`         |
| `$(Agent.TempDirectory)`            | `${{ runner.temp }}`       |
| `$(System.DefaultWorkingDirectory)` | `${{ github.workspace }}`  |
| `$(Pipeline.Workspace)`             | `${{ github.workspace }}`  |



---

*This mapping guide is maintained as part of the CI/CD Migration Knowledge Base.*

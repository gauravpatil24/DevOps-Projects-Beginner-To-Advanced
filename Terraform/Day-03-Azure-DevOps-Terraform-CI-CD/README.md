# Day 03: Build a Terraform CI/CD Pipeline with Azure DevOps

## Goal

Build a multi-stage Azure DevOps YAML pipeline that validates Terraform configuration, generates a saved execution plan, publishes that plan as a pipeline artifact, and applies the exact reviewed plan only after an environment approval.

This guide uses:

- Terraform CLI
- Azure DevOps YAML pipelines
- Azure Resource Manager service connection
- Workload Identity Federation (OIDC)
- Azure Blob Storage remote state
- Pipeline artifacts
- Protected Azure DevOps Environments

This is a reference implementation. It does not provision Azure resources.

## 1. Pipeline architecture

```mermaid
flowchart TD
    A["Developer push or pull request"] --> B["Stage 1: Validate"]
    B --> B1["terraform fmt -check"]
    B1 --> B2["terraform init -backend=false"]
    B2 --> B3["terraform validate"]

    B3 --> C{"Main branch run?"}
    C -->|No| D["Finish: no deployment credentials"]
    C -->|Yes| E["Stage 2: Plan"]

    E --> E1["AzureCLI@2 + WIF"]
    E1 --> E2["terraform init with Azure Blob backend"]
    E2 --> E3["terraform plan -out=tfplan"]
    E3 --> F["Publish terraform-plan artifact"]

    F --> G["Protected environment approval"]
    G --> H["Stage 3: Apply"]
    H --> H1["Download artifact from same run"]
    H1 --> H2["terraform init"]
    H2 --> H3["terraform apply tfplan"]
    H3 --> I["Updated state in Azure Blob Storage"]
```

| Event | Validate | Plan | Apply |
|---|---:|---:|---:|
| Pull request to main | Yes | No | No |
| Push to main | Yes | Yes | After approval |
| Feature branch push | No, unless separately configured | No | No |

YAML branch conditions are not a security boundary. Protect the service connection and deployment environment with Azure DevOps resource permissions and checks.

## 2. Prerequisites

Prepare:

1. An Azure subscription and Azure DevOps project.
2. A Git repository connected to Azure Pipelines.
3. A Terraform root module in the `infra/` directory.
4. An Azure Storage Account and private Blob container for remote state.
5. An Azure Resource Manager service connection configured with Workload Identity Federation.
6. The Microsoft DevLabs Terraform extension, which provides `TerraformInstaller@1`.
7. An Azure DevOps Environment named `terraform-dev`, with approval checks configured.

Example repository structure:

```text
application-repository/
├── infra/
│   ├── main.tf
│   ├── variables.tf
│   ├── outputs.tf
│   ├── versions.tf
│   └── .terraform.lock.hcl
├── azure-pipelines-terraform.yml
└── .gitignore
```

Change the working directory in the pipeline if your Terraform root module is stored elsewhere.

## 3. Configure the AzureRM backend

The pipeline must use shared remote state. Do not rely on a local state file on a Microsoft-hosted agent: hosted agents are temporary and later jobs can run on different machines.

Example backend configuration in `infra/versions.tf`:

```hcl
terraform {
  required_version = ">= 1.11.0, < 2.0.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.14.0"
    }
  }

  backend "azurerm" {
    resource_group_name  = "rg-terraform-state"
    storage_account_name = "sttfstateexample"
    container_name       = "tfstate"
    key                  = "dev.tfstate"

    use_azuread_auth = true
    use_oidc         = true
  }
}

provider "azurerm" {
  features {}
}
```

Replace the example backend values with your actual state-storage details. Bootstrap the backend infrastructure separately before running this pipeline.

Why remote state?

- State is shared across pipeline runs and engineers.
- Azure Blob Storage supports state locking.
- Access can be controlled through Microsoft Entra ID and Azure RBAC.
- State is not tied to a temporary build agent.

See Day 01 for the detailed remote-state guide.

## 4. Configure Azure authentication

Avoid storing a client secret in YAML or pipeline variables. Use an Azure Resource Manager service connection configured with Workload Identity Federation.

In Azure DevOps:

1. Open **Project Settings → Service connections**.
2. Select **New service connection → Azure Resource Manager**.
3. Choose Workload Identity Federation and the automatic configuration option where available.
4. Select the subscription and scope.
5. Name the connection `sc-terraform-wif`.
6. Save and verify the connection.

### Minimum permissions

| Scope | Suggested permission |
|---|---|
| Target resource group | Contributor, or a suitably restricted custom role |
| State Blob container | Storage Blob Data Contributor |

Assign Blob data-plane permissions at the narrowest practical scope. Do not grant Owner or subscription-wide Contributor just to make the pipeline work.

The AzureRM provider and AzureRM backend use the Azure DevOps OIDC request flow. The AzureCLI task activates the service connection and exposes its service-connection context to the task environment.

Azure DevOps ID tokens are short-lived (approximately five minutes). For longer Terraform operations, use a provider, backend and Terraform CLI version that support ID-token refresh. The pipeline passes the request token and request URL, while AzureCLI@2 supplies the service connection ID through `AZURESUBSCRIPTION_SERVICE_CONNECTION_ID`. Terraform can then request a fresh ID token when needed. Do not print these values or enable shell tracing while handling them.

## 5. Configure the protected environment

Create an Azure DevOps Environment:

**Pipelines → Environments → New environment**

Name it:

```text
terraform-dev
```

Open the environment's **Approvals and checks** and add an **Approvals** check. Add the required approvers, configure a timeout, and consider preventing the requester from approving their own deployment.

Approval checks are configured outside YAML by the resource owner. The deployment job references the environment, and Azure DevOps pauses the stage until its checks are satisfied.

## 6. Complete Azure DevOps YAML pipeline

Create `azure-pipelines-terraform.yml` at the repository root.

The example uses:

- Terraform CLI 1.11.4
- AzureRM provider 5.14.x
- Ubuntu 24.04 hosted agents
- Service connection `sc-terraform-wif`
- Terraform root module `infra/`
- Protected environment `terraform-dev`

Install the Microsoft DevLabs Terraform extension so `TerraformInstaller@1` is available.

```yaml
trigger:
  branches:
    include:
      - main

pr:
  branches:
    include:
      - main

# Important: YAML pr: triggers apply to GitHub and Bitbucket Cloud.
# For Azure Repos Git, configure a Build Validation branch policy on main.

variables:
  terraformVersion: '1.11.4'
  terraformWorkingDirectory: '$(Build.SourcesDirectory)/infra'

stages:

# ==========================================
# STAGE 1: VALIDATE
# ==========================================

- stage: Validate
  displayName: Validate Terraform

  jobs:
    - job: Validate
      displayName: Format and validate

      pool:
        vmImage: ubuntu-24.04

      steps:
        - checkout: self

        - task: TerraformInstaller@1
          displayName: Install Terraform
          inputs:
            terraformVersion: '$(terraformVersion)'

        - bash: |
            set -euo pipefail

            terraform version
            terraform fmt -check -recursive

            terraform init \
              -backend=false \
              -input=false \
              -lockfile=readonly

            terraform validate

          displayName: Terraform fmt, init and validate
          workingDirectory: '$(terraformWorkingDirectory)'


# ==========================================
# STAGE 2: PLAN
# ==========================================

- stage: Plan
  displayName: Generate Terraform Plan
  dependsOn: Validate

  condition: and(
    succeeded(),
    eq(variables['Build.SourceBranch'], 'refs/heads/main')
    )

  jobs:
    - job: Plan
      displayName: Create saved Terraform plan

      pool:
        vmImage: ubuntu-24.04

      steps:
        - checkout: self

        - task: TerraformInstaller@1
          displayName: Install Terraform
          inputs:
            terraformVersion: '$(terraformVersion)'

        - task: AzureCLI@2
          displayName: Authenticate and run Terraform Plan

          inputs:
            azureSubscription: 'sc-terraform-wif'
            addSpnToEnvironment: true
            scriptType: bash
            scriptLocation: inlineScript
            workingDirectory: '$(terraformWorkingDirectory)'

            inlineScript: |
              set -euo pipefail

              : "${servicePrincipalId:?AzureCLI did not expose servicePrincipalId}"
              : "${tenantId:?AzureCLI did not expose tenantId}"
              : "${AZURESUBSCRIPTION_SERVICE_CONNECTION_ID:?AzureCLI did not expose service connection ID}"
              : "${ARM_OIDC_REQUEST_TOKEN:?System.AccessToken was not mapped}"
              : "${ARM_OIDC_REQUEST_URL:?System.OidcRequestUri was not mapped}"

              export ARM_CLIENT_ID="$servicePrincipalId"
              export ARM_TENANT_ID="$tenantId"
              export ARM_SUBSCRIPTION_ID="$(az account show --query id --output tsv)"

              # AzureCLI@2 exposes the service connection ID.
              # AzureRM uses it to request/refresh an OIDC token.
              export ARM_OIDC_AZURE_SERVICE_CONNECTION_ID="$AZURESUBSCRIPTION_SERVICE_CONNECTION_ID"

              terraform init \
                -input=false \
                -lockfile=readonly

              mkdir -p "$(Build.ArtifactStagingDirectory)/terraform-plan"

              terraform plan \
                -input=false \
                -lock-timeout=5m \
                -out="$(Build.ArtifactStagingDirectory)/terraform-plan/tfplan"

          env:
            ARM_USE_OIDC: 'true'
            ARM_USE_AZUREAD: 'true'
            ARM_USE_CLI: 'false'
            ARM_OIDC_REQUEST_TOKEN: $(System.AccessToken)
            ARM_OIDC_REQUEST_URL: $(System.OidcRequestUri)

        - task: PublishPipelineArtifact@1
          displayName: Publish Terraform Plan Artifact
          inputs:
            targetPath: '$(Build.ArtifactStagingDirectory)/terraform-plan'
            artifactName: 'terraform-plan'


# ==========================================
# STAGE 3: APPLY
# ==========================================

- stage: Apply
  displayName: Apply Approved Terraform Plan
  dependsOn: Plan

  condition: and(
    succeeded(),
    eq(variables['Build.SourceBranch'], 'refs/heads/main')
    )

  jobs:
    - deployment: ApplyTerraform
      displayName: Apply reviewed Terraform plan
      environment: 'terraform-dev'

      pool:
        vmImage: ubuntu-24.04

      strategy:
        runOnce:
          deploy:
            steps:
              - checkout: self

              # Download only the artifact explicitly requested below.
              - download: none

              - task: TerraformInstaller@1
                displayName: Install Terraform
                inputs:
                  terraformVersion: '$(terraformVersion)'

              - download: current
                artifact: terraform-plan
                displayName: Download saved Terraform plan

              - task: AzureCLI@2
                displayName: Apply approved Terraform plan
                inputs:
                  azureSubscription: 'sc-terraform-wif'
                  addSpnToEnvironment: true
                  scriptType: bash
                  scriptLocation: inlineScript
                  workingDirectory: '$(terraformWorkingDirectory)'

                  inlineScript: |
                    set -euo pipefail

                    : "${servicePrincipalId:?AzureCLI did not expose servicePrincipalId}"
                    : "${tenantId:?AzureCLI did not expose tenantId}"
                    : "${AZURESUBSCRIPTION_SERVICE_CONNECTION_ID:?AzureCLI did not expose service connection ID}"
                    : "${ARM_OIDC_REQUEST_TOKEN:?System.AccessToken was not mapped}"
                    : "${ARM_OIDC_REQUEST_URL:?System.OidcRequestUri was not mapped}"

                    export ARM_CLIENT_ID="$servicePrincipalId"
                    export ARM_TENANT_ID="$tenantId"
                    export ARM_SUBSCRIPTION_ID="$(az account show --query id --output tsv)"
                    export ARM_OIDC_AZURE_SERVICE_CONNECTION_ID="$AZURESUBSCRIPTION_SERVICE_CONNECTION_ID"

                    PLAN_FILE="$(Pipeline.Workspace)/terraform-plan/tfplan"

                    if [ ! -s "$PLAN_FILE" ]; then
                      echo "Saved Terraform plan not found."
                      exit 1
                    fi

                    terraform init \
                      -input=false \
                      -lockfile=readonly

                    # Apply the exact plan produced by the Plan stage.
                    # A saved plan does not require -auto-approve.
                    terraform apply \
                      -input=false \
                      -lock-timeout=5m \
                      "$PLAN_FILE"

                env:
                  ARM_USE_OIDC: 'true'
                  ARM_USE_AZUREAD: 'true'
                  ARM_USE_CLI: 'false'
                  ARM_OIDC_REQUEST_TOKEN: $(System.AccessToken)
                  ARM_OIDC_REQUEST_URL: $(System.OidcRequestUri)
```

## 7. Understand each stage

### Stage 1: Validate

This stage does not need Azure authentication.

- `terraform fmt -check -recursive` checks formatting and fails if changes are required.
- `terraform init -backend=false` downloads providers and modules without initializing the remote backend.
- `terraform validate` checks the syntax and internal consistency of the configuration.

This lets pull-request validation run without granting the PR pipeline access to Azure state.

### Stage 2: Plan

This stage runs only for commits to `main`.

The AzureCLI task activates the service connection. The script exports the client and tenant context, and AzureRM uses the OIDC request token, request URL and service connection ID.

- `terraform init` initializes the Azure Blob backend and provider dependencies.
- `terraform plan -out=...` creates a saved binary plan.
- `PublishPipelineArtifact@1` publishes the plan for the next stage.

Without `-out`, Terraform displays a human-readable plan but does not save a binary plan for a later apply.

### Stage 3: Apply

The deployment job references the protected `terraform-dev` environment.

After its approval checks pass:

1. The agent checks out the same pipeline commit.
2. The saved plan artifact from the current run is downloaded.
3. Terraform initializes the same backend.
4. Terraform applies the saved plan.

The pipeline does not generate a new plan in this stage. Applying a newly generated plan would mean the approved plan and applied plan could differ.

## 8. Remote state vs pipeline artifact

These files serve different purposes.

| Terraform state | Saved plan artifact |
|---|---|
| Persistent source of truth | One-run execution plan |
| Stored in Azure Blob Storage | Stored as Azure Pipeline Artifact |
| Tracks managed infrastructure | Records proposed changes |
| Supports state locking | Passed from Plan to Apply |
| Updated after successful apply | Does not replace state |

A saved plan is tied to the Terraform configuration and provider selections used to create it. For a reliable deployment, the Apply stage must use:

- The same source commit as the Plan stage.
- The same Terraform CLI version.
- The same `.terraform.lock.hcl` provider selections.
- The same Terraform module sources and backend configuration.
- The artifact produced by the same pipeline run.

This example checks out the pipeline commit, uses the same `terraformVersion` variable and downloads the `terraform-plan` artifact from the current run. Do not reuse a plan artifact from an unrelated run or apply it against a different configuration revision.

A saved Terraform plan can contain sensitive values and configuration details. Treat `tfplan` as sensitive:

- Restrict who can download pipeline artifacts.
- Apply appropriate pipeline run retention.
- Do not publish plans to public storage.
- Do not commit plan files to Git.
- Do not print plan contents unnecessarily in logs.
- Do not upload Terraform state as an ordinary build artifact.

## 9. Why apply the saved plan?

Example:

```text
10:00 - Terraform Plan
        2 resources to add
        1 resource to update
             |
             v
10:05 - Approval request
             |
             v
10:20 - Approver reviews the change
             |
             v
10:25 - Approval granted
             |
             v
        Apply saved plan
```

The Apply stage consumes the same saved plan from the Plan stage.

If another Terraform operation changes remote state while approval is pending, the saved plan can become stale. Terraform rejects a stale plan rather than silently applying an outdated proposal.

In that situation, rerun the pipeline to generate and review a fresh plan. Do not bypass this protection with `-lock=false` or `-refresh=false` as a routine workaround.

## 10. Protect the Azure service connection

A branch condition in YAML is not sufficient protection. A contributor who can modify YAML could attempt to change that condition.

Use Azure DevOps resource-level security:

1. Open **Project Settings → Service connections**.
2. Restrict permission to the intended pipeline.
3. Add a Branch control check where appropriate.
4. Allow only the protected `refs/heads/main` branch for deployment access.
5. Protect `main` with suitable repository policies.

Ensure the pipeline job identity has only the permissions needed to request OIDC tokens and access the required resources.

## 11. Prevent concurrent deployments

Azure Blob Storage backend locking protects state during Terraform operations. However, the lock is not held continuously while a plan waits for human approval.

For additional deployment protection:

- Configure an Exclusive lock check on the deployment environment.
- Ensure pipelines targeting the same state use the same protected environment or equivalent deployment serialization.
- Keep backend state locking enabled.
- Re-run planning if the saved plan becomes stale.

An environment lock does not protect against every external Terraform operation. Backend locking and deployment serialization are complementary controls.

## 12. Common troubleshooting scenarios

| Error / symptom | Likely cause | What to check |
|---|---|---|
| Terraform command not found | Terraform not installed | Verify TerraformInstaller task |
| `terraform fmt` fails | Formatting differences | Run `terraform fmt -recursive` |
| Provider lock-file error | Missing or changed lock file | Commit `.terraform.lock.hcl` |
| Backend initialization fails | Incorrect backend configuration | Check storage account, container and key |
| HTTP 403 on state access | Missing Blob data-plane permissions | Check Storage Blob Data Contributor |
| OIDC authentication failure | Incorrect federated trust or missing OIDC request variables | Check service connection and WIF configuration |
| `AADSTS700024` or token-expiry error | OIDC assertion expired or token refresh is not configured correctly | Verify Terraform CLI/provider/backend refresh support and OIDC request variables |
| Federated identity credential mismatch | Issuer, subject or audience does not match | Compare the Azure DevOps service connection details with the federated credential in Microsoft Entra ID |
| `terraform init -lockfile=readonly` fails on a clean agent | Lock file is missing or lacks a required provider checksum | Generate the lock file for the target platform and commit `.terraform.lock.hcl` |
| State access returns HTTP 403 | Missing Blob data-plane permission | Check Storage Blob Data Contributor at the state container |
| Resource deployment returns HTTP 403 | Insufficient Azure Resource Manager permissions | Check the identity's role at the target resource scope |
| Service connection not found | Pipeline not authorized or wrong connection name | Check service connection permissions |
| Plan artifact missing | Incorrect artifact name or path | Compare publish and download steps |
| Saved plan is stale | Remote state changed after planning | Generate a fresh plan |
| Approval remains pending | Environment check not completed | Check approvers and timeout |
| Apply fails with authorization error | Insufficient Azure RBAC | Check target resource scope |

## 13. Recommended .gitignore

Do not commit Terraform runtime data or saved plans.

```gitignore
.terraform/
*.tfstate
*.tfstate.*
*.tfplan
crash.log
```

Commit `.terraform.lock.hcl` so the pipeline uses consistent provider selections.

Never store service principal secrets or storage account keys in source control.

## 14. Local validation commands

Before pushing a Terraform change:

```bash
terraform fmt -recursive
terraform init
terraform validate
terraform plan -out=tfplan
```

Review the plan carefully before applying it.

The CI/CD pipeline uses the same Terraform workflow but adds centralized state, secure authentication, artifact handling and deployment approval.

## 15. Production best practices

- Prefer Workload Identity Federation over long-lived client secrets.
- Keep the Azure backend outside the infrastructure it manages.
- Use separate state keys and permissions for environments.
- Commit `.terraform.lock.hcl`.
- Pin the Terraform CLI version.
- Restrict service connection access to trusted pipelines.
- Run PR validation without Azure credentials.
- Generate the deployment plan from a trusted main-branch commit.
- Apply the exact saved plan after approval.
- Treat plan files and state as sensitive.
- Use protected environments and deployment checks.
- Re-plan if state changes make the saved plan stale.
- Never use `-auto-approve` as a substitute for a proper approval process.

## 16. Interview questions

### Q1. Why do we run terraform init before validate?

Terraform must initialize required providers and modules before it can validate the configuration.

### Q2. Why use terraform plan -out=tfplan?

It creates a saved binary plan that can be passed to a later apply command.

### Q3. What is the difference between Terraform state and a plan artifact?

State tracks the infrastructure Terraform manages. A saved plan represents a proposed set of changes for a particular execution.

### Q4. How do you authenticate Terraform in Azure DevOps securely?

Use an Azure Resource Manager service connection configured with Workload Identity Federation. Terraform obtains short-lived Azure credentials through the Azure DevOps OIDC request flow.

### Q5. Where should manual approval be configured?

On a protected Azure DevOps Environment or another protected resource using Approvals and Checks. It is not a YAML-only security control.

### Q6. What happens if infrastructure changes after the plan is generated?

The saved plan may become stale. Terraform can reject it during apply. Generate and review a fresh plan rather than bypassing state consistency checks.

### Q7. Why should pull-request validation not require Azure credentials?

It reduces the risk of exposing deployment identities to untrusted changes. Formatting and configuration validation can run without initializing the remote backend.

## 17. Official references

- Terraform AzureRM backend: https://developer.hashicorp.com/terraform/language/backend/azurerm
- AzureRM provider OIDC authentication: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/guides/service_principal_oidc
- AzureCLI@2 task: https://learn.microsoft.com/en-us/azure/devops/pipelines/tasks/deploy/azure-cli
- Azure DevOps Approvals and Checks: https://learn.microsoft.com/en-us/azure/devops/pipelines/process/approvals
- Publish and Download Pipeline Artifacts: https://learn.microsoft.com/en-us/azure/devops/pipelines/artifacts/pipeline-artifacts
- Azure DevOps Terraform tasks: https://github.com/microsoft/azure-pipelines-terraform

---

**Day 03 Complete: Terraform CI/CD Pipeline with Azure DevOps**

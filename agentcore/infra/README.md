# AgentCore on Azure

This deployment uses a private AKS API, a Premium ACR with its public endpoint
enabled for the hosted Azure DevOps publisher, private Key Vault/Blob endpoints,
private PostgreSQL Flexible Server, Managed Redis with Entra authentication,
and AKS Workload Identity. ACR admin credentials are disabled; the pipeline
authenticates through its Azure service connection. The frontend is exposed
through an Azure public LoadBalancer for the selected staging setup.
The LoadBalancer exposes only the frontend on ports 80/443. Nginx serves the
UI and proxies `/api/`, `/health`, and `/health_check` to the backend's
internal ClusterIP service; do not expose backend port 7860 publicly.

The initial AKS pool is deliberately configured as a single 4-vCPU node to
fit this subscription's current Central US quota. This is staging capacity,
not highly available and not a production sizing recommendation. Request
additional regional and VM-family quota before scaling the node pool for
production. The Kubernetes base manifests use one replica per workload and
replace existing pods before starting replacements, avoiding surge capacity
on this single-node staging configuration. Increase replicas only after
adding cluster capacity.

The staging endpoint uses a self-signed certificate. Browsers will warn, and
the certificate can prevent Entra sign-in callbacks from completing. Do not
use real credentials on this staging endpoint. Before production, use a domain
with trusted TLS and put a WAF/reverse proxy in front of the public service.

## What is provisioned

Terraform creates a resource group, VNet/subnets, private DNS zones and
endpoints, AKS, Premium private ACR, Key Vault with RBAC, Blob Storage with
managed-identity-only access, zone-redundant PostgreSQL, Managed Redis, Log
Analytics, Azure Monitor managed Prometheus, Azure Managed Grafana, workload
identity federation, and generated service/database secrets. The generated
credentials are stored in Key Vault.

AKS metrics are collected through the Azure Monitor metrics add-on and sent
to the Azure Monitor workspace. The backend `/metrics` endpoint is scraped
only in the `agentcore` namespace; the existing application dashboard queries
both these application metrics and AKS pod/CPU/memory metrics. The backend
workload identity and Grafana managed identity receive `Monitoring Data
Reader` access scoped to this workspace.

The shared workload identity also has `Key Vault Secrets Officer` on the
application vault because the model registry stores provider API keys there.
All pods using the `agentcore` service account can therefore create, update,
and delete vault secrets; separate the model-service identity and secret store
before production if that access is broader than intended.

Managed Grafana Standard and Prometheus metric ingestion are billable. Review
the Terraform plan and Azure pricing before approving infrastructure changes.

Terraform state contains generated credentials and database connection URLs.
Keep the remote state account private, restrict its firewall to the
deployment-agent egress IP, grant only the pipeline identity access, and do
not upload or commit local state/plan files.

## One-time setup

1. Use a dedicated Azure subscription or a tightly scoped deployment
   identity. For the first Terraform apply, the identity needs resource
   deployment permissions plus permission to create the role assignments
   in this stack. The pipeline identity also needs `Storage Blob Data
   Contributor` on the state account and AKS cluster-admin access through
   Azure RBAC. For Grafana and workload-identity data access, it must be
   allowed to create the scoped `Monitoring Data Reader` role assignments.
2. Sign in to Azure CLI and bootstrap the remote state account from a signed-in
   Entra user with permission to create the resource group, storage account,
   and role assignment. Run in PowerShell:

   ```powershell
   az login --use-device-code
   az account list --output table
   az account set --subscription "<subscription-id>"
   $ip = (Invoke-RestMethod https://api.ipify.org).Trim()
   .\agentcore\infra\scripts\bootstrap-terraform-state.ps1 `
     -SubscriptionId "<subscription-id>" `
     -StorageAccountName "<globally-unique-lowercase-name>" `
     -InitialAccessIp $ip
   ```

   The script asks for explicit confirmation. It creates a private `tfstate`
   container, disables shared-key and anonymous access, enables blob
   versioning, and restricts the storage firewall to the supplied IP.
   Register the self-hosted agent's fixed outbound IP in that firewall too
   (or use a private endpoint and private DNS for the state account). Grant
   the Azure DevOps service connection `Storage Blob Data Contributor` on
   this account.
3. Perform the one-time local Terraform bootstrap from PowerShell in the
   repository root. Replace the storage values with the values you used above.
   The initial apply temporarily allows only your current public IP to reach
   Key Vault so Terraform can write its generated secrets. The Key Vault
   firewall denies all other public IPs. Do not use a broad CIDR.

   ```powershell
   Set-Location "<repository-root>\agentcore\infra\terraform"
   terraform init -input=false `
     -backend-config="resource_group_name=agentcore-tfstate-rg" `
     -backend-config="storage_account_name=<state-storage-account>" `
     -backend-config="container_name=tfstate" `
     -backend-config="key=agentcore-prod.tfstate" `
     -backend-config="use_azuread_auth=true"
   $env:TF_VAR_terraform_runner_ip_cidr = "$ip/32"
   $env:TF_VAR_key_vault_public_network_access_enabled = "true"
   terraform plan
   terraform apply
   ```

   Review the plan and displayed billable resources before approving
   `terraform apply`. Do not save or share a plan file; Terraform state
   contains credentials.
4. No Azure DevOps agent VM or private agent pool is included. The Terraform
   state account and Key Vault use private networking, so the Microsoft-hosted
   main pipeline cannot run Terraform against them. Terraform changes must be
   applied manually from a workstation connected to the VNet/private endpoints
   (for example, through an approved VPN). If you have no private network
   route, arrange a temporary, single-IP allowlist for your own workstation
   and restore the private settings after the apply; never open these
   endpoints to all public traffic.
5. The separate `agentcore/azure-pipelines.yml` pipeline targets
   `AgentCorePrivatePool`. It is not needed for normal application
   deployments; do not queue it unless that pool exists and is online.
6. Entra SSO is configured for users in this tenant and personal Microsoft
   accounts. Microsoft Entra's app audience also permits sign-in attempts from
   other organizations, but the backend rejects tokens outside this tenant
   and the Microsoft consumer tenant. The public client/tenant IDs and
   redirect URIs are set in `azure-pipelines.yml`; no client secret is needed.
   The registered redirect URIs are `https://172.212.180.156/agents` and
   `https://172.212.180.156`. The configured `PLATFORM_ROOT_EMAIL` receives
   the `root` role at SSO login. If the IP changes, update the Entra
   registration and pipeline values together.
7. Review `infra/terraform/variables.tf`. Defaults target `centralus`. Confirm
   quota, region/SKU availability, PostgreSQL zone-redundancy support, and
   the estimated monthly cost with your Azure subscription owner.

## Provision and deploy

1. Every push to `main` runs the application pipeline only. It does not check
   or apply Terraform because the hosted agent cannot reach the private
   Terraform state account or Key Vault.
2. To change infrastructure, sign in with Azure CLI from a workstation that
   can reach the private endpoints, then run Terraform manually from
   `agentcore/infra/terraform`. Initialize the backend with the same state
   account, container, and key used during bootstrap, run `terraform plan`,
   review it for cost and destructive changes, and then run `terraform apply`.
   If Azure reports `MissingSubscriptionRegistration` for
   `Microsoft.Monitor`, register the resource provider once with
   `az provider register --namespace Microsoft.Monitor --subscription "<subscription-id>" --wait`,
   then rerun the reviewed Terraform apply.
   If you temporarily allow your workstation's IP, restrict access to that
   single IP and restore private-only networking immediately afterward.
   After provisioning, the output `managed_grafana_endpoint` is the Azure
   Managed Grafana URL. Grant the intended Entra users the appropriate
   Grafana role (for example, Grafana Viewer) on the Grafana resource; the
   deployment identity's role assignment does not grant access to end users.
3. Give the service connection `Azure Kubernetes Service RBAC Cluster
   Admin` on the created AKS cluster. The cluster uses a private API and
   disables local admin accounts.
4. Connect your workstation to the private VNet through an approved VPN.
   Read the reserved address with `terraform output -raw frontend_public_ip`
   and create the staging TLS secret in the `agentcore` namespace. Use this
   IP as the certificate SAN:

   ```bash
   openssl req -x509 -nodes -days 30 -newkey rsa:3072 \
     -keyout tls.key -out tls.crt \
     -subj "/CN=agentcore-staging" \
     -addext "subjectAltName=IP:<load-balancer-ip>"
   kubectl create namespace agentcore --dry-run=client -o yaml | kubectl apply -f -
   kubectl create secret tls agentcore-staging-tls -n agentcore \
     --cert=tls.crt --key=tls.key
   ```

   Remove `tls.key` and `tls.crt` securely after creating the Kubernetes
   secret. Do not use this certificate for production.
5. After Terraform succeeds, the next push to `main` runs the application
   pipeline. It builds uniquely tagged Linux images, pushes them
   to private ACR, updates the Kubernetes deployments to those tags, and waits
   for each rollout. It discovers the Azure Monitor workspace, configures the
   backend to query it with workload identity, and applies the AKS scrape
   settings. The pipeline stops before deployment if it cannot find the
   workspace or its Prometheus query endpoint; the application dashboard
   depends on those metrics.
6. The Graph-RAG and Pinecone Deployments are intentionally opt-in because
   their external Neo4j/Pinecone credentials were not supplied. Add
   `neo4j-password` and `pinecone-api-key` to Key Vault using the Azure
   Portal's secret-entry UI. From a workstation with private AKS access,
   create the non-password Neo4j connection settings as a Kubernetes Secret:

   ```bash
   kubectl create secret generic agentcore-external -n agentcore \
     --from-literal=NEO4J_URI='<neo4j-tls-uri>' \
     --from-literal=NEO4J_USERNAME='<neo4j-username>'
   ```

   Then run the pipeline with `deployExternalServices=true`. Do not put
   credentials in Git, pipeline YAML, or Terraform variables.
7. Add your model-provider credentials and other optional integration
   secrets directly to Key Vault before configuring those integrations.
   Entra SSO on the IP endpoint is for staging only and may fail until the
   browser trusts its self-signed certificate. Use a domain with trusted TLS
   before production.

## System email (SMTP)

Password-reset and user-notification emails, including the notification sent
when an administrator adds a user, use authenticated SMTP. Microsoft Graph
permissions used by Outlook tools do not configure these system emails. Create
the Kubernetes Secret `agentcore-smtp` in namespace `agentcore` through an
approved secure workflow; do not commit credentials or put them in pipeline
YAML. The backend reads these keys from that Secret:

- Required: `SMTP_HOST`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD`,
  `SMTP_FROM_EMAIL`
- Optional: `SMTP_FROM_NAME`, `SMTP_USE_TLS` (defaults to `true`),
  `SMTP_USE_SSL` (defaults to `false`)

Use STARTTLS (`SMTP_USE_TLS=true`) or implicit TLS (`SMTP_USE_SSL=true`).
After creating or updating the Secret, restart the backend Deployment so the
new environment values are loaded:

```bash
kubectl rollout restart deployment/agentcore-backend -n agentcore
kubectl rollout status deployment/agentcore-backend -n agentcore
```

If SMTP is absent or invalid, user creation still succeeds but the API reports
that the notification was not sent. Check the Admin UI warning and backend logs
for the SMTP error; the email is an account-created notification, not a
password-setting link.

## Dashboard metrics

The dashboard refreshes its queries every 15 seconds. Azure Monitor's scrape
and ingestion intervals add delay, so this is near-real-time rather than
instantaneous. Platform metrics need the Terraform-provisioned Azure Monitor
workspace and the AKS metrics add-on; application request/run metrics appear
only after the corresponding requests or agent runs occur. A displayed zero
can also mean a query returned no data, not necessarily that the real value is
zero.

After deployment, check the backend's non-secret metrics configuration and
local scrape endpoint:

```bash
kubectl exec -n agentcore deployment/agentcore-backend -- printenv \
  AGENTCORE_METRICS_ENABLED PROMETHEUS_URL
kubectl exec -n agentcore deployment/agentcore-backend -- python -c \
  "import urllib.request; print(urllib.request.urlopen('http://127.0.0.1:7860/metrics').status)"
kubectl get configmap ama-metrics-settings-configmap -n kube-system -o yaml
```

`AGENTCORE_METRICS_ENABLED` must be `true`, the Prometheus URL must be the
Azure Monitor workspace query endpoint (not localhost), and `/metrics` should
return HTTP 200. If those checks pass but values remain zero, confirm the
workload identity has `Monitoring Data Reader` on the workspace and that at
least one matching request or agent run has occurred; then inspect the
workspace in Azure Managed Grafana/Prometheus for the queried series.

## Domain/TLS cutover

Reserve a domain, point its DNS record at the service's public IP, issue a
certificate from a trusted CA, and update the `agentcore-staging-tls` secret
with that certificate/key. Update the Entra app registration redirect URIs
to the final HTTPS origin. Add an Azure WAF/reverse proxy and restrict direct
access to the AKS LoadBalancer before production. Renew certificates before
expiry and update the Kubernetes secret through the approved deployment
process.

## Operations

Run these commands from the private agent after `az aks get-credentials`:

```bash
kubectl get pods,services -n agentcore
kubectl get service agentcore-frontend -n agentcore
kubectl logs -n agentcore deployment/agentcore-backend --tail=100
kubectl rollout status deployment/agentcore-backend -n agentcore
```

The default Terraform state and generated application credentials are
sensitive. Treat all state versions, saved plan files, pipeline logs, and
backups accordingly. Do not run `terraform destroy` against a live deployment
without a separate reviewed recovery and data-retention plan.

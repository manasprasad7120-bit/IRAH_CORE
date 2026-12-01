# AgentCore on Azure

This deployment uses a private AKS API, private ACR/Key Vault/Blob endpoints,
private PostgreSQL Flexible Server, Managed Redis with Entra authentication,
and AKS Workload Identity. The frontend is exposed through an Azure public
LoadBalancer for the selected staging setup.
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
Analytics, workload identity federation, and generated service/database
secrets. The generated credentials are stored in Key Vault.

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
   Azure RBAC.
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
4. The Terraform stack creates the private network and AKS, but **does not
   create an Azure DevOps agent VM**. Create a Linux self-hosted agent in the
   VNet, register it in the `AgentCorePrivatePool` pool, and provide Docker
   access plus connectivity to the private endpoints. Do not use a
   Microsoft-hosted agent: it cannot reach private ACR or the private AKS API.
5. From that private agent, run Terraform with
   `key_vault_public_network_access_enabled=false` (the default) in a reviewed
   apply. The private endpoint remains available. Then remove the temporary
   local IP's state-storage firewall exception once no longer needed. Never
   broaden Key Vault access to the internet to work around connectivity.
6. In Azure DevOps, create the `AgentCorePrivatePool` pool and register the
   Linux agent in it. Create an Azure Resource Manager service connection using
   workload identity federation; do not put a client secret or PAT in the
   repository. Set the pipeline's service connection name and the state
   variables listed below.
7. In Azure DevOps pipeline variables, set these values (not secrets):
   `TFSTATE_RESOURCE_GROUP`, `TFSTATE_STORAGE_ACCOUNT`, `TFSTATE_CONTAINER`
   (`tfstate`), and `AZURE_SERVICE_CONNECTION`. Update
   `AZURE_SERVICE_CONNECTION` in `azure-pipelines.yml` or replace the
   placeholder with your actual service connection name.
8. Entra SSO is configured for users in this tenant and personal Microsoft
   accounts. Microsoft Entra's app audience also permits sign-in attempts from
   other organizations, but the backend rejects tokens outside this tenant
   and the Microsoft consumer tenant. The public client/tenant IDs and
   redirect URIs are set in `azure-pipelines.yml`; no client secret is needed.
   The registered redirect URIs are `https://172.212.180.156/agents` and
   `https://172.212.180.156`. The configured `PLATFORM_ROOT_EMAIL` receives
   the `root` role at SSO login. If the IP changes, update the Entra
   registration and pipeline values together.
9. Review `infra/terraform/variables.tf`. Defaults target `centralus`. Confirm
   quota, region/SKU availability, PostgreSQL zone-redundancy support, and
   the estimated monthly cost with your Azure subscription owner.

## Provision and deploy

1. Run the `AgentCore` pipeline manually with
   `provisionInfrastructure=true` only when you authorize creating billable
   resources or after updating infrastructure settings. Terraform performs a
   plan and apply. The private agent must resolve/reach the private endpoints.
2. Give the service connection `Azure Kubernetes Service RBAC Cluster
   Admin` on the created AKS cluster. The cluster uses a private API and
   disables local admin accounts.
3. Connect to the private VNet from the agent or through an approved VPN.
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
4. With the setup above complete, every push to `main` automatically runs the
   application stage (`deployApplication=true`, infrastructure provisioning
   disabled by default). It builds uniquely tagged Linux images, pushes them
   to private ACR, updates the Kubernetes deployments to those tags, and waits
   for each rollout. A manual run can use the same defaults.
5. The Graph-RAG and Pinecone Deployments are intentionally opt-in because
   their external Neo4j/Pinecone credentials were not supplied. Add
   `neo4j-password` and `pinecone-api-key` to Key Vault using the Azure
   Portal's secret-entry UI. From the private agent, create the non-password
   Neo4j connection settings as a Kubernetes Secret:

   ```bash
   kubectl create secret generic agentcore-external -n agentcore \
     --from-literal=NEO4J_URI='<neo4j-tls-uri>' \
     --from-literal=NEO4J_USERNAME='<neo4j-username>'
   ```

   Then run the pipeline with `deployExternalServices=true`. Do not put
   credentials in Git, pipeline YAML, or Terraform variables.
6. Add your model-provider credentials and other optional integration
   secrets directly to Key Vault before configuring those integrations.
   Entra SSO on the IP endpoint is for staging only and may fail until the
   browser trusts its self-signed certificate. Use a domain with trusted TLS
   before production.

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

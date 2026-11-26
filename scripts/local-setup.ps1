# =============================================================================
# MiniPaaS — Local Development Setup (kind cluster) — PowerShell
# =============================================================================
# Builds the preview engine on a local kind cluster before touching AWS.
# Uses hostnames like myapp-pr-42.localtest.me (resolves to 127.0.0.1).
#
# Prerequisites: kind, kubectl, helm, docker
# =============================================================================

$ErrorActionPreference = "Stop"

$ClusterName = "minipaas-local"
$PreviewDomain = "localtest.me"

Write-Host "═══════════════════════════════════════════" -ForegroundColor Cyan
Write-Host "  MiniPaaS — Local Development Setup"       -ForegroundColor Cyan
Write-Host "═══════════════════════════════════════════" -ForegroundColor Cyan

# ---------------------------------------------------------------------------
# 1. Create kind cluster with ingress-ready config
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "▸ Creating kind cluster: $ClusterName" -ForegroundColor Yellow

$existingClusters = kind get clusters 2>$null
if ($existingClusters -contains $ClusterName) {
    Write-Host "  Cluster already exists. Skipping creation." -ForegroundColor Gray
} else {
    $kindConfig = @"
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    kubeadmConfigPatches:
      - |
        kind: InitConfiguration
        nodeRegistration:
          kubeletExtraArgs:
            node-labels: "ingress-ready=true"
    extraPortMappings:
      - containerPort: 80
        hostPort: 80
        protocol: TCP
      - containerPort: 443
        hostPort: 443
        protocol: TCP
  - role: worker
    labels:
      workload: preview
    kubeadmConfigPatches:
      - |
        kind: JoinConfiguration
        nodeRegistration:
          kubeletExtraArgs:
            node-labels: "workload=preview"
          taints:
            - key: workload
              value: preview
              effect: NoSchedule
"@
    $kindConfig | kind create cluster --name $ClusterName --config=-
    Write-Host "  ✅ Cluster created." -ForegroundColor Green
}

kubectl cluster-info --context "kind-$ClusterName"

# ---------------------------------------------------------------------------
# 2. Install ingress-nginx (kind-compatible)
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "▸ Installing ingress-nginx" -ForegroundColor Yellow

helm upgrade --install ingress-nginx ingress-nginx `
  --repo https://kubernetes.github.io/ingress-nginx `
  --namespace ingress-nginx --create-namespace `
  --set controller.hostPort.enabled=true `
  --set controller.service.type=NodePort `
  --set controller.watchIngressWithoutClass=true `
  --set "controller.nodeSelector.ingress-ready=true" `
  --set "controller.tolerations[0].key=node-role.kubernetes.io/control-plane" `
  --set "controller.tolerations[0].operator=Exists" `
  --set "controller.tolerations[0].effect=NoSchedule" `
  --wait --timeout 120s

Write-Host "  ✅ ingress-nginx installed." -ForegroundColor Green

# ---------------------------------------------------------------------------
# 3. Install Kyverno and apply policies
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "▸ Installing Kyverno" -ForegroundColor Yellow

helm upgrade --install kyverno kyverno `
  --repo https://kyverno.github.io/kyverno `
  --namespace kyverno --create-namespace `
  --wait --timeout 120s

Write-Host "  ✅ Kyverno installed." -ForegroundColor Green

Write-Host ""
Write-Host "▸ Applying Kyverno policies (Audit mode)" -ForegroundColor Yellow
kubectl apply -f platform/kyverno-policies/

# ---------------------------------------------------------------------------
# 4. Build sample app image
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "▸ Building sample app image" -ForegroundColor Yellow

docker build -t minipaas-sample:local sample-app/
kind load docker-image minipaas-sample:local --name $ClusterName

Write-Host "  ✅ Image loaded into kind." -ForegroundColor Green

# ---------------------------------------------------------------------------
# 5. Deploy test preview environments
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "▸ Deploying test preview: myapp-pr-42" -ForegroundColor Yellow

$Namespace = "preview-myapp-pr-42"
kubectl create namespace $Namespace --dry-run=client -o yaml | kubectl apply -f -
kubectl label namespace $Namespace platform/type=preview platform/team=demo --overwrite

helm upgrade --install myapp-pr-42 charts/preview-app `
  --namespace $Namespace `
  --set image.repository=minipaas-sample `
  --set image.tag=local `
  --set image.pullPolicy=Never `
  --set "host=myapp-pr-42.$PreviewDomain" `
  --set port=8080 `
  --set securityContext.runAsNonRoot=true `
  --set securityContext.runAsUser=65532 `
  --set securityContext.readOnlyRootFilesystem=true `
  --set securityContext.allowPrivilegeEscalation=false `
  --set "tolerations[0].key=workload" `
  --set "tolerations[0].value=preview" `
  --set "tolerations[0].effect=NoSchedule" `
  --set nodeSelector.workload=preview `
  --set "env[0].name=PR_NUMBER" `
  --set "env[0].value=42" `
  --wait --timeout 120s

Write-Host "  ✅ Preview deployed." -ForegroundColor Green

Write-Host ""
Write-Host "▸ Deploying second preview: otherapp-pr-7" -ForegroundColor Yellow

$Namespace2 = "preview-otherapp-pr-7"
kubectl create namespace $Namespace2 --dry-run=client -o yaml | kubectl apply -f -
kubectl label namespace $Namespace2 platform/type=preview platform/team=frontend --overwrite

helm upgrade --install otherapp-pr-7 charts/preview-app `
  --namespace $Namespace2 `
  --set image.repository=minipaas-sample `
  --set image.tag=local `
  --set image.pullPolicy=Never `
  --set "host=otherapp-pr-7.$PreviewDomain" `
  --set port=8080 `
  --set securityContext.runAsNonRoot=true `
  --set securityContext.runAsUser=65532 `
  --set securityContext.readOnlyRootFilesystem=true `
  --set securityContext.allowPrivilegeEscalation=false `
  --set "tolerations[0].key=workload" `
  --set "tolerations[0].value=preview" `
  --set "tolerations[0].effect=NoSchedule" `
  --set nodeSelector.workload=preview `
  --wait --timeout 120s

Write-Host "  ✅ Second preview deployed." -ForegroundColor Green

# ---------------------------------------------------------------------------
# 6. Summary
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "═══════════════════════════════════════════" -ForegroundColor Cyan
Write-Host "  🎉 MiniPaaS Local Setup Complete!"       -ForegroundColor Green
Write-Host "═══════════════════════════════════════════" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Preview URLs (localtest.me resolves to 127.0.0.1):"
Write-Host "    http://myapp-pr-42.$PreviewDomain"     -ForegroundColor White
Write-Host "    http://otherapp-pr-7.$PreviewDomain"   -ForegroundColor White
Write-Host ""
Write-Host "  Test with curl:"
Write-Host "    curl -H 'Host: myapp-pr-42.$PreviewDomain' http://localhost"
Write-Host "    curl -H 'Host: otherapp-pr-7.$PreviewDomain' http://localhost"
Write-Host ""
Write-Host "  Useful commands:"
Write-Host "    kubectl get pods -A"
Write-Host "    kubectl get ingress -A"
Write-Host "    kubectl get ns -l platform/type=preview"
Write-Host ""
Write-Host "  Cleanup:"
Write-Host "    kind delete cluster --name $ClusterName"
Write-Host ""


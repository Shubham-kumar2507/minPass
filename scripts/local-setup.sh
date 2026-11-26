#!/usr/bin/env bash
# =============================================================================
# MiniPaaS — Local Development Setup (kind cluster)
# =============================================================================
# Builds the preview engine on a local kind cluster before touching AWS.
# Uses hostnames like myapp-pr-42.localtest.me (resolves to 127.0.0.1).
#
# Prerequisites: kind, kubectl, helm, docker
# =============================================================================

set -euo pipefail

CLUSTER_NAME="minipaas-local"
PREVIEW_DOMAIN="localtest.me"

echo "═══════════════════════════════════════════"
echo "  MiniPaaS — Local Development Setup"
echo "═══════════════════════════════════════════"

# ---------------------------------------------------------------------------
# 1. Create kind cluster with ingress-ready config
# ---------------------------------------------------------------------------
echo ""
echo "▸ Creating kind cluster: ${CLUSTER_NAME}"

if kind get clusters 2>/dev/null | grep -q "^${CLUSTER_NAME}$"; then
  echo "  Cluster already exists. Skipping creation."
else
  cat <<EOF | kind create cluster --name "${CLUSTER_NAME}" --config=-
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
EOF
  echo "  ✅ Cluster created."
fi

kubectl cluster-info --context "kind-${CLUSTER_NAME}"

# ---------------------------------------------------------------------------
# 2. Install ingress-nginx (kind-compatible)
# ---------------------------------------------------------------------------
echo ""
echo "▸ Installing ingress-nginx"

helm upgrade --install ingress-nginx ingress-nginx \
  --repo https://kubernetes.github.io/ingress-nginx \
  --namespace ingress-nginx --create-namespace \
  --set controller.hostPort.enabled=true \
  --set controller.service.type=NodePort \
  --set controller.watchIngressWithoutClass=true \
  --set controller.nodeSelector."ingress-ready"=true \
  --set controller.tolerations[0].key=node-role.kubernetes.io/control-plane \
  --set controller.tolerations[0].operator=Exists \
  --set controller.tolerations[0].effect=NoSchedule \
  --wait --timeout 120s

echo "  ✅ ingress-nginx installed."

# ---------------------------------------------------------------------------
# 3. Apply Kyverno policies in Audit mode (optional)
# ---------------------------------------------------------------------------
echo ""
echo "▸ Installing Kyverno"

helm upgrade --install kyverno kyverno \
  --repo https://kyverno.github.io/kyverno \
  --namespace kyverno --create-namespace \
  --wait --timeout 120s

echo "  ✅ Kyverno installed."

echo ""
echo "▸ Applying Kyverno policies (Audit mode)"
kubectl apply -f platform/kyverno-policies/

# ---------------------------------------------------------------------------
# 4. Build sample app image
# ---------------------------------------------------------------------------
echo ""
echo "▸ Building sample app image"

docker build -t minipaas-sample:local sample-app/
kind load docker-image minipaas-sample:local --name "${CLUSTER_NAME}"

echo "  ✅ Image loaded into kind."

# ---------------------------------------------------------------------------
# 5. Deploy a test preview environment
# ---------------------------------------------------------------------------
echo ""
echo "▸ Deploying test preview: myapp-pr-42"

NAMESPACE="preview-myapp-pr-42"
kubectl create namespace "${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -
kubectl label namespace "${NAMESPACE}" platform/type=preview platform/team=demo --overwrite

helm upgrade --install myapp-pr-42 charts/preview-app \
  --namespace "${NAMESPACE}" \
  --set image.repository=minipaas-sample \
  --set image.tag=local \
  --set image.pullPolicy=Never \
  --set host="myapp-pr-42.${PREVIEW_DOMAIN}" \
  --set port=8080 \
  --set securityContext.runAsNonRoot=true \
  --set securityContext.runAsUser=65532 \
  --set securityContext.readOnlyRootFilesystem=true \
  --set securityContext.allowPrivilegeEscalation=false \
  --set tolerations[0].key=workload \
  --set tolerations[0].value=preview \
  --set tolerations[0].effect=NoSchedule \
  --set nodeSelector.workload=preview \
  --set "env[0].name=PR_NUMBER" \
  --set "env[0].value=42" \
  --set "env[0].name=APP_NAME" \
  --set "env[0].value=myapp" \
  --wait --timeout 120s

echo "  ✅ Preview deployed."

# ---------------------------------------------------------------------------
# 6. Deploy a second preview to test isolation
# ---------------------------------------------------------------------------
echo ""
echo "▸ Deploying second preview: otherapp-pr-7"

NAMESPACE2="preview-otherapp-pr-7"
kubectl create namespace "${NAMESPACE2}" --dry-run=client -o yaml | kubectl apply -f -
kubectl label namespace "${NAMESPACE2}" platform/type=preview platform/team=frontend --overwrite

helm upgrade --install otherapp-pr-7 charts/preview-app \
  --namespace "${NAMESPACE2}" \
  --set image.repository=minipaas-sample \
  --set image.tag=local \
  --set image.pullPolicy=Never \
  --set host="otherapp-pr-7.${PREVIEW_DOMAIN}" \
  --set port=8080 \
  --set securityContext.runAsNonRoot=true \
  --set securityContext.runAsUser=65532 \
  --set securityContext.readOnlyRootFilesystem=true \
  --set securityContext.allowPrivilegeEscalation=false \
  --set tolerations[0].key=workload \
  --set tolerations[0].value=preview \
  --set tolerations[0].effect=NoSchedule \
  --set nodeSelector.workload=preview \
  --wait --timeout 120s

echo "  ✅ Second preview deployed."

# ---------------------------------------------------------------------------
# 7. Summary
# ---------------------------------------------------------------------------
echo ""
echo "═══════════════════════════════════════════"
echo "  🎉 MiniPaaS Local Setup Complete!"
echo "═══════════════════════════════════════════"
echo ""
echo "  Preview URLs (add to /etc/hosts or use localtest.me):"
echo "    http://myapp-pr-42.${PREVIEW_DOMAIN}"
echo "    http://otherapp-pr-7.${PREVIEW_DOMAIN}"
echo ""
echo "  Test with curl:"
echo "    curl -H 'Host: myapp-pr-42.${PREVIEW_DOMAIN}' http://localhost"
echo "    curl -H 'Host: otherapp-pr-7.${PREVIEW_DOMAIN}' http://localhost"
echo ""
echo "  Useful commands:"
echo "    kubectl get pods -A"
echo "    kubectl get ingress -A"
echo "    kubectl get ns -l platform/type=preview"
echo ""
echo "  Cleanup:"
echo "    kind delete cluster --name ${CLUSTER_NAME}"
echo ""


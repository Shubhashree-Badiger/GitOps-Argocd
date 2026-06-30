#!/usr/bin/env bash
# =============================================================================
# GitOps Demo Script - Simulate deployments, drift, rollbacks
# Run AFTER setup.sh completes
# =============================================================================
set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; NC='\033[0m'; BOLD='\033[1m'

log()  { echo -e "${GREEN}[✔]${NC} $*"; }
info() { echo -e "${BLUE}[ℹ]${NC} $*"; }
demo() { echo -e "\n${BOLD}${CYAN}>>> DEMO: $* ${NC}\n"; sleep 1; }

# Ensure ArgoCD port-forward is running
kubectl port-forward svc/argocd-server -n argocd 8080:443 &>/dev/null &
sleep 3

ARGOCD_PASSWORD=$(cat .argocd-password.txt 2>/dev/null || \
  kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d)

argocd login localhost:8080 --username admin --password "$ARGOCD_PASSWORD" --insecure &>/dev/null

# ─────────────────────────────────────────────────────────────────────────────
demo "1. Show all ArgoCD applications"
# ─────────────────────────────────────────────────────────────────────────────
argocd app list

# ─────────────────────────────────────────────────────────────────────────────
demo "2. Simulate a deployment (update image tag in manifest)"
# ─────────────────────────────────────────────────────────────────────────────
NEW_TAG="sha-$(git rev-parse --short HEAD 2>/dev/null || echo 'demo001')"
info "Simulating new deploy with tag: $NEW_TAG"

# Update the dev overlay image tag
if command -v kustomize &>/dev/null; then
  cd k8s-manifests/overlays/dev
  kustomize edit set image gitops-demo-app=ghcr.io/$(cat ../../../.argocd-password.txt 2>/dev/null | head -1 || echo "demo")/gitops-demo-app:$NEW_TAG
  cd ../../..
fi

git add k8s-manifests/ 2>/dev/null && \
  git commit -m "demo: deploy version $NEW_TAG to dev" 2>/dev/null || true

info "Git commit made. ArgoCD will detect this in ~3min (default poll interval)"
info "Force sync now with: argocd app sync gitops-demo-dev"

# ─────────────────────────────────────────────────────────────────────────────
demo "3. Manual sync trigger (what ArgoCD does automatically)"
# ─────────────────────────────────────────────────────────────────────────────
argocd app sync gitops-demo-dev --timeout 120 2>/dev/null || \
  info "Sync in progress or app not yet registered (push to GitHub first)"

# ─────────────────────────────────────────────────────────────────────────────
demo "4. Show application health & sync status"
# ─────────────────────────────────────────────────────────────────────────────
argocd app get gitops-demo-dev 2>/dev/null || \
  kubectl get pods -n gitops-dev

# ─────────────────────────────────────────────────────────────────────────────
demo "5. Simulate configuration DRIFT (the villain in GitOps)"
# ─────────────────────────────────────────────────────────────────────────────
info "Manually scaling deployment to 5 replicas (someone edited cluster directly!)"
kubectl scale deployment gitops-demo-app -n gitops-dev --replicas=5 2>/dev/null || \
  kubectl scale deployment dev-gitops-demo-app -n gitops-dev --replicas=5 2>/dev/null || true

echo ""
info "Current replicas (drifted state):"
kubectl get deploy -n gitops-dev 2>/dev/null || true

echo ""
info "ArgoCD self-healing will restore replicas to desired state (2) within 3 mins"
info "Force it now:"
argocd app sync gitops-demo-dev 2>/dev/null || true

sleep 5
info "Replicas after self-heal:"
kubectl get deploy -n gitops-dev 2>/dev/null || true

# ─────────────────────────────────────────────────────────────────────────────
demo "6. Rollback to previous version"
# ─────────────────────────────────────────────────────────────────────────────
info "Rollback simulated — in ArgoCD UI: click app → History → Rollback"
argocd app history gitops-demo-dev 2>/dev/null || true

# ─────────────────────────────────────────────────────────────────────────────
demo "7. Show pod details"
# ─────────────────────────────────────────────────────────────────────────────
kubectl get pods -n gitops-dev -o wide 2>/dev/null || true
kubectl get svc -n gitops-dev 2>/dev/null || true

echo ""
echo -e "${BOLD}${GREEN}Demo complete! Open ArgoCD UI: https://localhost:8080${NC}"
echo -e "Username: admin | Password: $ARGOCD_PASSWORD"

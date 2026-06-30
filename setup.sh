#!/usr/bin/env bash
# =============================================================================
# GitOps ArgoCD Project - ONE-SHOT SETUP SCRIPT
# Run: chmod +x setup.sh && ./setup.sh
# =============================================================================
set -euo pipefail

# ─────────────────────────────────────────────────────────────────────────────
# COLORS
# ─────────────────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; NC='\033[0m'
BOLD='\033[1m'

log()     { echo -e "${GREEN}[✔]${NC} $*"; }
info()    { echo -e "${BLUE}[ℹ]${NC} $*"; }
warn()    { echo -e "${YELLOW}[⚠]${NC} $*"; }
error()   { echo -e "${RED}[✘]${NC} $*"; exit 1; }
section() { echo -e "\n${BOLD}${CYAN}══════════════════════════════════════════${NC}"; echo -e "${BOLD}${CYAN}  $*${NC}"; echo -e "${BOLD}${CYAN}══════════════════════════════════════════${NC}\n"; }

# ─────────────────────────────────────────────────────────────────────────────
# CONFIGURATION — Edit these before running
# ─────────────────────────────────────────────────────────────────────────────
GITHUB_USERNAME="${GITHUB_USERNAME:-Shubhashree-Badiger}"
ARGOCD_VERSION="v2.10.0"
ARGOCD_NAMESPACE="argocd"
APP_NAMESPACE_DEV="gitops-dev"
APP_NAMESPACE_STAGING="gitops-staging"
APP_NAMESPACE_PROD="gitops-prod"

# ─────────────────────────────────────────────────────────────────────────────
# STEP 0: Collect GitHub username if not set
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 0: Configuration"
if [[ -z "$GITHUB_USERNAME" ]]; then
  read -p "$(echo -e ${YELLOW})Enter your GitHub username: $(echo -e ${NC})" GITHUB_USERNAME
fi
[[ -z "$GITHUB_USERNAME" ]] && error "GitHub username is required!"
log "GitHub Username: $GITHUB_USERNAME"

REPO_URL="https://github.com/${GITHUB_USERNAME}/gitops-argocd-project"
info "Repo URL will be: $REPO_URL"

# Replace placeholder in all YAML files
find . -name "*.yaml" -o -name "*.yml" | xargs grep -l "YOUR_GITHUB_USERNAME" 2>/dev/null | while read f; do
  sed -i "s/YOUR_GITHUB_USERNAME/${GITHUB_USERNAME}/g" "$f"
  log "Updated: $f"
done

# ─────────────────────────────────────────────────────────────────────────────
# STEP 1: Detect OS & check prerequisites
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 1: Checking Prerequisites"

OS="$(uname -s)"
ARCH="$(uname -m)"
info "Detected: $OS / $ARCH"

check_command() {
  if command -v "$1" &>/dev/null; then
    log "$1 is installed: $(command -v $1)"
    return 0
  else
    warn "$1 not found — will install"
    return 1
  fi
}

check_command kubectl  || INSTALL_KUBECTL=true
check_command helm     || INSTALL_HELM=true
check_command git      || error "git is required. Install it and re-run."
check_command docker   || warn "Docker not found — needed only if building images locally"

# ─────────────────────────────────────────────────────────────────────────────
# STEP 2: Install K3s (lightweight Kubernetes)
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 2: Setting up Kubernetes (K3s)"

if command -v k3s &>/dev/null; then
  log "K3s already installed"
elif [[ "$OS" == "Darwin" ]]; then
  warn "macOS detected — K3s doesn't run natively. Using Docker Desktop Kubernetes or Minikube instead."
  if command -v minikube &>/dev/null; then
    info "Minikube found. Starting cluster..."
    minikube start --cpus=2 --memory=4096 --driver=docker 2>/dev/null || minikube start --cpus=2 --memory=4096
    eval $(minikube docker-env)
    log "Minikube started"
  else
    warn "Installing Minikube..."
    if command -v brew &>/dev/null; then
      brew install minikube
      minikube start --cpus=2 --memory=4096 --driver=docker
    else
      error "Please install Minikube: https://minikube.sigs.k8s.io/docs/start/"
    fi
  fi
else
  info "Installing K3s on Linux..."
  curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--disable traefik" sh -
  sleep 10
  mkdir -p ~/.kube
  sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
  sudo chown $(id -u):$(id -g) ~/.kube/config
  export KUBECONFIG=~/.kube/config
  log "K3s installed and kubeconfig configured"
fi

# Verify cluster is responsive
info "Waiting for cluster to be ready..."
for i in $(seq 1 30); do
  if kubectl cluster-info &>/dev/null 2>&1; then
    log "Cluster is ready!"
    break
  fi
  echo -n "."
  sleep 3
done

kubectl get nodes
echo ""

# ─────────────────────────────────────────────────────────────────────────────
# STEP 3: Install kubectl (if missing)
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 3: Install kubectl"

if [[ "${INSTALL_KUBECTL:-false}" == "true" ]]; then
  if [[ "$OS" == "Darwin" ]]; then
    brew install kubectl
  else
    KUBECTL_VERSION=$(curl -s https://dl.k8s.io/release/stable.txt)
    curl -LO "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"
    chmod +x kubectl
    sudo mv kubectl /usr/local/bin/
  fi
fi
log "kubectl version: $(kubectl version --client --short 2>/dev/null || kubectl version --client)"

# ─────────────────────────────────────────────────────────────────────────────
# STEP 4: Install Helm
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 4: Install Helm"

if [[ "${INSTALL_HELM:-false}" == "true" ]]; then
  curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
fi
log "Helm version: $(helm version --short)"

# ─────────────────────────────────────────────────────────────────────────────
# STEP 5: Create namespaces
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 5: Creating Namespaces"

for ns in $ARGOCD_NAMESPACE $APP_NAMESPACE_DEV $APP_NAMESPACE_STAGING $APP_NAMESPACE_PROD; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -
  log "Namespace ready: $ns"
done

# ─────────────────────────────────────────────────────────────────────────────
# STEP 6: Install ArgoCD
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 6: Installing ArgoCD"

if kubectl get deployment argocd-server -n argocd &>/dev/null 2>&1; then
  log "ArgoCD already installed — skipping"
else
  info "Installing ArgoCD ${ARGOCD_VERSION}..."
  kubectl apply -n argocd -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"

  info "Waiting for ArgoCD pods to be ready (this takes 2-3 minutes)..."
  kubectl wait --for=condition=available deployment/argocd-server \
    -n argocd --timeout=300s
  log "ArgoCD server is ready!"
fi

# ─────────────────────────────────────────────────────────────────────────────
# STEP 7: Install ArgoCD CLI
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 7: Install ArgoCD CLI"

if ! command -v argocd &>/dev/null; then
  info "Installing ArgoCD CLI..."
  if [[ "$OS" == "Darwin" ]]; then
    brew install argocd
  else
    curl -sSL -o /tmp/argocd "https://github.com/argoproj/argo-cd/releases/download/${ARGOCD_VERSION}/argocd-linux-amd64"
    chmod +x /tmp/argocd
    sudo mv /tmp/argocd /usr/local/bin/argocd
  fi
fi
log "ArgoCD CLI: $(argocd version --client --short 2>/dev/null | head -1)"

# ─────────────────────────────────────────────────────────────────────────────
# STEP 8: Expose ArgoCD UI & login
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 8: Configure ArgoCD Access"

# Patch to use LoadBalancer (or NodePort for K3s)
kubectl patch svc argocd-server -n argocd \
  -p '{"spec": {"type": "NodePort"}}' 2>/dev/null || true

# Get ArgoCD initial admin password
ARGOCD_PASSWORD=$(kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d)

log "ArgoCD admin password: ${ARGOCD_PASSWORD}"
echo "$ARGOCD_PASSWORD" > .argocd-password.txt
info "Password saved to .argocd-password.txt (add to .gitignore!)"

# Get the NodePort
ARGOCD_PORT=$(kubectl get svc argocd-server -n argocd \
  -o jsonpath='{.spec.ports[?(@.port==443)].nodePort}' 2>/dev/null || echo "8080")

# Start port-forward in background for login
kubectl port-forward svc/argocd-server -n argocd 8080:443 &>/dev/null &
PF_PID=$!
sleep 5

# Login to ArgoCD
argocd login localhost:8080 \
  --username admin \
  --password "$ARGOCD_PASSWORD" \
  --insecure 2>/dev/null && log "Logged into ArgoCD CLI" || warn "ArgoCD CLI login failed — port-forward may still be starting"

# ─────────────────────────────────────────────────────────────────────────────
# STEP 9: Apply ArgoCD Project & Applications
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 9: Deploying ArgoCD Resources"

info "Applying AppProject..."
kubectl apply -f argocd/projects/gitops-demo-project.yaml

info "Applying ArgoCD Applications (App-of-Apps pattern)..."
# Replace repo URL in all ArgoCD app YAMLs
for f in argocd/applications/*.yaml; do
  kubectl apply -f "$f" && log "Applied: $f"
done

# ─────────────────────────────────────────────────────────────────────────────
# STEP 10: Deploy initial app manifests directly (bootstrapping)
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 10: Bootstrap Initial Deployment"

if command -v kustomize &>/dev/null; then
  info "Applying dev manifests via kustomize..."
  kustomize build k8s-manifests/overlays/dev | kubectl apply -f - || true
else
  info "Applying base manifests directly (kustomize not installed)..."
  kubectl apply -f k8s-manifests/base/ -n gitops-dev || true
fi

# ─────────────────────────────────────────────────────────────────────────────
# STEP 11: Build and run app locally (for testing)
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 11: Local App Test (Docker)"

if command -v docker &>/dev/null; then
  info "Building Docker image locally..."
  cd app-repo
  docker build -t gitops-demo-app:local . && log "Docker image built"

  # Stop any existing container
  docker rm -f gitops-demo-local 2>/dev/null || true

  docker run -d \
    --name gitops-demo-local \
    -p 5001:5000 \
    -e ENVIRONMENT=local \
    -e APP_VERSION=1.0.0-local \
    -e APP_COLOR=purple \
    gitops-demo-app:local

  sleep 3
  HEALTH=$(curl -sf http://localhost:5001/health 2>/dev/null && echo "OK" || echo "FAILED")
  log "Local container health: $HEALTH"
  cd ..
else
  warn "Docker not available — skipping local container test"
fi

# ─────────────────────────────────────────────────────────────────────────────
# STEP 12: Set up GitHub repo (optional)
# ─────────────────────────────────────────────────────────────────────────────
section "STEP 12: Git Repository Setup"

if [[ ! -d ".git" ]]; then
  git init
  git add .
  git commit -m "feat: initial GitOps project setup with ArgoCD multi-env pipeline"
  log "Git repo initialized"
  echo ""
  info "Next steps for GitHub:"
  echo "  1. Create repo at: https://github.com/new (name: gitops-argocd-project)"
  echo "  2. Run: git remote add origin ${REPO_URL}.git"
  echo "  3. Run: git push -u origin main"
  echo "  4. Enable GitHub Actions in repo settings"
  echo "  5. Ensure GitHub Container Registry is enabled for your account"
else
  log "Git repo already initialized"
fi

# ─────────────────────────────────────────────────────────────────────────────
# FINAL: Print access info
# ─────────────────────────────────────────────────────────────────────────────
section "🎉 SETUP COMPLETE"

# Restart port-forward cleanly
kill $PF_PID 2>/dev/null || true

echo -e "${BOLD}${GREEN}"
cat << 'BANNER'
   ___  _ _    ___              _____          _   _
  / __>(_) |_ / _ \ ._  ___   |_   _|___  ___| |_| |
 | <__ | |  _| <_> || || . \    | | / . \/ . | / | |
  \___>|_|\__|\___/ |_||  _/    |_| \___/\___|_|_|_|
                          |_|
BANNER
echo -e "${NC}"

echo -e "${BOLD}ArgoCD UI:${NC}"
echo "  URL:      https://localhost:8080  (run: kubectl port-forward svc/argocd-server -n argocd 8080:443)"
echo "  Username: admin"
echo "  Password: $ARGOCD_PASSWORD"
echo ""
echo -e "${BOLD}App Endpoints:${NC}"
echo "  Local test:  http://localhost:5001"
echo "  Dev (K8s):   kubectl port-forward svc/gitops-demo-app -n gitops-dev 5000:80"
echo "  Staging:     kubectl port-forward svc/gitops-demo-app -n gitops-staging 5000:80"
echo ""
echo -e "${BOLD}Useful Commands:${NC}"
echo "  kubectl get pods -A                            # All pods"
echo "  argocd app list                                # All ArgoCD apps"
echo "  argocd app sync gitops-demo-dev                # Manual sync"
echo "  argocd app get gitops-demo-prod                # App details"
echo "  kubectl rollout history deploy/gitops-demo-app # Rollout history"
echo ""
echo -e "${BOLD}GitOps Workflow:${NC}"
echo "  1. Push code → GitHub Actions builds Docker image"
echo "  2. GitHub Actions commits new image tag to k8s-manifests/"
echo "  3. ArgoCD detects Git change → auto-syncs cluster"
echo "  4. Watch it live: argocd app watch gitops-demo-dev"
echo ""
echo -e "${YELLOW}Don't forget: git push to ${REPO_URL}${NC}"

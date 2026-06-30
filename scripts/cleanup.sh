#!/usr/bin/env bash
# Teardown everything cleanly
set -euo pipefail

echo "Removing ArgoCD applications..."
kubectl delete -f argocd/applications/ --ignore-not-found=true
kubectl delete -f argocd/projects/ --ignore-not-found=true

echo "Removing app namespaces..."
kubectl delete namespace gitops-dev gitops-staging gitops-prod --ignore-not-found=true

echo "Removing ArgoCD..."
kubectl delete -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/v2.10.0/manifests/install.yaml --ignore-not-found=true
kubectl delete namespace argocd --ignore-not-found=true

echo "Stopping Docker containers..."
docker rm -f gitops-demo-local 2>/dev/null || true

echo "Done! Cluster still running. To remove K3s: /usr/local/bin/k3s-uninstall.sh"

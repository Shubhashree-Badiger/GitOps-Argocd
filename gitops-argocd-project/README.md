# 🚀 GitOps Pipeline with ArgoCD on Kubernetes

> Declarative multi-environment continuous delivery using ArgoCD, K3s, Kustomize, and GitHub Actions

---

## ⚡ One-Command Setup

```bash
chmod +x setup.sh && ./setup.sh
```

That's it. The script handles everything below automatically.

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                        DEVELOPER WORKFLOW                           │
│                                                                     │
│  git push ──► GitHub Actions                                        │
│                    │                                                │
│                    ├── 1. Run Tests (pytest)                        │
│                    ├── 2. Build Docker Image                        │
│                    ├── 3. Push to GHCR (GitHub Container Registry)  │
│                    └── 4. Commit new image tag → k8s-manifests/     │
│                                        │                            │
└────────────────────────────────────────┼────────────────────────────┘
                                         │  Git commit
                          ┌──────────────▼──────────────┐
                          │      GitHub Repository       │
                          │   (k8s-manifests/ is the    │
                          │    SOURCE OF TRUTH)          │
                          └──────────────┬──────────────┘
                                         │  ArgoCD polls every 3 min
                          ┌──────────────▼──────────────┐
                          │     Kubernetes Cluster       │
                          │          (K3s)               │
                          │                              │
                          │  ┌─────────┐  ArgoCD watches │
                          │  │ ArgoCD  │◄── Git          │
                          │  └────┬────┘                 │
                          │       │ kubectl apply         │
                          │  ┌────▼─────────────────┐   │
                          │  │  gitops-dev NS        │   │
                          │  │  gitops-staging NS    │   │
                          │  │  gitops-prod NS       │   │
                          │  └──────────────────────-┘   │
                          └─────────────────────────────-┘
```

---

## Project Structure

```
gitops-argocd-project/
│
├── app-repo/                      # Application code
│   ├── src/app.py                 # Flask app
│   ├── Dockerfile                 # Container definition
│   ├── requirements.txt
│   └── tests/test_app.py
│
├── .github/workflows/
│   └── ci-cd.yml                  # GitHub Actions: test → build → push → update manifests
│
├── k8s-manifests/                 # Kubernetes configs (ArgoCD watches this)
│   ├── base/                      # Shared manifests
│   │   ├── deployment.yaml
│   │   ├── service.yaml
│   │   ├── configmap.yaml
│   │   ├── ingress.yaml
│   │   └── kustomization.yaml
│   └── overlays/
│       ├── dev/                   # 1 replica, green theme
│       ├── staging/               # 2 replicas, yellow theme
│       └── prod/                  # 3 replicas, blue theme, more resources
│
├── argocd/
│   ├── projects/
│   │   └── gitops-demo-project.yaml   # ArgoCD AppProject (RBAC scope)
│   └── applications/
│       ├── app-of-apps.yaml           # Root app that manages all apps
│       ├── app-dev.yaml               # Dev environment app
│       ├── app-staging.yaml           # Staging environment app
│       └── app-prod.yaml              # Prod environment app
│
├── scripts/
│   ├── demo.sh                    # Interactive demo (drift, rollback, sync)
│   └── cleanup.sh                 # Remove everything
│
├── docs/
│   └── INTERVIEW_PREP.md          # Full interview Q&A guide
│
└── setup.sh                       # ← ONE-SHOT SETUP SCRIPT
```

---

## What Gets Deployed

| Component | Purpose |
|---|---|
| Flask app | Sample app with `/health`, `/ready`, `/info` endpoints |
| K3s | Lightweight Kubernetes cluster |
| ArgoCD | GitOps controller — watches Git, syncs cluster |
| Kustomize | Environment-specific config overlays |
| GitHub Actions | CI: test → build → push → update manifests |

---

## GitOps Features Demonstrated

| Feature | How |
|---|---|
| **Auto-sync** | `automated.prune: true` in ArgoCD Application |
| **Self-healing** | `selfHeal: true` — reverts manual cluster changes |
| **Drift detection** | ArgoCD UI shows OutOfSync with diff view |
| **Zero-downtime deploy** | `maxUnavailable: 0` in RollingUpdate strategy |
| **Multi-environment** | Kustomize overlays: dev / staging / prod |
| **App-of-Apps** | Single root app manages all child applications |
| **RBAC** | AppProject scopes what can be deployed where |

---

## Access Points After Setup

| Service | Command | URL |
|---|---|---|
| ArgoCD UI | `kubectl port-forward svc/argocd-server -n argocd 8080:443` | https://localhost:8080 |
| Dev app | `kubectl port-forward svc/gitops-demo-app -n gitops-dev 5000:80` | http://localhost:5000 |
| Local Docker | (auto-started by setup.sh) | http://localhost:5001 |

ArgoCD credentials: `admin` / (printed at end of setup.sh, also in `.argocd-password.txt`)

---

## Running the Demo

```bash
# After setup.sh completes:
chmod +x scripts/demo.sh && ./scripts/demo.sh
```

The demo shows:
1. Current app status in ArgoCD
2. Simulated deployment (new image tag)
3. Manual sync trigger
4. **Drift detection** — manually scales pods, ArgoCD reverts it
5. Rollback to previous version

---

## Manual GitOps Workflow (after pushing to GitHub)

```bash
# 1. Make a code change
vim app-repo/src/app.py

# 2. Push to GitHub → Actions runs automatically
git add . && git commit -m "feat: update app" && git push

# 3. Watch ArgoCD pick it up (or force sync)
argocd app sync gitops-demo-dev

# 4. Watch the rollout
kubectl rollout status deploy/gitops-demo-app -n gitops-dev

# 5. Check app
curl http://localhost:5000/info
```

---

## Cleanup

```bash
chmod +x scripts/cleanup.sh && ./scripts/cleanup.sh
```

---

## Resume Bullet Points

- *Architected a declarative GitOps CD pipeline using ArgoCD on K3s, enabling automated app lifecycle management across dev/staging/prod environments*
- *Implemented multi-repo GitOps pattern separating app code from config, using GitHub Actions to build Docker images and dynamically update Kubernetes manifests via Git commits*
- *Configured ArgoCD self-healing and drift detection ensuring environmental consistency and zero-downtime rolling deployments*
- *Leveraged Kustomize overlays for DRY environment-specific configuration management across 3 deployment tiers*

# GitOps ArgoCD Project — Interview Preparation Guide

---

## Resume Line
> **"Architected a declarative GitOps continuous delivery pipeline utilizing ArgoCD on Kubernetes (K3s), implementing multi-environment deployments with automated self-healing, drift detection, and zero-downtime rollouts."**

---

## 30-Second Elevator Pitch

*"I built a production-style GitOps pipeline using ArgoCD on Kubernetes. The idea is that Git is the single source of truth — whenever I push code, GitHub Actions builds a Docker image, updates the Kubernetes manifest in Git, and ArgoCD automatically detects that change and deploys it to the cluster. It also catches configuration drift — if someone manually changes the cluster, ArgoCD reverts it back to match Git. I set up three environments: dev, staging, and prod, all managed declaratively."*

---

## Deep Dive Q&A

### Q: What is GitOps? How is it different from traditional CI/CD?

**Traditional CI/CD (push model):**
- CI pipeline builds artifact → pipeline directly calls `kubectl apply` → deploys to cluster
- Pipeline has direct write access to the cluster
- Cluster state is not stored anywhere — it exists only in the cluster

**GitOps (pull model):**
- Git repository IS the desired state of the cluster
- An agent (ArgoCD) running INSIDE the cluster watches Git and pulls changes
- No external system needs cluster credentials
- Any drift from Git is auto-detected and corrected
- Full audit trail: every cluster change is a Git commit

**Key GitOps principles (OpenGitOps):**
1. Declarative — system state described in Git
2. Versioned & immutable — Git history = deployment history
3. Pulled automatically — cluster pulls from Git, not pushed
4. Continuously reconciled — agent constantly ensures actual == desired

---

### Q: Why ArgoCD specifically?

- **Native Kubernetes CRDs** — Applications and Projects are Kubernetes objects
- **Web UI** — visual diff between desired and live state
- **Self-healing** — automatically reverts manual changes
- **Multi-tenancy** — AppProjects scope what each team can deploy
- **Rollback** — one click to any previous Git commit
- **Health checks** — knows when a Deployment is actually healthy, not just applied
- **Alternatives:** FluxCD (lighter, more GitOps-pure), Spinnaker (heavier, more features)

---

### Q: Explain the multi-repo setup

I separated **app code** from **deployment configuration**:

```
app-repo/          ← developers push here (Python code, Dockerfile)
  src/app.py
  Dockerfile
  .github/workflows/ci-cd.yml   ← GitHub Actions

k8s-manifests/     ← ArgoCD watches this (Kubernetes YAMLs)
  base/            ← shared base manifests
  overlays/
    dev/           ← kustomize patches for dev (1 replica, green)
    staging/       ← 2 replicas, yellow
    prod/          ← 3 replicas, blue, more resources
```

**Why separate repos?**
- Developer doesn't need cluster access
- Ops team controls what gets deployed to prod
- App repo changes ≠ automatic prod deploy (requires PR to config repo)
- Config repo has cleaner history of only deployment changes

---

### Q: Walk me through a complete deployment flow

1. Developer pushes code to `main` branch
2. GitHub Actions CI triggers:
   - Runs `pytest` tests
   - Builds Docker image: `ghcr.io/user/app:sha-abc1234`
   - Pushes image to GitHub Container Registry
3. GitHub Actions CD step:
   - Checks out the `k8s-manifests` repo
   - Runs `kustomize edit set image app=ghcr.io/user/app:sha-abc1234`
   - Commits and pushes to config repo
4. ArgoCD (running in cluster) polls Git every 3 minutes (or via webhook immediately)
5. ArgoCD detects new commit → diffs desired vs live state
6. ArgoCD runs `kubectl apply` with the new manifests
7. Kubernetes performs a RollingUpdate (zero downtime: maxUnavailable=0)
8. ArgoCD waits for Deployment health check to pass
9. Status shows Synced + Healthy in UI

---

### Q: What is drift detection and self-healing?

**Drift** = when the live cluster state diverges from what Git says it should be.

**Causes of drift:**
- Someone runs `kubectl scale deploy/app --replicas=10` manually
- A security team patches a container image directly
- An HPA or cluster autoscaler changes replica counts
- A human debugging emergency changes a ConfigMap

**How ArgoCD detects it:**
- Compares live state (from Kubernetes API) against desired state (from Git) on every sync cycle
- Shows "OutOfSync" in UI with a red indicator and a diff view

**Self-healing** (`selfHeal: true` in the Application spec):
- When drift is detected, ArgoCD automatically re-applies the Git state
- This is why `spec.replicas` in Git is the truth, not whatever's in the cluster

**Interview point:** In production, I configured `ignoreDifferences` for fields managed by HPA (Horizontal Pod Autoscaler) so ArgoCD doesn't fight with it over replica counts.

---

### Q: What is Kustomize and why did you use it?

Kustomize is a Kubernetes-native configuration management tool. It lets you:
- Have a **base** set of manifests shared across environments
- Apply **overlays** (patches) per environment without duplicating YAML

Example: prod overlay adds 3 replicas and 256Mi memory limit without touching base files.

**vs Helm:**
- Helm uses templates (like `{{ .Values.replicas }}`) — more powerful but more complex
- Kustomize uses pure YAML patches — simpler, no templating language
- Both work with ArgoCD. I chose Kustomize for simplicity.

---

### Q: What is the App-of-Apps pattern?

Instead of manually applying each ArgoCD Application YAML, I created one "root" Application that points to the `argocd/applications/` directory. When ArgoCD syncs this root app, it discovers and creates all the child applications automatically.

**Benefits:**
- Bootstrapping a new cluster = apply one manifest
- Adding a new environment = add one YAML file to Git
- Removing an app from cluster = delete the YAML from Git

---

### Q: How did you achieve zero-downtime deployments?

In the Deployment spec:
```yaml
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxSurge: 1        # Add 1 extra pod before removing old one
    maxUnavailable: 0  # Never remove a pod until replacement is healthy
```

Combined with proper liveness/readiness probes:
- `readinessProbe` on `/ready` — pod only receives traffic when it's ready
- `livenessProbe` on `/health` — pod is replaced if it becomes unhealthy
- `terminationGracePeriodSeconds: 30` — pod finishes in-flight requests before dying

---

### Q: What are ArgoCD Sync Waves?

When deploying multiple resources, order matters (e.g., create ConfigMap before Deployment). Sync waves control order:
```yaml
annotations:
  argocd.argoproj.io/sync-wave: "1"  # Lower = deployed first
```

In my app-of-apps, dev deploys first (wave 1), then staging (wave 2), then prod (wave 3).

---

### Q: How is production different from dev in your setup?

| Feature | Dev | Prod |
|---|---|---|
| Branch | `develop` | `main` |
| Replicas | 1 | 3 |
| Auto-deploy | Yes | selfHeal only |
| Memory limit | 128Mi | 256Mi |
| Revision history | 5 | 20 |
| `PruneLast` | No | Yes |

Production has `selfHeal: true` but auto-deploy is intentionally more conservative — new versions appear as "OutOfSync" and require a manual sync (or approval step) in the ArgoCD UI.

---

### Q: What security considerations did you implement?

1. **AppProject scoping** — limits which namespaces and repos each project can access
2. **RBAC roles** — developers can sync dev but not prod
3. **Non-root container** — `USER appuser` in Dockerfile (UID 1001)
4. **No direct cluster access in CI** — pipeline only writes to Git, never touches kubectl
5. **Image from GHCR** — private registry with GitHub token auth
6. **Secrets** — not stored in Git; would use Sealed Secrets or External Secrets Operator in prod

---

### Q: What would you improve with more time?

1. **ArgoCD Image Updater** — watches container registry and auto-commits new tags to Git (removes the GitHub Actions manifest-update step)
2. **Sealed Secrets or Vault** — proper secret management in Git
3. **ArgoCD Notifications** — Slack/email alerts on sync failures
4. **Progressive delivery with Argo Rollouts** — canary deployments (10% → 50% → 100%)
5. **Policy enforcement with OPA Gatekeeper** — prevent non-compliant manifests from being applied
6. **Separate config repo** — true multi-repo GitOps with PR-based promotion

---

## Key Terms to Know Cold

| Term | Definition |
|---|---|
| GitOps | Git as single source of truth for infrastructure |
| Reconciliation loop | ArgoCD constantly syncing desired vs actual state |
| Drift | Divergence between cluster state and Git |
| Self-healing | Auto-revert of drift back to Git state |
| Declarative | Describing desired end state, not steps to get there |
| Kustomize | YAML overlay tool for environment-specific config |
| App-of-Apps | ArgoCD pattern where one app manages other apps |
| Sync wave | Ordering mechanism for resource creation |
| GHCR | GitHub Container Registry |
| CRD | Custom Resource Definition (ArgoCD uses these for Application, AppProject) |

# ct GitOps templates

Way A is rendered manifests in Git, way B a package image with `ct-controller`; see [SKILL.md](SKILL.md).

## Release file (A)

```yaml
apiVersion: ct.cloudticon.com/v1alpha1
kind: Release
metadata:
  name: <release>             # DNS label; one per directory
  namespace: <namespace>      # optional
spec:
  package: <path to package>  # relative to this file
  values:                     # optional; each next to this file, else in the package
    - values-<cluster>.yaml
  allowSecretData: false      # optional
```

In a directory, YAML files that are not Release documents (Helm templates, kustomize patches) are skipped. A single file must contain only Releases.

## ct.lock

```json
{
  "lockVersion": 1,
  "ct": "v0.1.0",
  "packages": [
    {
      "url": "https://github.com/cloudticon/k8s@v1.36.2",
      "commit": "c0953b76a2f12a9554c1cefca983ce5436db26c0",
      "hash": "sha256:..."
    }
  ]
}
```

Hash: sha256 over every regular file's path and content hash, sorted by path, `.git` excluded; symlinks are an error. A pin with `"selected": "v..."` was requested at one version and locked at the higher one `ct lock` selected (`lockVersion` 2).

## Commands

```
ct lock [dir] [--update]
ct vendor [dir] [-o <dir>] [--offline]
ct render <release file|dir> -o <dir> [--locked] [--offline] [--annotate-source]
ct build [dir] --image <repo> --tag <tag> [--set k=v] [--set-string k=v] (--push | --output <file.tar>) [--source <url>] [--revision <sha>]
```

`ct vendor` without `-o` writes `<dir>/vendor/` (marker `vendor/.ct-vendor`); with `-o` it writes the package and its `vendor/` to the output (marker `.ct-vendored`). It refuses an output it did not write, or one that contains or is inside the package.

## Flux (A)

```yaml
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata: { name: app, namespace: flux-system }
spec:
  interval: 5m
  sourceRef: { kind: GitRepository, name: flux-system }
  path: ./apps/app            # overlay, or ./rendered/prod/app
  prune: true
  wait: true
```

## Argo CD (A)

```yaml
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata: { name: prod, namespace: argocd }
spec:
  generators:
    - git:
        repoURL: https://github.com/acme/gitops
        revision: main
        directories: [{ path: rendered/prod/* }]
  template:
    metadata: { name: '{{path.basename}}' }
    spec:
      project: default
      source: { repoURL: https://github.com/acme/gitops, targetRevision: main, path: '{{path}}' }
      destination: { server: https://kubernetes.default.svc }
      syncPolicy: { automated: { prune: true, selfHeal: true } }
```

## Image tag overlay (A)

```yaml
# apps/app/kustomization.yaml - never written by ct
resources: [../../rendered/prod/app]
images:
  - name: ghcr.io/acme/app
    newTag: main-b11fdf9-1797760381  # {"$imagepolicy": "flux-system:app:tag"}
```

## CI check, GitHub Actions (A)

```yaml
name: render
on: pull_request
jobs:
  verify:
    runs-on: ubuntu-latest
    env:
      CT_VERSION: v0.1.0               # the version in ct.lock
    steps:
      - uses: actions/checkout@v4
      - name: Install ct
        run: |
          curl -fsSLo /usr/local/bin/ct \
            "https://github.com/cloudticon/ct/releases/download/${CT_VERSION}/ct-linux-amd64"
          chmod +x /usr/local/bin/ct
      - run: ct render releases/ -o rendered/ --locked --offline
      - run: |
          git status --porcelain rendered/
          test -z "$(git status --porcelain rendered/)"
```

A workflow that renders and commits to the pull request branch must commit with a GitHub App token: commits made with `GITHUB_TOKEN` do not trigger other workflows. Never let CI commit to `main`.

## Package upgrade from the application repository (A)

A workflow in the application repository can open the GitOps pull request: check out the GitOps repository with a GitHub App token (`actions/create-github-app-token`), run `ct vendor <checkout>/deploy -o vendor/...` and `ct render`, commit, open a pull request. The application team needs no direct write access to the GitOps repository.

## Build the package image, GitHub Actions (B)

```yaml
name: package
on: { push: { branches: [main] } }
permissions: { contents: read, packages: write }
jobs:
  build:
    runs-on: ubuntu-latest               # linux/amd64
    env:
      CT_VERSION: v0.1.0                 # the version in ct.lock
    steps:
      - uses: actions/checkout@v4
      - name: Install ct
        run: |
          curl -fsSLo /usr/local/bin/ct \
            "https://github.com/cloudticon/ct/releases/download/${CT_VERSION}/ct-linux-amd64"
          chmod +x /usr/local/bin/ct
      - uses: docker/login-action@v3
        with: { registry: ghcr.io, username: "${{ github.actor }}", password: "${{ secrets.GITHUB_TOKEN }}" }
      - run: echo "TAG=main-${GITHUB_SHA::7}-$(date +%s)" >> "$GITHUB_ENV"   # sortable, for the Flux ImagePolicy
      # build and push the application image ghcr.io/acme/app:$TAG here
      - run: |
          ct build ./deploy --image ghcr.io/acme/app-ct --tag "$TAG" \
            --set image=ghcr.io/acme/app:"$TAG" \
            --source "https://github.com/$GITHUB_REPOSITORY" --revision "$GITHUB_SHA" --push
```

`$TAG` is the same for the application image and the package image.

## Install ct-controller

Commit the manifest of the release to the GitOps repository and let Flux apply it:

```bash
curl -fsSLo infrastructure/controllers/ct-controller.yaml \
  https://github.com/cloudticon/ct/releases/download/v0.1.0/ct-controller.yaml
```

It holds the CRD, the `ct-system` namespace, RBAC, a Service, a NetworkPolicy and the Deployment. Flux accepts an `ExternalArtifact` only with a feature gate (needed in Flux v2.10.2); without it the Kustomization reports `ExternalArtifact feature gate is disabled`. In `clusters/<name>/flux-system/kustomization.yaml`:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - gotk-components.yaml
  - gotk-sync.yaml
patches:
  - target: { kind: Deployment, name: kustomize-controller }
    patch: |
      - op: add
        path: /spec/template/spec/containers/0/args/-
        value: --feature-gates=ExternalArtifact=true
```

If the container already has a `--feature-gates=` argument, extend its list instead.

## Kustomization for a CtRelease

It lives in the application namespace. The Role lists only the kinds the package renders; extend it when the package gets a new kind (otherwise `ApplyFailed`).

```yaml
apiVersion: v1
kind: ServiceAccount
metadata: { name: ct-apply, namespace: app }
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: { name: ct-apply, namespace: app }
rules:
  - apiGroups: [apps]
    resources: [deployments]
    verbs: [get, list, watch, create, update, patch, delete]
  - apiGroups: [""]
    resources: [services, configmaps]
    verbs: [get, list, watch, create, update, patch, delete]
  - apiGroups: [policy]
    resources: [poddisruptionbudgets]
    verbs: [get, list, watch, create, update, patch, delete]
  - apiGroups: [gateway.networking.k8s.io]
    resources: [httproutes]
    verbs: [get, list, watch, create, update, patch, delete]
  # read only, for the health checks of wait: true
  - apiGroups: [apps]
    resources: [replicasets]
    verbs: [get, list, watch]
  - apiGroups: [""]
    resources: [pods]
    verbs: [get, list, watch]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: { name: ct-apply, namespace: app }
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: Role, name: ct-apply }
subjects:
  - { kind: ServiceAccount, name: ct-apply, namespace: app }
---
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata: { name: app-ct, namespace: app }
spec:
  interval: 10m
  prune: true
  wait: true
  serviceAccountName: ct-apply
  sourceRef:
    kind: ExternalArtifact
    name: app                 # the CtRelease name
  path: ./
```

## Moving a release from ct apply to GitOps

1. Render it (`ct render`, or a `CtRelease` without a Kustomization); compare with the live objects (`flux diff kustomization`, Argo CD diff).
2. Let the GitOps tool take the objects over.
3. Remove the `ct-inventory-<release>` ConfigMap and stop running `ct apply` for that release. Do not run `ct delete`: the live objects still carry the release label.

## Further reading

- https://github.com/cloudticon/ct/blob/master/docs/gitops.md
- https://github.com/cloudticon/ct/blob/master/docs/ct-controller.md

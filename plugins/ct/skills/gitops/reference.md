# ct GitOps templates

## Release file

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
  "ct": "v0.1.0-beta.N",
  "packages": [
    {
      "url": "https://github.com/cloudticon/k8s@master",
      "commit": "e2a3c214f29619fd1e66d8cc10e4cd43c3f1e9df",
      "hash": "sha256:..."
    }
  ]
}
```

Hash: sha256 over every regular file's path and content hash, sorted by path, `.git` excluded; symlinks are an error.

## Commands

```
ct lock [dir] [--update]
ct vendor [dir] [-o <dir>] [--offline]
ct render <release file|dir> -o <dir> [--locked] [--offline] [--annotate-source]
```

`ct vendor` without `-o` writes `<dir>/vendor/` (marker `vendor/.ct-vendor`); with `-o` it writes the package and its `vendor/` to the output (marker `.ct-vendored`). It refuses an output it did not write, or one that contains or is inside the package.

## Flux

```yaml
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata: { name: app, namespace: flux-system }
spec:
  interval: 5m
  sourceRef: { kind: GitRepository, name: flux-system }
  path: ./apps/app            # overlay, or ./rendered/krs/app
  prune: true
  wait: true
```

## Argo CD

```yaml
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata: { name: krs, namespace: argocd }
spec:
  generators:
    - git:
        repoURL: https://github.com/acme/gitops
        revision: main
        directories: [{ path: rendered/krs/* }]
  template:
    metadata: { name: '{{path.basename}}' }
    spec:
      project: default
      source: { repoURL: https://github.com/acme/gitops, targetRevision: main, path: '{{path}}' }
      destination: { server: https://kubernetes.default.svc }
      syncPolicy: { automated: { prune: true, selfHeal: true } }
```

## Image tag overlay

```yaml
# apps/app/kustomization.yaml - never written by ct
resources: [../../rendered/krs/app]
images:
  - name: ghcr.io/acme/app
    newTag: main-b11fdf9-1797760381  # {"$imagepolicy": "flux-system:app:tag"}
```

## CI check (GitHub Actions)

```yaml
name: render
on: pull_request
jobs:
  verify:
    runs-on: ubuntu-latest
    env:
      CT_VERSION: v0.1.0-beta.N        # the version in ct.lock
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

## Package upgrade from the application repository

A workflow in the application repository can open the GitOps pull request: check out the GitOps repository with a GitHub App token (`actions/create-github-app-token`), run `ct vendor <checkout>/deploy -o vendor/...` and `ct render`, commit, open a pull request. The application team needs no direct write access to the GitOps repository.

## Moving a release from ct apply to GitOps

1. Render it with `ct render`; compare with the live objects (`flux diff kustomization`, Argo CD diff).
2. Let the GitOps tool take the objects over.
3. Remove the `ct-inventory-<release>` ConfigMap and stop running `ct apply` for that release. Do not run `ct delete`: the live objects still carry the release label.

## Further reading

https://github.com/cloudticon/ct/blob/master/docs/gitops.md

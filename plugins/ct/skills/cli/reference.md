# ct CLI reference

## Global flags

```
--error-format string   text (default), or json for tools and AI agents
```

## Commands

```
ct init [dir] [flags]
  -d, --dir string            project directory (default ".")
      --force                 overwrite an existing main.ct and values.json (AGENTS.md, CLAUDE.md and .gitattributes are never overwritten)
  Writes main.ct, values.json, AGENTS.md (work loop for coding agents), CLAUDE.md (@AGENTS.md) and .gitattributes.

ct template <name> <dir|repo> [flags]
  -n, --namespace string      default namespace for resources
  -o, --output string         yaml or json (default "yaml")
  -f, --values stringArray    overrides layered on the project values file; repeat to deep-merge left to right
      --set stringArray       override a value (typed)
      --set-string stringArray  override a value as a string
      --validate              check objects against the Kubernetes API (default true)
      --no-cache              re-download the source and imported packages
      --locked                fail unless ct.lock pins exactly the imported packages and was written by this ct
      --offline               never download packages: use vendor/ or the package cache only

ct check [dir] [flags]
      --name string           Release.name (default: the directory name)
  -n, --namespace string      Release.namespace (default "default")
  -f, --values stringArray    check this combination only (default: the base and each values-* file)
      --set, --set-string, --validate, --locked, --offline   as in ct template

ct explain <Kind>[.<field>...] | <package> [<export>] [flags]
      --api-version string    apiVersion when the kind is served under several (kinds only)
  -o, --output string         text or json (default text)
  Kind: offline field reference for built-in kinds; case-insensitive, list indexes ignored. CRDs are not covered.
  Package (github.com/cloudticon/k8s-factories@v1.1.0): its exports. With an export (app.web): the options of a factory,
  or where any other export is defined. Read from ct.lock's pin, vendor/ or the cache; downloaded only when missing.
  Unknown kind, field or export exits 2 with the closest match.

ct apply <name> <dir|repo> [flags]
  (template flags, with -o defaulting to no output, plus)
      --context string        kubeconfig context (required when stdin is not a terminal)
      --create-namespace      create the namespace if it does not exist
      --dry-run               server-side dry run of every object and a summary; writes nothing
      --adopt                 take over existing objects this release does not own
      --force-conflicts       take over fields another field manager owns
      --prune-namespaces      prune Namespaces the release no longer renders (kept by default)
      --prune-crds            prune CRDs the release no longer renders (kept by default)

ct diff <name> <dir|repo> [flags]
  (apply flags except --dry-run, plus)
  -o, --output string         text or json (default text)
  Prints create / change / none / prune / keep per object with a unified YAML diff; exits 0 either way. Secret values are masked.
  -o json: [{action, apiVersion, kind, namespace, name, diff}]

ct delete <name> [flags]
  -n, --namespace string      namespace holding the release inventory
      --context string        kubeconfig context (required when stdin is not a terminal)
      --dry-run               list what would be deleted, in deletion order; change nothing
      --delete-namespaces     also delete the release's Namespaces (kept by default)
      --delete-crds           also delete the release's CRDs (kept by default)

ct list [flags]
  -n, --namespace string      namespace to search
  -A, --all-namespaces        all namespaces
      --context string        kubeconfig context
  -o, --output string         table, json or yaml (default table)

ct lock [dir] [flags]
      --update                re-resolve every version instead of keeping existing pins

ct vendor [dir] [flags]
  -o, --output string         copy the package and its dependencies here (default: vendor/ in place)
      --offline               never download: use the package cache only

ct render <release file|dir> [flags]      (GitOps; see the gitops skill)
  -o, --output string         output directory (required)
      --locked, --offline     as above
      --annotate-source       annotate objects with the main.ct position that registered them

ct dev [flags]                            (see the dev skill)
      --confine-sync          sync only files inside the project directory, also through links
      --env-file string       .env file to load ("" to skip) (default ".env")
      --context string        kubeconfig context (required when stdin is not a terminal)
      --name string           release name (default "dev")
      --create-namespace      create the namespace before apply (default true)
      --delete                delete the dev release and exit

ct build [dir] [flags]                    (package image for ct-controller; see the gitops skill)
      --image string          image repository, e.g. ghcr.io/acme/app-package (required)
      --tag stringArray       image tag (repeatable, at least one)
      --set, --set-string     build-time values baked into the image
      --push                  push to the registry (credentials from the docker config)
      --output string         write the image as a tarball (--push or --output is required)
      --source, --revision    org.opencontainers.image.source and .revision labels
  Prints <image>@<digest>. Same package and --set, same digest. Needs ct.lock written by this ct; linux/amd64 only.

ct contract render [flags]                (runs inside a package image, started by ct-controller; not for people)
      --contract int          render contract version, 1
      --release-name, --namespace, --values, --package-ref   filled in by the controller
  Prints the result envelope on stdout. To see what a package renders, use ct template.

ct gen crd <file|dir|https-url>... [flags]
  -o, --output string         output directory (default "resources"); writes <out>/<group with dashes>/<version>.ts
      --import string         module the files import resource and z from (default "../../"); in a project pass github.com/cloudticon/k8s@v1.36.2

ct gen kube <version> [flags]             (built-in kinds of a Kubernetes release, e.g. v1.37.4)
  -o, --output, --import      as in ct gen crd
      --group-versions strings  group-versions to generate (v1 is the core group; default: the groups of cloudticon/k8s)
      --source string         read the OpenAPI v3 files from this directory instead of downloading them

ct types [dir] [flags]
      --output string         output directory (default ~/.ct/types/<project-hash>)
      --operator              include operator globals
      --dev                   also generate dev.d.ts for dev.ct
  values.d.ts (CtValues from the values file) and globals.d.ts (Values, Release, hashedName); caches URL imports for the editor.
```

## Values layering

1. project values file: first of `values.json`, `values.yaml`, `values.yml` (always the base)
2. each `-f` file, left to right (a relative `-f` not found in the working directory is looked up in the project)
3. `--set`, `--set-string`

Objects deep-merge; arrays and scalars are replaced.

## Exit codes

| Exit | Meaning |
| --- | --- |
| 0 | success |
| 1 | error in code, values, manifests, lock or Release files, or the cluster rejected a particular object (`forbidden`, `invalid-value`, `missing-field`, `unknown-field`, `unknown-kind`, `not-owned`, `field-conflict`, `error`); `empty-render` |
| 2 | wrong use of ct (`usage`) |
| 3 | the cluster is unreachable or a request failed as a whole; `namespace-not-found`, `release-locked`; in `ct dev` also any failure that is not a diagnostic |

## Diagnostic codes

| Code | Meaning |
| --- | --- |
| `syntax` | source does not parse |
| `import` | import not resolvable, not downloadable, or not available offline |
| `import-outside-package` | import leaves its package (`../`, absolute path, symlink out, unsupported file type) |
| `async-not-supported` | `async`/`await`; rendering is synchronous |
| `runtime` | the script threw |
| `invalid-input` | a package factory rejected its argument (`path` names the field) |
| `timeout` | render > 1 minute |
| `memory-limit` | heap grew > 1 GiB |
| `values` | values file missing or invalid |
| `unknown-values-key` | read of an undeclared values key |
| `duplicate-resource` | same kind + namespace + name twice |
| `invalid-resource` | not a valid Kubernetes object |
| `unknown-kind` | kind not known / CRD not served |
| `unknown-field` | field not in the schema (built-in kinds, and custom resources with a registered schema) |
| `invalid-value` | wrong type, format or admission rule; immutable field changed |
| `missing-field` | required field missing |
| `lock-mismatch` | ct.lock missing/invalid, import not pinned, unused pin, package not vendored |
| `package-hash-mismatch` | package files differ from the hash in ct.lock |
| `ct-version-mismatch` | ct.lock written by another ct version |
| `version-conflict` | one package imported at two versions; `ct lock` selects one, or import the same tag everywhere |
| `invalid-release` | Release file invalid, or two releases render to the same directory |
| `secret-data` | `ct render` met a Secret with data/stringData |
| `render-output-too-large` | a package image renders more than 4 MiB after gzip |
| `namespace-not-found` | target namespace missing (exit 3) |
| `forbidden` | cluster refused access to an object (exit 1) |
| `not-owned` | existing object belongs to no or another release |
| `field-conflict` | another field manager owns fields the code sets |
| `empty-render` | empty render would prune the whole release |
| `release-locked` | another ct run holds the release Lease (exit 3) |
| `usage` | wrong arguments or flags (exit 2) |
| `error` | anything else |

## JSON error shape

```json
{
  "errors": [
    {
      "code": "invalid-value",
      "message": "Invalid value: expected an integer, got string",
      "file": "main.ct",
      "line": 3,
      "column": 11,
      "resource": "Deployment \"web\" (namespace \"prod\")",
      "path": "spec.replicas",
      "hint": "...",
      "stack": [{ "file": "...", "line": 3, "column": 11, "function": "web" }]
    }
  ]
}
```

In `ct render`, a diagnostic also has `release` (the Release file); `file` is then relative to that release's package.

## Labels and annotations ct sets on apply

| Key | Value |
| --- | --- |
| label `app.kubernetes.io/managed-by` | `ct` (defaulted) |
| label `ct.cloudticon.com/instance` | release name (always wins) |
| annotation `ct.cloudticon.com/release-namespace` | release namespace |
| ConfigMap `ct-inventory-<release>` | inventory, with object UIDs |
| Lease `ct-release-<release>` | held while apply/delete runs |

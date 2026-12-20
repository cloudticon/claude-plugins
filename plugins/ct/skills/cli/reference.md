# ct CLI reference

## Global flags

```
--error-format string   text (default), or json for tools and AI agents
```

## Commands

```
ct init [dir] [flags]
  -d, --dir string            project directory (default ".")
      --force                 overwrite an existing main.ct and values.json (AGENTS.md and CLAUDE.md are never overwritten)
  Writes main.ct, values.json, AGENTS.md (work loop for coding agents) and CLAUDE.md (@AGENTS.md).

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

ct explain <Kind>[.<field>...] [flags]
      --api-version string    apiVersion when the kind is served under several
  -o, --output string         text or json (default text)
  Offline field reference for built-in kinds; case-insensitive, list indexes ignored.
  Unknown kind or field exits 2 with the closest match. CRDs are not covered.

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
  Prints create / change / none / prune / keep per object with a unified YAML diff; exits 0 either way.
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
      --env-file string       .env file to load ("" to skip) (default ".env")
      --context string        kubeconfig context (required when stdin is not a terminal)
      --name string           release name (default "dev")
      --create-namespace      create the namespace before apply (default true)
      --delete                delete the dev release and exit

ct types [dir] [flags]
      --output string         output directory (default ~/.ct/types/<project-hash>)
      --operator              include operator globals
      --dev                   also generate dev.d.ts for dev.ct
  values.d.ts (CtValues from the values file) and globals.d.ts (Values, Release); caches URL imports for the editor.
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
| 1 | error in code, values, manifests, lock or Release files; `not-owned`, `field-conflict`, `empty-render` |
| 2 | wrong use of ct (`usage`) |
| 3 | cluster error; `namespace-not-found`, `release-locked` |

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
| `unknown-field` | field not in the schema |
| `invalid-value` | wrong type, format or admission rule; immutable field changed |
| `missing-field` | required field missing |
| `lock-mismatch` | ct.lock missing/invalid, import not pinned, unused pin, package not vendored |
| `package-hash-mismatch` | package files differ from the hash in ct.lock |
| `ct-version-mismatch` | ct.lock written by another ct version |
| `invalid-release` | Release file invalid, or two releases render to the same directory |
| `secret-data` | `ct render` met a Secret with data/stringData |
| `namespace-not-found` | target namespace missing (exit 3) |
| `forbidden` | cluster refused access |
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
      "stack": [{ "file": "...", "line": 3, "column": 11, "function": "webApp" }]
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

---
name: cli
description: Run the ct CLI (Cloudticon) to check, render, preview, apply and delete Kubernetes packages written in TypeScript (main.ct). Use when the user mentions ct init, ct check, ct template, ct diff, ct apply, ct delete, ct list, ct explain, ct types, ct lock, ct vendor, main.ct or values files, asks to render or validate Kubernetes YAML with ct, deploy a ct release, or fix a ct diagnostic (codes such as unknown-field, invalid-value, unknown-values-key, not-owned, field-conflict, release-locked) or exit code.
---

# ct CLI

ct renders Kubernetes packages written in TypeScript (`main.ct`), validates every object against the Kubernetes API types, and applies them with server-side apply. It is a single static Go binary: no Node.js, no npm, no `tsconfig.json`.

Full flag reference: [reference.md](reference.md). Writing `main.ct`: the `authoring` skill. GitOps (`ct render`): the `gitops` skill. `ct dev`: the `dev` skill.

## Argument order

Release-oriented commands take **the release name first, then the source**:

```bash
ct template <name> <dir|repo> [flags]
ct apply    <name> <dir|repo> [flags]
ct diff     <name> <dir|repo> [flags]
ct delete   <name> -n <namespace>      # no source: deletes what the inventory tracks
```

`<dir|repo>` is a directory or a remote source such as `github.com/acme/app@v1.2.0/deploy`.

## The work loop

Follow this loop for every change. It needs no cluster until step 4.

1. Edit `main.ct` or a values file.
2. `ct check` — renders and validates the base values file and, separately, every `values-*` file. One line per variant.
3. Read the diagnostics: each has `file:line:column`, a stable `[code]` and usually a `hint`. Fix the **first** one, run `ct check` again, repeat until it exits 0. Add `--error-format json` to get structured errors.
4. Before touching a cluster: `ct diff <name> . -n <ns> --context <ctx>` (or `ct apply ... --dry-run`).
5. `ct apply <name> . -n <ns> --context <ctx>`.

```bash
ct init                                   # main.ct, values.json, AGENTS.md, CLAUDE.md
ct check
ct template web . -n prod -f values-prod.yaml --set replicas=3
ct explain Deployment.spec.template.spec.containers   # field reference, offline
ct diff web . -n prod --context prod-cluster
ct apply web . -n prod --context prod-cluster
ct list -n prod
ct delete web -n prod --context prod-cluster --dry-run
```

## Safety rules

- **Always pass `--context`** for `apply`, `diff`, `delete` and `dev`. Without a terminal (agents, CI) ct refuses to run without it (exit 2) and lists the contexts. Never rely on the default kubeconfig context; it may be a production cluster.
- Preview with `ct diff` before `ct apply` on any shared cluster.
- Never use `--validate=false` to silence real errors. It is only for clusters newer than ct where a real field is reported as `unknown-field`.
- `--adopt`, `--force-conflicts`, `--prune-namespaces`, `--prune-crds`, `--delete-namespaces`, `--delete-crds` change or delete things that are not plainly the release's. Use them only when the user asks, after a `ct diff`.

## Values

- The project values file (`values.json`, `values.yaml` or `values.yml`) is **always the base**. Each `-f` file deep-merges on top, left to right; `--set` / `--set-string` last. Objects merge by key; arrays are replaced.
- Put only overrides in `-f` files (`values-prod.yaml`). `ct check` picks up every `values-*` file automatically.
- Reading a key no values file declares is an error (`unknown-values-key`, with "did you mean"). Declare optional keys as `null` and read them with `?.` / `??`.
- `--set` types numbers, `true`/`false` and `null` only when they round-trip (`1.10` stays a string); use `--set-string` to force a string. Escape dots in keys: `--set 'annotations.nginx\.ingress\.kubernetes\.io/rewrite-target=/'`.

## Exit codes

| Exit | Meaning | Action |
| --- | --- | --- |
| 0 | success | — |
| 1 | the code, values, manifests, lock or Release files are wrong (also `not-owned`, `field-conflict`, `empty-render`) | fix what the diagnostic points at |
| 2 | ct was called wrongly | read the usage line and example in the hint |
| 3 | cluster problem: connection, RBAC, rejection, `namespace-not-found`, `release-locked` | check `--context`, kubeconfig, RBAC; retry `release-locked` later |

## Reading diagnostics

```
main.ct:3:11: Deployment "web" (namespace "prod"): spec.replicas: Invalid value: expected an integer, got string [invalid-value]
  hint: ...
```

With `--error-format json`, stderr is `{"errors":[{"code","message","file","line","column","resource","path","hint","stack"}]}`. `ct check --error-format json` prints one document on stdout instead: `{ok, release, namespace, variants:[{name, files, ok, errors}]}`.

Common codes and fixes:

| Code | Fix |
| --- | --- |
| `unknown-field` | wrong name or nesting; run the `ct explain ...` from the hint |
| `invalid-value` | wrong type/format, selector not matching template labels, port name > 15 chars, immutable field changed |
| `missing-field` | add the required field |
| `unknown-values-key` | declare the key in the values file (`null` if optional) |
| `duplicate-resource` | two objects share kind + namespace + name |
| `unknown-kind` | install the CRD, or register it in `main.ct` |
| `import`, `import-outside-package` | see the `authoring` skill |
| `lock-mismatch`, `package-hash-mismatch`, `ct-version-mismatch` | see "Packages and ct.lock" below |
| `not-owned` | the object exists and is not this release's; `--adopt` only if the user wants ct to take it over |
| `field-conflict` | another field manager (HPA, kubectl edit) owns the field; stop setting it in code, or `--force-conflicts` |
| `empty-render` | the render is empty and would prune the release; fix the input, or use `ct delete` on purpose |
| `release-locked` | another ct run holds the Lease `ct-release-<name>`; wait (≤ 2 min after a crash) |
| `forbidden` | wrong `--context` or missing RBAC (also `coordination.k8s.io` `leases`) |

The full list is in [reference.md](reference.md#diagnostic-codes).

## Packages and ct.lock

Imports by URL (`github.com/cloudticon/k8s@master`) are cached in `$CT_CACHE_DIR` or `~/.ct/cache/`. To read a package's source (which options a factory takes), open it there: `~/.ct/cache/github.com/cloudticon/k8s-factories@master/`. Do not edit the cache.

- `ct lock` pins every import (also imports of imports) to a commit and a content hash in `ct.lock`, plus the ct version. Commit it. `ct lock --update` moves the pins.
- `--locked` (template, check, apply, diff) fails if an import is not pinned, a pin is unused (`lock-mismatch`), or the lock was written by another ct (`ct-version-mismatch`: install that ct, or re-run `ct lock`).
- `--offline` never downloads; packages come from `vendor/` or the cache.
- `ct vendor` copies the pinned packages into `vendor/`; a package with `vendor/` renders only from it. Never edit `vendor/` by hand (`package-hash-mismatch`).

## How apply behaves

- Server-side apply with field manager `ct-<release>`, no force, in Helm's install order. CRDs first; custom resources wait until their CRD is served.
- An existing object without the release's `ct.cloudticon.com/instance` label → `not-owned` unless `--adopt`.
- Prune and `ct delete` remove only objects that carry the release's label and the UID ct applied. Namespaces and CRDs are kept unless `--prune-*` / `--delete-*` flags.
- `ct apply` and `ct delete` hold a Lease `ct-release-<name>`; a second concurrent run gets `release-locked` (exit 3).
- Each release has an inventory ConfigMap `ct-inventory-<name>`.

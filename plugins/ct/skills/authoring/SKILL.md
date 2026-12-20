---
name: authoring
description: Write and change ct packages (Cloudticon), Kubernetes manifests in TypeScript: main.ct, values files, the webApp/expose/createFactory factories from k8s-factories, typed primitives from cloudticon/k8s (deployment, service, configMap...), resource() for CRDs, URL imports, shared factory packages and invalid-input errors. Use when the user writes or edits .ct files or values.json, converts a Helm chart or plain YAML to ct, builds a reusable ct package, or asks how to express a Kubernetes object in ct.
---

# Writing ct packages

A ct package is a directory with `main.ct` (TypeScript) and a values file. Every factory call **registers** one Kubernetes object; ct collects them, validates them against the Kubernetes API types and prints or applies them. Check every change with `ct check` (see the `cli` skill).

Detailed API: [reference.md](reference.md). Complete examples: [examples.md](examples.md).

## Project layout

```
deploy/
  main.ct          # entry point
  values.json      # base values (or values.yaml); read as Values.<key>
  values-prod.yaml # overrides; ct check validates each values-* file
  lib/*.ct         # local helpers, imported relatively
  ct.lock          # pinned imports (ct lock); commit it
```

No `package.json`, no `tsconfig.json`, no `node_modules`. `ct init` creates `main.ct`, `values.json`, `AGENTS.md` and `CLAUDE.md`.

## Choose the layer

1. **Factories** — `github.com/cloudticon/k8s-factories@master`: `webApp` (Deployment + Service, optional HPA, PVCs, routing), `expose` (Istio VirtualService/Gateway/Certificate or Ingress), `env`, `vol`, `createFactory`. Prefer these for ordinary web workloads.
2. **Primitives** — `github.com/cloudticon/k8s@master`: one typed factory per kind (`deployment`, `service`, `configMap`, `cronJob`, `ingress`, `role`, Istio and cert-manager kinds...). Use for everything else.
3. **`resource()`** — a typed factory for any CRD.

## Primitives take flat arguments

`name`, `namespace`, `labels`, `annotations` become `metadata`; every other field goes to `spec` (or to the top level for kinds without a spec, such as ConfigMap `data`, Secret `stringData`, Role `rules`). Do **not** nest `metadata:` / `spec:` yourself.

```ts
import { deployment, service, configMap } from "github.com/cloudticon/k8s@master";

const labels = { app: Release.name };

const web = deployment({
  name: Release.name,
  replicas: Values.replicas,
  selector: { matchLabels: labels },
  template: {
    metadata: { labels },          // pod template keeps its own metadata/spec
    spec: {
      containers: [{ name: "web", image: Values.image, ports: [{ name: "http", containerPort: 8080 }] }],
    },
  },
});

service({
  name: Release.name,
  selector: web.spec.selector.matchLabels,   // reference, not a copy
  ports: [{ port: 80, targetPort: "http" }],
});

configMap({ name: `${Release.name}-config`, data: { LOG_LEVEL: Values.logLevel ?? "info" } });
```

Each call returns the manifest, so objects can reference each other.

## Factories

```ts
import { webApp, expose, env, vol } from "github.com/cloudticon/k8s-factories@master";

const api = webApp({
  name: "api",
  image: Values.image,
  port: 8080,
  replicas: Values.replicas,
  resources: "medium",                       // small | medium | large | explicit requests/limits
  probes: "/healthz",                        // liveness + readiness on the app port
  env: { NODE_ENV: "production", DB_PASSWORD: env.secret("db", "password") },
  volumes: { "/data": vol.pvc({ size: "10Gi" }), "/tmp": vol.emptyDir() },  // key = mount path
  hpa: { min: 2, max: 10, cpu: 80 },
});

expose({
  name: "api",
  type: "ingress",                           // or "istio"
  host: Values.host,
  ingressClassName: "nginx",
  routes: [{ prefix: "/", destination: api }],
});
```

`webApp` returns `{ deploy, svc }`. Platform teams wrap these with `createFactory()` and publish their defaults as a package (see reference).

## Values rules

- Every key the code reads must be declared in the values file. Reading an undeclared key fails with `unknown-values-key`.
- Optional keys: declare as `null` and read with `?.` / `??` (`"logLevel": null` → `Values.logLevel ?? "info"`).
- Arrays of objects: give every entry every key (`null` when the default is fine).
- Put environment differences in `values-<env>.yaml` files containing only overrides.
- Use `Release.name` and `Release.namespace` instead of hard-coded names and namespaces. Leave `namespace` out of objects so `-n` applies.

## Language rules

- Plain TypeScript, synchronous: no `async`/`await`, no npm packages, no Node APIs, no file system or network.
- Imports are URLs (`github.com/<owner>/<repo>@<tag-or-branch>[/sub/path]`, other git hosts work) or relative paths inside the package (`./lib/worker`; `.ct`/`.ts` extensions optional). Relative imports cannot leave the package (`import-outside-package`); allowed file types are `.ts`, `.ct`, `.tsx`, `.js`, `.json`.
- Output is deterministic: `Date` is always 1970-01-01T00:00:00Z and `Math.random()` is seeded. Never use them for timestamps or unique names; pass such data in values (`--set image.tag=...`).
- Every object needs a unique kind + namespace + name (`duplicate-resource`).
- Loops, conditionals and helper functions are the way to reuse: `for (const w of Values.workers) worker(w);`, `if (Values.redis?.enabled) { ... }`.
- To see what a factory accepts, read its source in the package cache (`~/.ct/cache/github.com/cloudticon/k8s-factories@master/`, or `$CT_CACHE_DIR`). Do not edit the cache.

## Packages you publish

A package is a git repository; tag releases. Validate inputs and throw errors with a stable code so users get a diagnostic at **their** call site:

```ts
export function worker(opts: { name: string; replicas?: number }) {
  if (opts.replicas !== undefined && !Number.isInteger(opts.replicas)) {
    throw Object.assign(new Error("expected an integer"), {
      code: "invalid-input", path: "replicas", hint: "pass an integer, e.g. replicas: 3",
    });
  }
  // ...
}
```

Run `ct lock` in every package and in every project that imports packages; commit `ct.lock`.

## Converting from Helm or YAML

1. Move `values.yaml` keys into the values file; declare optional ones as `null`.
2. Replace each template with a factory call; prefer `webApp` for Deployment + Service pairs.
3. Replace `{{ include "x.labels" }}` helpers with a TypeScript function or a shared constant.
4. Run `ct check` and fix diagnostics until it exits 0; compare with `helm template` output if available.

---
name: authoring
description: Write and change ct packages (Cloudticon), Kubernetes manifests in TypeScript - main.ct, values files, the app.web/worker/job/cron/stateful, expose and createPlatform factories from k8s-factories, typed primitives from cloudticon/k8s (deployment, service, configMap...), resource() and generated modules for CRDs, URL imports, shared factory packages and invalid-input errors. Use when the user writes or edits .ct files or values.json, converts a Helm chart or plain YAML to ct, builds a reusable ct package, or asks how to express a Kubernetes object in ct. Polish triggers - "napisz main.ct", "dodaj serwis w ct", "przepisz chart Helma na ct", "zamień YAML na ct", "dodaj zmienną do values", "wystaw aplikację pod domeną w ct", "zrób paczkę ct", "jak to zapisać w ct".
---

# Writing ct packages

A ct package is a directory with `main.ct` (TypeScript) and a values file. Every factory call **registers** Kubernetes objects; ct collects them, validates them against the Kubernetes API types and prints or applies them. Check every change with `ct check` (see the `cli` skill).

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

No `package.json`, no `tsconfig.json`, no `node_modules`. `ct init` creates `main.ct`, `values.json`, `AGENTS.md`, `CLAUDE.md` and `.gitattributes`.

## Choose the layer

1. **Factories** — `github.com/cloudticon/k8s-factories@v1.1.0`: `app.web`, `app.worker`, `app.job`, `app.cron`, `app.stateful`, `expose.http` (Gateway API), `expose.ingress`, `createPlatform`, and the helpers `config`, `secret`, `env`, `probe`, `vol`, `policy`. Prefer these for ordinary workloads.
2. **Primitives** — `github.com/cloudticon/k8s@v1.36.2`: one typed factory per built-in kind (`deployment`, `service`, `configMap`, `cronJob`, `ingress`, `role`...). Use for everything else.
3. **CRDs** — `resource()` for one kind by hand, or modules generated with `ct gen crd` (see the `cli` skill).

Look options up instead of guessing; this works offline once the package is cached:

```bash
ct explain github.com/cloudticon/k8s-factories@v1.1.0           # what the package exports
ct explain github.com/cloudticon/k8s-factories@v1.1.0 app.web   # options of one factory
ct explain Deployment.spec.strategy                             # fields of a built-in kind
```

## Factories

```ts
import { app, config, env, expose, probe, secret, vol } from "github.com/cloudticon/k8s-factories@v1.1.0";

const settings = config("api-env", { NODE_ENV: "production", LOG_LEVEL: Values.logLevel ?? "info" });
const db = secret("api-db", { keys: ["password"] });   // the Secret already exists in the cluster

const api = app.web({
  name: "api",
  image: Values.image,
  ports: { http: 8080 },                     // named ports; the Service exposes the same names
  envFrom: [settings],                       // changed values rename the ConfigMap and roll the pods
  env: { DB_PASSWORD: db.key("password"), POD_IP: env.field("status.podIP") },
  probes: probe.http("/healthz"),            // startup, readiness and liveness on port "http"
  resources: "small",                        // small | medium | large | { requests, limits }
  scaling: { min: 2, max: 5 },               // HPA + PDB; use replicas for a fixed number
  volumes: { "/tmp": vol.emptyDir() },       // key = mount path
});

expose.ingress({
  name: "api",
  hosts: [Values.host],
  className: "nginx",
  routes: { "/": api },                      // path prefix -> app
});
```

- An option a factory does not know, a missing required one or a wrong type stops the render with `invalid-input`, the option's path and a hint:

  ```
  main.ct:3:8: replcas: unknown field "replcas" [invalid-input]
    hint: did you mean "replicas"?
  ```

- Leave an option out instead of passing `null`; for an optional value write `replicas: Values.replicas ?? undefined`.
- Pods run as non-root with all capabilities dropped. An image whose `USER` is a name needs `runAsUser: <uid>`; one that must run as root needs `securityContext: false`.
- Anything a factory has no option for goes through `patch: { workload, pod, container, service }`, a deep merge into the rendered objects. Do not fall back to primitives for one missing field.
- `createPlatform` sets the Gateway, the secret store, monitoring and defaults for every app once; use the `app` it returns.

## Primitives take flat arguments

`name`, `namespace`, `labels`, `annotations` become `metadata`; every other field goes to `spec` (or to the top level for kinds without a spec, such as ConfigMap `data`, Secret `stringData`, Role `rules`). Do **not** nest `metadata:` / `spec:` yourself.

```ts
import { deployment, service, configMap } from "github.com/cloudticon/k8s@v1.36.2";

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

Each call returns the manifest, so objects can reference each other. (`app.*` returns a handle for `expose` and `policy`, not the manifest.)

## Values rules

- Every key the code reads must be declared in the values file. Reading an undeclared key fails with `unknown-values-key`.
- Optional keys: declare as `null` and read with `?.` / `??` (`"logLevel": null` → `Values.logLevel ?? "info"`).
- Arrays of objects: give every entry every key (`null` when the default is fine).
- Put environment differences in `values-<env>.yaml` files containing only overrides.
- Use `Release.name` and `Release.namespace` instead of hard-coded names and namespaces. Leave `namespace` out of objects so `-n` applies.

## Language rules

- Plain TypeScript, synchronous: no `async`/`await`, no npm packages, no Node APIs, no file system or network.
- Imports are URLs (`github.com/<owner>/<repo>@<version>[/sub/path]`, other git hosts work) or relative paths inside the package (`./lib/worker`; `.ct`/`.ts` extensions optional). Relative imports cannot leave the package (`import-outside-package`); allowed file types are `.ts`, `.ct`, `.tsx`, `.js`, `.json`.
- Import tags, not branches. A project loads one version per package: two versions fail with `version-conflict` until `ct lock` selects the highest tag; a branch and a tag never unify.
- Output is deterministic: `Date` is always 1970-01-01T00:00:00Z and `Math.random()` is seeded. Never use them for timestamps or unique names; pass such data in values (`--set image.tag=...`).
- Every object needs a unique kind + namespace + name (`duplicate-resource`).
- Loops, conditionals and helper functions are the way to reuse: `for (const w of Values.workers) worker(w);`, `if (Values.redis?.enabled) { ... }`.

## Packages you publish

A package is a git repository, or a directory of one; tag releases. Declare factories with `defineFactory` and a `z` schema: bad input then becomes an `invalid-input` diagnostic at the **user's** call site, and `ct explain <package> <factory>` lists the options.

```ts
import { defineFactory, configMap, z } from "github.com/cloudticon/k8s@v1.36.2";

export const settings = defineFactory(
  z.object({ name: z.string(), level: z.enum(["debug", "info"]).optional().describe("Log level (default info).") }),
  ({ name, level }) => configMap({ name, data: { LOG_LEVEL: level ?? "info" } }),
);
```

For rules a schema cannot express, throw an error with a code (see [reference.md](reference.md#errors-thrown-by-packages)). Run `ct lock` in every package and in every project that imports packages; commit `ct.lock`.

## Converting from Helm or YAML

1. Move `values.yaml` keys into the values file; declare optional ones as `null`.
2. Replace each Deployment + Service (+ HPA, PDB) with one `app.web`, workers with `app.worker`, Ingress with `expose.*`; use primitives for the rest. On a running release keep `name` and check the pod selector: `app.*` always selects `app: <name>`, and a selector is immutable.
3. Replace `{{ include "x.labels" }}` helpers with a TypeScript function or a shared constant.
4. Run `ct check` and fix diagnostics until it exits 0; compare with `helm template` output if available.

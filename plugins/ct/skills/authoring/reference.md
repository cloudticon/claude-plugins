# ct authoring reference

## Globals

| Global | Value |
| --- | --- |
| `Values` | merged values: project values file, then `-f` files, then `--set`. Reading an undeclared key is `unknown-values-key`. Each script gets its own copy. |
| `Release.name` | first argument of `ct template`/`ct apply`; `--name` for `ct check` (default: directory name) |
| `Release.namespace` | `-n` (empty if not set; `default` in `ct check`) |
| `hashedName(name, data)` | `name` plus a suffix derived from the content (strings only), the same as kustomize's `configMapGenerator` gives. Name a ConfigMap with it so that a changed value rolls the pods; `config()` does this for you. |

Editor types: `ct types .` writes `values.d.ts` (`CtValues`) and `globals.d.ts`.

## Factories: `github.com/cloudticon/k8s-factories@v1.1.0`

The complete list of options is one command away: `ct explain github.com/cloudticon/k8s-factories@v1.1.0 app.web`.

### Every `app.*`

| Option | Type | Notes |
| --- | --- | --- |
| `name`, `image` | string | required; `name` also gives the pod selector `app: <name>` |
| `command`, `args` | string[] | |
| `ports` | port name → number | container ports; the Service exposes the same names |
| `env` | variable → string, number, boolean, `env.*` or `null` (leaves it out) | order is kept, so `$(VAR)` can use earlier ones |
| `envFrom` | list of `config()`, `secret()`, `env.secretRef`, `env.configRef` | |
| `probes` | `{ startup?, readiness?, liveness? }` | from `probe.*`; ports must be names from `ports` |
| `resources` | `"small"`, `"medium"`, `"large"` or `{ requests?, limits? }` | requests/memory limit: 50m 128Mi/256Mi, 250m 256Mi/512Mi, 500m 512Mi/1Gi |
| `volumes` | mount path → `vol.*` | |
| `labels`, `annotations`, `podAnnotations` | string → string | `annotations` go on the workload object |
| `imagePullSecrets` | string[] | |
| `serviceAccount` | string | |
| `securityContext` | `false` | turns the default hardening off |
| `runAsUser`, `fsGroup` | integer | `app.stateful`: `fsGroup` defaults to `runAsUser`, else 1000 |
| `metrics` | `{ port, path? }` | scraped by the platform's `monitoring`; no effect on jobs |
| `patch` | `{ workload?, pod?, container?, service? }` | deep merge; named items (containers, env, ports, volumes) merge by `name`; `null` removes a field |

| Factory | Renders | Own options |
| --- | --- | --- |
| `app.web` | Deployment (rolling, `maxUnavailable: 0`), Service; PDB with `replicas` above 1; HPA + PDB with `scaling` | `replicas` (1) **or** `scaling: { min, max, cpu?, memory? }` in % of the request; `scaling` needs `resources` |
| `app.worker` | Deployment; Service only with `ports` | `replicas` (1), `singleton` (one pod, `Recreate`) |
| `app.job` | Job, `restartPolicy: Never` | `backoffLimit` (6), `activeDeadlineSeconds`, `ttlSecondsAfterFinished` |
| `app.cron` | CronJob | those of `app.job`, `schedule` (required), `timeZone`, `concurrencyPolicy` (`Forbid`) |
| `app.stateful` | StatefulSet, headless Service, one claim per path | `storage`: mount path → `"1Gi"` or `{ size, storageClass?, accessMode? }` (required), `replicas` (1) |

### Helpers

| Helper | Gives |
| --- | --- |
| `config(name, data)` | a ConfigMap with a content hash in its name; use in `envFrom`, or `.key("X")` in `env` |
| `secret(name, { keys?, remote?, template? })` | a reference to a Secret: `envFrom`, or `.key("X")`, checked against `keys`. Renders nothing by default (the Secret exists); a platform's secret source creates what delivers it. `template` needs such a source |
| `env.secret(name, key)`, `env.config(name, key)`, `env.field(path)` | one variable |
| `env.secretRef(name)`, `env.configRef(name)` | a whole Secret or ConfigMap for `envFrom` |
| `probe.http(path, port?)`, `probe.tcp(port?)`, `probe.exec(command)` | probes with sane timings; `port` defaults to `"http"`; `exec` sets no readiness |
| `vol.emptyDir(sizeLimit?)`, `vol.config(name)`, `vol.secret(name)`, `vol.claim(name)` | pod volumes; `vol.claim` mounts an existing PVC |
| `policy.allow(a, { namespace }).to(app, port?)` | NetworkPolicy: only these apps or namespaces reach `app`. Include the Gateway's or Ingress controller's namespace for an exposed app |

### `expose.http` and `expose.ingress`

| Option | Notes |
| --- | --- |
| `name`, `hosts` (string[]) | required |
| `routes` | required; path prefix → app (its first port by name) or `{ app, port }`. No `null` entries: use a conditional spread |
| `gateway` | `expose.http` only: `{ name, namespace?, sectionName? }`; default from `useGateway` or `createPlatform` |
| `className`, `annotations`, `tlsSecret` | `expose.ingress` only |

`expose.http` renders a Gateway API `HTTPRoute`; TLS is the Gateway's. `expose.ingress` renders an `Ingress`.

### `createPlatform`

Makes the cluster-specific choices once and returns `{ app }` with the defaults merged under every app. Call it before `expose` and `secret`. Publish it as a package to share it between projects.

```ts
import { createPlatform, expose, secret } from "github.com/cloudticon/k8s-factories@v1.1.0";
import { externalSecrets, serviceMonitor } from "github.com/cloudticon/k8s-factories@v1.1.0/adapters";

const { app } = createPlatform({
  gateway: { name: "public", namespace: "gateway" },
  secrets: externalSecrets({ store: { name: "vault" } }),
  monitoring: serviceMonitor({ interval: "30s" }),
  defaults: { imagePullSecrets: ["ghcr"], resources: "small" },
});

const db = secret("db", {
  keys: ["username", "password"],
  template: { DATABASE_URL: (k) => `postgres://${k.username}:${k.password}@db:5432/app` },
});

const api = app.web({
  name: "api",
  image: Values.image,
  ports: { http: 3000 },
  env: { DATABASE_URL: db.key("DATABASE_URL") },
  metrics: { port: "http" },
});
expose.http({ name: "api", hosts: [Values.host], routes: { "/": api } });
```

Adapters: `externalSecrets({ store, key?, refreshInterval? })`, `infisical({ authRef, project, environment, path?, refreshInterval? })`, `serviceMonitor({ interval?, labels? })`. Your own secret source or monitoring is an object `{ name, provide(need) }`. In an app, `null` for an option with a platform default removes that default. Without a platform, `useGateway`, `useSecretSource` and `useMonitoring` set the same things one by one.

## Primitives: `github.com/cloudticon/k8s@v1.36.2`

Every factory takes `{ name, namespace?, labels?, annotations?, ...fields }`. Fields go to `spec`, or to the top level for kinds without a spec (`data`, `stringData`, `rules`, `subjects`, `provisioner`...). The call registers the object and returns the manifest.

| Group | Factories (the common ones) |
| --- | --- |
| core/v1 | `configMap`, `endpoints`, `limitRange`, `namespace`, `persistentVolume`, `persistentVolumeClaim`, `pod`, `resourceQuota`, `secret`, `service`, `serviceAccount` |
| apps/v1 | `deployment`, `statefulSet`, `daemonSet`, `replicaSet` |
| batch/v1 | `job`, `cronJob` |
| autoscaling/v2 | `horizontalPodAutoscaler` |
| networking.k8s.io/v1 | `ingress`, `ingressClass`, `networkPolicy` |
| policy/v1 | `podDisruptionBudget` |
| rbac.authorization.k8s.io/v1 | `role`, `roleBinding`, `clusterRole`, `clusterRoleBinding` |
| storage.k8s.io/v1 | `storageClass`, `csiDriver`, `volumeAttributesClass` |

All of them: `ct explain github.com/cloudticon/k8s@v1.36.2`. Fields of a kind: `ct explain Deployment.spec`. Utilities: `resource`, `z`, `defineFactory`, `checkInput`, `toOpenAPI`.

The version is `v1.<Kubernetes minor>.<release of the library>`; pick the minor of your clusters (`v1.36.2`, `v1.37.2`, `v1.38.2`). The tags hold built-in kinds only. Gateway API kinds are in `github.com/cloudticon/crds/gateway-api@v1.7.1+k8s.1`; cert-manager, Istio and other CRDs come from `resource()` or `ct gen crd`.

Cluster-scoped kinds (Namespace, ClusterRole, StorageClass...) never get a namespace. Namespaced objects without one get `-n`.

### Secrets

Never put secret values in code or values files that are committed. Reference Secrets created by the cluster's secret operator (`secret("name", { keys })`, `env.secret("name", "key")`, `secretKeyRef`). `Secret.data` must be base64; `ct render` refuses any Secret with `data`/`stringData` unless the Release allows it, and `ct-controller` always does.

## CRDs: `resource()` and `ct gen crd`

```ts
import { resource, z } from "github.com/cloudticon/k8s@v1.36.2";

const redis = resource("redis.redis.opstreelabs.in/v1beta2", "Redis", {
  spec: { kubernetesConfig: z.object({ image: z.string() }) },
  // topLevel: { ... }   fields next to metadata instead of under spec
  // scope: "Cluster"    cluster-scoped kind (no namespace)
});

redis({ name: "cache", kubernetesConfig: { image: "redis:7.2" } });
```

Options: `spec` (fields under `spec`), `topLevel` (fields at the root), `scope` (`"Namespaced"` default, or `"Cluster"`), `status`. Schemas: `z.string()`, `z.number()` (integers), `z.boolean()`, `z.intOrString()`, `z.enum([...])`, `z.array(x)`, `z.record(x)`, `z.object({...})`, `z.unknown()`, each with `.optional()` and `.describe(text)`.

For more than a few fields generate the module from the CRD and import it:

```bash
ct gen crd ./crds -o resources --import github.com/cloudticon/k8s@v1.36.2
# -> resources/redis-redis-opstreelabs-in/v1beta2.ts, exporting redis(...)
```

A custom resource is checked against the schema its factory registers; without one, or with `spec: {} as any`, only its metadata is checked. A CRD applied in the same run is created first and its custom resources wait until it is served.

## Imports

- `github.com/<owner>/<repo>@<tag>`, with a sub-path `@v2/presets/ha`; a directory of a repository as a package: `github.com/<owner>/<repo>/<dir>@v1.2.1` (git tag `<dir>/v1.2.1`; github.com, gitlab.com and bitbucket.org). Other hosts: `git.example.com/group/repo@v1`.
- One version per package. Different tags of one package are unified by `ct lock` (the highest semver wins); a branch next to a tag is always `version-conflict`.
- Cache: `$CT_CACHE_DIR` or `~/.ct/cache/<host>/<owner>/<repo>@<version>/`; read sources there, never edit them. Downloads stop after 2 min or 256 MiB. Private repos need git https credentials (`gh auth setup-git`).
- `ct lock` pins imports in `ct.lock`; with a `vendor/` directory imports resolve only from it.
- Relative imports stay in the package; `tsconfig.json` and `node_modules` are never read.

## Errors thrown by packages

`defineFactory(schema, fn)` checks the input for you. For anything else, `throw Object.assign(new Error(msg), { code, path?, hint? })` becomes a diagnostic with that code, field path and hint, positioned at the first stack frame outside imported packages (the user's call). Use `invalid-input` for bad factory arguments. A plain `Error` is reported as `runtime`.

```ts
if (!/^[a-z0-9-]+$/.test(opts.name)) {
  throw Object.assign(new Error(`invalid name "${opts.name}"`), {
    code: "invalid-input", path: "name", hint: "use lowercase letters, digits and dashes",
  });
}
```

## Limits

A render stops after 1 minute (`timeout`) or 1 GiB heap growth (`memory-limit`).

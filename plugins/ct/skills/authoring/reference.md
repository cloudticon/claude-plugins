# ct authoring reference

## Globals

| Global | Value |
| --- | --- |
| `Values` | merged values: project values file, then `-f` files, then `--set`. Reading an undeclared key is `unknown-values-key`. Each script gets its own copy. |
| `Release.name` | first argument of `ct template`/`ct apply`; `--name` for `ct check` (default: directory name) |
| `Release.namespace` | `-n` (empty if not set; `default` in `ct check`) |

Editor types: `ct types .` writes `values.d.ts` (`CtValues`) and `globals.d.ts`.

## Primitives: `github.com/cloudticon/k8s@master`

Every factory takes `{ name, namespace?, labels?, annotations?, ...fields }`. Fields go to `spec`, or to the top level for kinds without a spec (`data`, `stringData`, `rules`, `subjects`, `provisioner`...). The call registers the object and returns the manifest.

Exported from the package root:

| Group | Factories |
| --- | --- |
| core/v1 | `configMap`, `endpoints`, `limitRange`, `namespace`, `node`, `persistentVolume`, `persistentVolumeClaim`, `pod`, `replicationController`, `resourceQuota`, `secret`, `service`, `serviceAccount` |
| apps/v1 | `deployment`, `statefulSet`, `daemonSet`, `replicaSet` |
| batch/v1 | `job`, `cronJob` |
| autoscaling/v2 | `horizontalPodAutoscaler` |
| networking.k8s.io/v1 | `ingress`, `ingressClass`, `networkPolicy` |
| policy/v1 | `podDisruptionBudget` |
| rbac.authorization.k8s.io/v1 | `role`, `roleBinding`, `clusterRole`, `clusterRoleBinding` |
| storage.k8s.io/v1 | `storageClass` |
| cert-manager.io/v1 | `certificate`, `certificateRequest`, `issuer`, `clusterIssuer` |
| acme.cert-manager.io/v1 | `challenge`, `order` |
| networking.istio.io/v1 | `virtualService`, `gateway`, `destinationRule`, `serviceEntry`, `sidecar`, `workloadEntry`, `workloadGroup`; plus `envoyFilter` (v1alpha3), `proxyConfig` (v1beta1) |
| security.istio.io/v1 | `authorizationPolicy`, `peerAuthentication`, `requestAuthentication` |

Other kinds (e.g. Istio `telemetry`, `wasmPlugin`) are importable from their file: `github.com/cloudticon/k8s@master/resources/telemetry-istio-io/v1`.

Utilities from the root: `resource`, `z` (schema builder), `toOpenAPI`, `operator`, `Result`.

Cluster-scoped kinds (Namespace, ClusterRole, StorageClass...) never get a namespace. Namespaced objects without one get `-n`.

### Secrets

Never put secret values in code or values files that are committed. Reference Secrets created by the cluster's secret operator (`env.secret("name", "key")`, `secretKeyRef`). `Secret.data` must be base64; `ct render` refuses any Secret with `data`/`stringData` unless the Release allows it.

## `resource()`: CRDs

```ts
import { resource, z } from "github.com/cloudticon/k8s@master";

const redis = resource("redis.redis.opstreelabs.in/v1beta2", "Redis", {
  spec: { kubernetesConfig: z.object({ image: z.string() }) },
  // topLevel: { ... }   fields next to metadata instead of under spec
  // scope: "Cluster"    cluster-scoped kind (no namespace)
});

redis({ name: "cache", kubernetesConfig: { image: "redis:7.2" } });
```

Options: `spec` (fields under `spec`), `topLevel` (fields at the root), `scope` (`"Namespaced"` default, or `"Cluster"`), `shortNames`, `status`. Custom resources get metadata checks only; their schema lives in the CRD. A CRD applied in the same run is created first and its custom resources wait until it is served.

## Factories: `github.com/cloudticon/k8s-factories@master`

Exports: `webApp`, `expose`, `env`, `vol`, `createFactory`, plus helpers (`resolveResources`, `DEFAULT_RESOURCE_PRESETS`, `buildProbes`, `buildHPAMetrics`, `deepMerge`).

### `webApp(config)` → `{ deploy, svc }`

Creates a Deployment and a Service; an HPA when `hpa` is set; PVCs for `vol.pvc()`; routing when `expose` is set.

| Field | Type | Default | Notes |
| --- | --- | --- | --- |
| `name` | string | required | Deployment, Service and label `app: <name>` |
| `image` | string | required | |
| `port` | number | required | container and service port |
| `replicas` | number | 1 | initial count when `hpa` is set |
| `command`, `args` | string[] | | |
| `tty` | boolean | false | |
| `env` | `Record<string, string \| number \| boolean \| EnvSource>` | | `env.secret(name, key)`, `env.configMap(name, key)` |
| `volumes` | `Record<mountPath, string \| VolumeSource>` | | string = existing PVC; `vol.pvc({size, storageClass?, accessMode?})`, `vol.emptyDir({sizeLimit?})`, `vol.configMap(name)`, `vol.secret(name)` |
| `resources` | `"small" \| "medium" \| "large" \| {requests, limits}` | | small 100m/128Mi→250m/256Mi, medium 250m/256Mi→500m/512Mi, large 500m/512Mi→1000m/1Gi |
| `probes` | `string \| ProbesConfig` | | string = liveness + readiness HTTP path; `{path?, port?, liveness?, readiness?, startup?}`, each `{path, port, initialDelaySeconds, periodSeconds, timeoutSeconds, failureThreshold}` or `false` |
| `hpa` | `{min, max, cpu?, memory?}` | | utilisation targets in % |
| `labels` | Record | | added to pod template and Service |
| `annotations` | Record | | Deployment and pod template |
| `imagePullSecrets` | string[] | | |
| `serviceType` | `ClusterIP \| NodePort \| LoadBalancer` | ClusterIP | |
| `expose` | inline expose config | | one route, `routePrefix` default `/` |
| `deploymentOverrides`, `serviceOverrides` | object | | raw fields merged into the payload |

Generated PVC name: `<app>-<sanitized mount path>`.

### `expose(config)`

Destinations: a `webApp()` result or a `service()` result. Falsy entries in `routes` are skipped, so `Values.admin && { prefix: "/admin", destination: admin }` works.

Istio:

| Field | Default | Notes |
| --- | --- | --- |
| `name` | required | |
| `type: "istio"` | required | |
| `host` | required | |
| `gateway` | `"default/default"` | shared gateway when `tls` is not set |
| `tls` | | `{issuer, secretName?, certificateName?, createCertificate?, createGateway?}`: creates a Certificate in `istio-system` and a dedicated Gateway with HTTP→HTTPS redirect |
| `routes` | required | `[{prefix, destination}]` |

Ingress:

| Field | Notes |
| --- | --- |
| `name`, `type: "ingress"`, `host`, `routes` | required |
| `ingressClassName` | optional |
| `tls` | `{secretName}` |
| `annotations` | optional |

### `createFactory(config)` → `{ webApp, expose }`

Wraps both helpers with organisation defaults. Publish the result as a package and import it in projects.

```ts
import { createFactory } from "github.com/cloudticon/k8s-factories@master";

export const { webApp, expose } = createFactory({
  networking: { type: "istio", gateway: "istio-system/default", tls: { issuer: "letsencrypt-prod" } },
  resourcePresets: { small: { requests: { cpu: "50m", memory: "64Mi" }, limits: { cpu: "200m", memory: "128Mi" } } },
  webApp: {
    defaults: { replicas: 2, probes: "/health", resources: "medium" },
    transform: (config) => ({ ...config, labels: { ...config.labels, team: "platform" } }),
  },
  expose: { transform: (config) => config },
});
```

## Imports

- `github.com/<owner>/<repo>@<tag-or-branch>` or with a sub-path `@v2/presets/ha`; other hosts: `git.example.com/group/repo@v1`.
- Cache: `$CT_CACHE_DIR` or `~/.ct/cache/<host>/<owner>/<repo>@<version>/`. Downloads stop after 2 min or 256 MiB. Private repos need git https credentials (`gh auth setup-git`).
- `ct lock` pins imports in `ct.lock`; with a `vendor/` directory imports resolve only from it.
- Relative imports stay in the package; `tsconfig.json` and `node_modules` are never read.

## Errors thrown by packages

`throw Object.assign(new Error(msg), { code, path?, hint? })` becomes a diagnostic with that code, field path and hint, positioned at the first stack frame outside imported packages (the user's call). Use `invalid-input` for bad factory arguments. A plain `Error` is reported as `runtime`.

## Limits

A render stops after 1 minute (`timeout`) or 1 GiB heap growth (`memory-limit`).

# ct examples

Every example below renders and passes `ct check` as written. Run them with `ct check --name <name>` and `ct template <name> . -n <namespace>`.

## 1. One web service with per-environment values

`webApp` with a secret reference, an optional key declared as `null`, and a production override file.

`main.ct`:

```ts
import { webApp, env } from "github.com/cloudticon/k8s-factories@master";

webApp({
  name: Release.name,
  image: Values.image,
  port: 8080,
  replicas: Values.replicas,
  resources: Values.resources,
  probes: "/healthz",
  env: {
    LOG_LEVEL: Values.logLevel ?? "info",
    DB_PASSWORD: env.secret(`${Release.name}-db`, "password"),
  },
});
```

`values.json`:

```json
{
  "image": "ghcr.io/acme/api:1.4.2",
  "replicas": 1,
  "resources": "small",
  "logLevel": null
}
```

`values-prod.yaml` (only the overrides):

```yaml
replicas: 3
resources: medium
logLevel: warn
```

`ct check --name api` validates both variants; `ct template api . -n prod -f values-prod.yaml` renders production: a Service and a Deployment with 3 replicas, `medium` resources, liveness and readiness probes on `/healthz` and `DB_PASSWORD` from the Secret `api-db`.

## 2. Primitives, a local helper and a loop

Workers from a list in values, a PodDisruptionBudget only for workers with more than one replica, and a CronJob that reads a ConfigMap by reference.

`lib/worker.ct`:

```ts
import { deployment } from "github.com/cloudticon/k8s@master";

export interface Worker {
  name: string;
  queue: string;
  replicas: number | null;
}

export function worker(w: Worker) {
  const labels = { app: `${Release.name}-worker-${w.name}` };
  return deployment({
    name: labels.app,
    replicas: w.replicas ?? 1,
    selector: { matchLabels: labels },
    template: {
      metadata: { labels },
      spec: {
        containers: [{ name: "worker", image: Values.image, args: ["--queue", w.queue] }],
      },
    },
  });
}
```

`main.ct`:

```ts
import { configMap, cronJob, podDisruptionBudget } from "github.com/cloudticon/k8s@master";
import { worker } from "./lib/worker";

const config = configMap({
  name: `${Release.name}-config`,
  data: { QUEUE_URL: Values.queueUrl },
});

for (const w of Values.workers) {
  const d = worker(w);
  if ((w.replicas ?? 1) > 1) {
    podDisruptionBudget({
      name: d.metadata.name,
      minAvailable: 1,
      selector: d.spec.selector,
    });
  }
}

cronJob({
  name: `${Release.name}-cleanup`,
  schedule: Values.cleanup.schedule,
  jobTemplate: {
    spec: {
      template: {
        spec: {
          restartPolicy: "OnFailure",
          containers: [{
            name: "cleanup",
            image: Values.image,
            args: ["cleanup"],
            envFrom: [{ configMapRef: { name: config.metadata.name } }],
          }],
        },
      },
    },
  },
});
```

`values.json` (every list entry declares every key):

```json
{
  "image": "ghcr.io/acme/jobs:2.0.0",
  "queueUrl": "amqp://rabbitmq:5672",
  "workers": [
    { "name": "mail", "queue": "mail", "replicas": null },
    { "name": "billing", "queue": "billing", "replicas": 2 }
  ],
  "cleanup": { "schedule": "0 3 * * *" }
}
```

Renders a ConfigMap, two Deployments, one PodDisruptionBudget and a CronJob.

## 3. Several services behind one host (Istio with TLS), one of them optional

Falsy entries in `routes` are skipped, so an optional service is one conditional.

`main.ct`:

```ts
import { webApp, expose } from "github.com/cloudticon/k8s-factories@master";

const api = webApp({ name: "api", image: Values.images.api, port: 8080, probes: "/healthz" });
const web = webApp({ name: "web", image: Values.images.web, port: 3000 });
const admin = Values.admin.enabled
  ? webApp({ name: "admin", image: Values.images.admin, port: 3000 })
  : null;

expose({
  name: Release.name,
  type: "istio",
  host: Values.host,
  tls: { issuer: "letsencrypt-prod" },
  routes: [
    { prefix: "/api", destination: api },
    admin && { prefix: "/admin", destination: admin },
    { prefix: "/", destination: web },
  ],
});
```

`values.json`:

```json
{
  "host": "shop.example.com",
  "images": {
    "api": "ghcr.io/acme/shop-api:3.1.0",
    "web": "ghcr.io/acme/shop-web:3.1.0",
    "admin": "ghcr.io/acme/shop-admin:3.1.0"
  },
  "admin": { "enabled": false }
}
```

Renders two Deployments and Services, a Certificate in `istio-system`, a Gateway and a VirtualService. `--set admin.enabled=true` adds the admin Deployment, Service and route.

## 4. A custom resource, enabled per environment

`main.ct`:

```ts
import { resource, z } from "github.com/cloudticon/k8s@master";

const redis = resource("redis.redis.opstreelabs.in/v1beta2", "Redis", {
  spec: {
    kubernetesConfig: z.object({ image: z.string() }),
    storage: z.object({ size: z.string() }).optional(),
  },
});

if (Values.redis?.enabled) {
  redis({
    name: `${Release.name}-cache`,
    kubernetesConfig: { image: "quay.io/opstree/redis:v7.2" },
    storage: { size: Values.redis.size },
  });
}
```

`values.json` (the optional block is declared as `null`):

```json
{ "redis": null }
```

`values-prod.yaml`:

```yaml
redis:
  enabled: true
  size: 5Gi
```

The base renders nothing; production renders one `Redis` object.

## 5. Platform defaults with `createFactory` and input checks

A platform team's package wraps `webApp` and `expose` with its defaults and exposes one function. Here it is a local directory; publish it as a git repository and import it as `github.com/acme/platform@v1` instead.

`platform/index.ct`:

```ts
import { createFactory } from "github.com/cloudticon/k8s-factories@master";

export const { webApp, expose } = createFactory({
  networking: { type: "ingress", ingressClassName: "nginx" },
  webApp: {
    defaults: { replicas: 2, probes: "/healthz", resources: "medium" },
    transform: (config) => ({ ...config, labels: { ...config.labels, team: "platform" } }),
  },
});

export function service(opts: { name: string; image: string; port: number; host: string }) {
  if (!/^[a-z0-9-]+$/.test(opts.name)) {
    throw Object.assign(new Error(`invalid name "${opts.name}"`), {
      code: "invalid-input",
      path: "name",
      hint: "use lowercase letters, digits and dashes",
    });
  }
  const app = webApp({ name: opts.name, image: opts.image, port: opts.port });
  expose({ name: opts.name, host: opts.host, routes: [{ prefix: "/", destination: app }] });
  return app;
}
```

`main.ct`:

```ts
import { service } from "./platform/index";

service({ name: Values.name, image: Values.image, port: 8080, host: Values.host });
```

`values.json`:

```json
{ "name": "orders", "image": "ghcr.io/acme/orders:1.0.0", "host": "orders.example.com" }
```

Renders a Deployment with 2 replicas and the `team: platform` label, a Service and an nginx Ingress. A bad name fails with a diagnostic instead of a broken manifest:

```
Error: platform/index.ct:13:24: name: invalid name "Orders_1" [invalid-input]
    at service2 (platform/index.ct:13:24)
    at main.ct:3:8
  hint: use lowercase letters, digits and dashes
```

When the factory comes from an imported package, the diagnostic points at the caller's line in `main.ct` instead.

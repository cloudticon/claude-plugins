# ct examples

Every example below renders and passes `ct check` as written. Run them with `ct check --name <name>` and `ct template <name> . -n <namespace>`.

## 1. One web service with per-environment values

`app.web` with a ConfigMap, a secret reference, an optional key declared as `null`, and a production override file.

`main.ct`:

```ts
import { app, config, probe, secret } from "github.com/cloudticon/k8s-factories@v1.1.0";

const settings = config(`${Release.name}-env`, { LOG_LEVEL: Values.logLevel ?? "info" });
const db = secret(`${Release.name}-db`, { keys: ["password"] });

app.web({
  name: Release.name,
  image: Values.image,
  ports: { http: 8080 },
  replicas: Values.replicas,
  resources: Values.resources,
  probes: probe.http("/healthz"),
  envFrom: [settings],
  env: { DB_PASSWORD: db.key("password") },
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

`ct check --name api` validates both variants; `ct template api . -n prod -f values-prod.yaml` renders production: a ConfigMap, a Service, a Deployment with 3 replicas and `medium` resources, and a PodDisruptionBudget (rendered when `replicas` is above 1). `DB_PASSWORD` comes from the Secret `api-db`, which must already exist. The ConfigMap name carries a hash of its content, so a changed log level rolls the pods.

## 2. Primitives, a local helper and a loop

Workers from a list in values, a PodDisruptionBudget only for workers with more than one replica, and a CronJob that reads a ConfigMap by reference.

`lib/worker.ct`:

```ts
import { deployment } from "github.com/cloudticon/k8s@v1.36.2";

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
import { configMap, cronJob, podDisruptionBudget } from "github.com/cloudticon/k8s@v1.36.2";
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

## 3. Several services behind one host (Gateway API), one of them optional

`routes` maps a path prefix to an app; an optional service is one conditional spread. The Gateway belongs to the cluster and terminates TLS.

`main.ct`:

```ts
import { app, expose, policy, probe, useGateway } from "github.com/cloudticon/k8s-factories@v1.1.0";

useGateway({ name: "public", namespace: "gateway" });

const api = app.web({ name: "api", image: Values.images.api, ports: { http: 8080 }, probes: probe.http("/healthz") });
const web = app.web({ name: "web", image: Values.images.web, ports: { http: 3000 } });
const admin = Values.admin.enabled
  ? app.web({ name: "admin", image: Values.images.admin, ports: { http: 3000 } })
  : null;

expose.http({
  name: Release.name,
  hosts: [Values.host],
  routes: {
    "/api": api,
    ...(admin ? { "/admin": admin } : {}),
    "/": web,
  },
});

policy.allow(web, { namespace: "gateway" }).to(api, "http");   // only web and the Gateway reach api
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

Renders two Deployments and Services, an HTTPRoute and a NetworkPolicy. `--set admin.enabled=true` adds the admin Deployment, Service and route. On a cluster without Gateway API drop `useGateway` and use `expose.ingress` with `className` and `tlsSecret`.

## 4. A custom resource, enabled per environment

`main.ct`:

```ts
import { resource, z } from "github.com/cloudticon/k8s@v1.36.2";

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

## 5. Platform defaults with `createPlatform` and input checks

A platform team's package makes the cluster-specific choices once and exposes one checked function. Here it is a local directory; publish it as a git repository and import it as `github.com/acme/platform@v1.0.0` instead.

`platform/index.ct`:

```ts
import { createPlatform, expose, probe } from "github.com/cloudticon/k8s-factories@v1.1.0";
import { defineFactory, z } from "github.com/cloudticon/k8s@v1.36.2";

const { app } = createPlatform({
  gateway: { name: "public", namespace: "gateway" },
  defaults: { imagePullSecrets: ["ghcr"], resources: "small", labels: { team: "platform" } },
});

export const service = defineFactory(
  z.object({
    name: z.string(),
    image: z.string(),
    port: z.number(),
    host: z.string(),
    replicas: z.number().optional().describe("Number of pods (default 2)."),
  }),
  (o) => {
    const web = app.web({
      name: o.name,
      image: o.image,
      ports: { http: o.port },
      replicas: o.replicas ?? 2,
      probes: probe.http("/healthz"),
    });
    expose.http({ name: o.name, hosts: [o.host], routes: { "/": web } });
    return web;
  },
);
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

Renders a Deployment with 2 replicas, a Service (both labelled `team: platform`), a PodDisruptionBudget and an HTTPRoute. A mistyped option (`prot: 8080`) fails instead of rendering a broken manifest (package frames left out):

```
main.ct:3:8: prot: unknown field "prot" [invalid-input]
  hint: did you mean "port"?
```

## 6. Migration, worker, cron job and a database

Every workload of one application from one image.

`main.ct`:

```ts
import { app, config, probe, secret, vol } from "github.com/cloudticon/k8s-factories@v1.1.0";

const common = {
  image: Values.image,
  envFrom: [config("app-env", Values.env)],
  env: { DATABASE_URL: secret("app-db", { keys: ["DATABASE_URL"] }).key("DATABASE_URL") },
};

// A Job cannot change in place: a new image gives it a new name.
app.job({ ...common, name: hashedName("migrate", { image: Values.image }), args: ["migrate"], backoffLimit: 2 });
app.worker({ ...common, name: "worker", args: ["worker"], singleton: true, volumes: { "/tmp": vol.emptyDir("1Gi") } });
app.cron({ ...common, name: "report", args: ["report"], schedule: Values.reportSchedule, timeZone: "Europe/Warsaw" });

app.stateful({
  name: "cache",
  image: "docker.io/valkey/valkey:8-alpine",
  ports: { valkey: 6379 },
  runAsUser: 999,
  storage: { "/data": Values.cacheSize },
  probes: probe.tcp("valkey"),
  patch: { pod: { terminationGracePeriodSeconds: 60 }, workload: { revisionHistoryLimit: 3 } },
});
```

`values.json`:

```json
{
  "image": "ghcr.io/acme/app:5.0.0",
  "env": { "LOG_LEVEL": "info", "PUBLIC_URL": "https://app.example.com" },
  "reportSchedule": "0 6 * * 1",
  "cacheSize": "1Gi"
}
```

Renders a ConfigMap, a Job, a Deployment with the `Recreate` strategy, a CronJob, and a StatefulSet with a volume claim and a headless Service. The Job runs next to the other objects, not before them; apps must tolerate the old schema until it finishes.

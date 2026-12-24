# ct (Cloudticon) in this session

`ct` is a CLI that renders Kubernetes packages written in TypeScript (`main.ct` + a values file), validates every object against the Kubernetes API types, and applies them with server-side apply. No Node.js, npm or tsconfig. Run `ct --help` or `ct <command> --help` for details.

Work loop for any change to a ct package:
1. Edit `main.ct` or a values file (`values.json`/`values.yaml`; `values-<env>.yaml` hold only overrides).
2. `ct check` in the package directory: renders and validates the base and every `values-*` variant, no cluster needed.
3. Each diagnostic has `file:line:column`, a stable `[code]` and a hint. Fix the first one, re-run until exit 0. `--error-format json` gives structured errors.
4. Preview before any cluster change: `ct diff <release> <dir> -n <ns> --context <ctx>`. Apply: `ct apply <release> <dir> -n <ns> --context <ctx>`.

Rules:
- Argument order is release name first, then source: `ct template web . -n prod`.
- Always pass `--context` to `apply`, `diff`, `delete` and `dev`; never rely on the default kubeconfig context. Do not run them unless the user asked for a cluster change.
- Every `Values` key the code reads must be declared in the values file; declare optional keys as `null` and read them with `?.`/`??`.
- Imports are URLs with a tag (`github.com/cloudticon/k8s-factories@v1.1.0`, `github.com/cloudticon/k8s@v1.36.2`) or relative paths inside the package. Do not edit the package cache (`$CT_CACHE_DIR` or `~/.ct/cache/`) or `vendor/`.
- Prefer the factories `app.web|worker|job|cron|stateful`, `expose.http|ingress` and `createPlatform`. See their options with `ct explain github.com/cloudticon/k8s-factories@v1.1.0 app.web`, and fields of a kind with `ct explain Deployment.spec`. An unknown option fails with `invalid-input` and a hint.
- Rendering is deterministic: `Date` is fixed and `Math.random()` is seeded.
- Exit codes: 1 = fix the code/values, or the cluster rejected an object (`forbidden` = check `--context` and RBAC), 2 = wrong ct call (read the usage hint), 3 = cluster unreachable or a request failed as a whole.
- `ct.lock` pins imports and the ct version (`ct lock`); keep it committed. In a GitOps repository, rendered manifests come from `ct render` (never edit `rendered/` or `vendor/` by hand), or `ct-controller` renders a package image built by `ct build` (a `CtRelease`).

Skills with details: `ct:authoring` (writing main.ct), `ct:cli` (commands, diagnostics), `ct:dev` (ct dev), `ct:gitops` (ct lock, ct vendor, ct render, ct build, CtRelease, Flux, Argo CD).

# ct dev reference

## Command

```
ct dev [flags]                      run from the project directory (main.ct + dev.ct)
      --confine-sync                sync only files inside the project directory, also through links
      --context string              kubeconfig context (required when stdin is not a terminal)
      --env-file string             .env file for env() ("" to skip) (default ".env")
      --name string                 release name for labels and inventory (default "dev")
      --create-namespace            create the namespace before apply (default true)
      --delete                      delete the dev release and exit
```

Exit codes: 1 a diagnostic (code, values, or an object the cluster rejected), 2 usage, 3 the cluster is unreachable, `namespace-not-found`, `release-locked` or any failure that is not a diagnostic, an error in `dev.ct` included.

## dev.ct globals

Types (from `ct types . --dev`, `dev.d.ts`):

```ts
interface SyncRule {
  from: string;          // local directory, relative to the project directory
  to: string;            // path in the container (created if missing)
  exclude?: string[];    // glob patterns; excluded paths are never deleted in the container
  polling?: boolean;     // poll instead of file system events
}

interface EnvVar { name: string; value: string; }

interface DevConfig {
  sync?: SyncRule[];
  ports?: (number | [number, number])[];   // 8080, or [local, remote]
  terminal?: string;     // shell command run in an interactive terminal (sh -c); "" = none
  probes?: boolean;      // default false: probes are removed during dev
  replicas?: number;     // override replicas
  env?: EnvVar[];        // add or override container env
  workingDir?: string;   // container workingDir; the terminal also starts there
  image?: string;        // container image
  command?: string[];    // container command
  container?: string;    // container to patch (default: the first)
}

interface DevConfigWithSelector extends DevConfig {
  selector: Record<string, string>;        // pod labels
}

declare function config(opts: { namespace: string; values?: DeepPartial<CtValues> }): void;
declare function dev(name: CtResource, config: DevConfig): void;            // a workload from main.ct
declare function dev(name: string, config: DevConfigWithSelector): void;    // anything, by pod labels
declare function prompt(question: string): string;
declare function env(name: string): string;                                 // "" when unset
declare function env(name: string, defaultValue: string): string;           // also number and boolean, parsed to that type
```

`CtResource` is the union of workload names `main.ct` renders, so the editor completes them.

## Semantics

- `config()` must be called with a non-empty `namespace`. `values` deep-merges over the project values file (objects by key; arrays and scalars replaced).
- `main.ct` is rendered with release name `--name` (default `dev`) and that namespace.
- Each `dev()` call adds a target. Without `selector`, the target name must match exactly one Deployment, StatefulSet, DaemonSet, ReplicaSet or Job in the render, and its `spec.selector.matchLabels` find the pods.
- Workload patches (image, command, workingDir, env, replicas, probe removal) are applied to the rendered objects before apply, so they never touch `main.ct`.
- File sync: the source directory is created in the container even when empty; unreadable files are skipped; excluded directories are never deleted in the container.
- Logs of all targets are streamed with a target prefix; the terminal (if any) runs in the pod the health watcher watches and reconnects after a restart.
- `env()`: values from `--env-file` override the process environment. Typed defaults: `""` means unset; numbers accept integers and floats; booleans accept true/false, 1/0, yes/no, on/off.
- `prompt()` answers are cached per project directory in `~/.ct/prompt_cache/<hash>.json` (mode 0700 directory). Delete the file to be asked again.
- Apply: field manager `ct-<release>`, conflicting fields taken back, objects of other releases never adopted. Namespace created unless `--create-namespace=false`.

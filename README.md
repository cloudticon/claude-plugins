# Cloudticon plugins for Claude Code

A [Claude Code plugin marketplace](https://code.claude.com/docs/en/plugins/create-marketplace) for [ct](https://github.com/cloudticon/ct): Kubernetes packages written in TypeScript instead of Helm charts.

## Install

In Claude Code:

```
/plugin marketplace add cloudticon/claude-plugins
/plugin install ct@cloudticon
```

or from a shell:

```bash
claude plugin marketplace add cloudticon/claude-plugins
claude plugin install ct@cloudticon
```

`/plugin marketplace update cloudticon` pulls new versions.

To install it for everyone working in a repository, add to the repository's `.claude/settings.json`:

```json
{
  "extraKnownMarketplaces": {
    "cloudticon": { "source": { "source": "github", "repo": "cloudticon/claude-plugins" } }
  },
  "enabledPlugins": { "ct@cloudticon": true }
}
```

## The `ct` plugin

| Part | What it does |
| --- | --- |
| SessionStart hook | makes the `ct` CLI available (from `PATH`, or downloads the release into the plugin's data directory and puts it on `PATH`), and gives the agent a short ct primer: the full one in a ct project, one line elsewhere |
| `ct:authoring` | writing `main.ct` and values files: `app.*`, `expose.*`, `createPlatform`, typed primitives, `resource()` for CRDs, imports, packages |
| `ct:cli` | the work loop (`ct check` → fix → `ct diff` → `ct apply`), every command and flag, `ct explain` for kinds and packages, `ct gen`, diagnostics and exit codes, `ct.lock` |
| `ct:dev` | `ct dev` and `dev.ct`: file sync, port forwarding, terminal, per-developer namespaces |
| `ct:gitops` | rendered manifests in Git (`ct lock`, `ct vendor`, Release files, `ct render`, CI verification) or package images (`ct build`, `ct-controller`, `CtRelease`), with Flux or Argo CD |

Skills load automatically when a task matches; you can also call them as `/ct:cli` etc.

### Which ct the hook installs

1. `CT_VERSION` from the environment, if set (e.g. `v0.1.0`);
2. otherwise the version in the project's `ct.lock` (`"ct": "v..."`), so renders that check the lock match;
3. otherwise the latest release.

A `ct` already on `PATH` with the right version is used as is. The download (about 50 MB, from `github.com` and `release-assets.githubusercontent.com`) happens once per version and machine; cloud containers download it at the start of each session unless the environment setup script below installed it. Set `CT_SKIP_INSTALL=1` to never download. The hook never fails a session: if ct cannot be installed, the agent is told why.

## Cloud sessions (claude.ai/code)

Cloud sessions do not add marketplaces that a repository declares, so install ct and the plugin in the **environment**: paste [`setup/cloud-setup.sh`](setup/cloud-setup.sh) into the environment's **Setup script** at [claude.ai/code](https://claude.ai/code), and allow `github.com` and `release-assets.githubusercontent.com` in its network access.

The script installs the `ct` CLI into `/usr/local/bin` (pin it with `CT_VERSION=v0.1.0` at the top of the script) and the `ct` plugin. Where the `claude` CLI cannot install plugins, it copies the skills into `~/.claude/skills/ct-*` and the ct primer into `~/.claude/CLAUDE.md` instead.

## Install the skills by hand

```bash
git clone --depth 1 https://github.com/cloudticon/claude-plugins.git /tmp/claude-plugins
for d in /tmp/claude-plugins/plugins/ct/skills/*/; do
  cp -r "$d" ~/.claude/skills/ct-$(basename "$d")   # or .claude/skills/ in a project
done
```

## Layout

```
.claude-plugin/marketplace.json      # the marketplace: lists the plugins below
plugins/ct/
  .claude-plugin/plugin.json         # plugin manifest (bump "version" on every change)
  hooks/
    hooks.json                       # SessionStart -> session-start.sh
    session-start.sh                 # make ct available, print the primer
    install-ct.sh                    # download a ct release (also used by setup/cloud-setup.sh)
    context.md                       # the ct primer agents get at session start
  skills/
    authoring/  SKILL.md  reference.md  examples.md
    cli/        SKILL.md  reference.md
    dev/        SKILL.md  reference.md
    gitops/     SKILL.md  reference.md
setup/cloud-setup.sh                 # setup script for cloud environments
examples/
  check.py                           # checks that the code in the docs works with ct
  <name>/                            # a ct project with code from the README or a skill
.github/workflows/check.yml          # runs check.py and validates the plugin
```

## Contributing

- Keep skills in step with the ct README and `docs/` in [cloudticon/ct](https://github.com/cloudticon/ct). Commands and flags must exist in `ct --help`. The repository is public: use neutral names (`acme`, `app`, `example.com`).
- Every `ts` block in this README and the skills, and every values file in `authoring/examples.md`, is also in a project in `examples/`. Change both together. For a new block add a project (`examples/<name>/main.ct` with its values files); the block must be in one of its files whole, line by line, but code around it is fine. A project that is wrong on purpose lists the diagnostic codes it must give in `expected-codes`. A block that cannot be rendered goes to `EXCEPTIONS` in `examples/check.py` with the reason.
- Check the examples with `python3 examples/check.py` (`--ct <binary>` for a ct that is not on `PATH`). CI does it with the latest ct release.
- Bump `version` in `plugins/ct/.claude-plugin/plugin.json` with every change; users on a pinned version get updates only when it changes.
- Validate before pushing: `claude plugin validate . --strict` and `claude plugin validate plugins/ct --strict`.

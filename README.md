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

| Skill | Use it for |
| --- | --- |
| `ct:authoring` | writing `main.ct` and values files: `webApp`, `expose`, `createFactory`, typed primitives, `resource()` for CRDs, imports, packages |
| `ct:cli` | the work loop (`ct check` → fix → `ct diff` → `ct apply`), every command and flag, diagnostics and exit codes, `ct.lock` |
| `ct:dev` | `ct dev` and `dev.ct`: file sync, port forwarding, terminal, per-developer namespaces |
| `ct:gitops` | `ct lock`, `ct vendor`, Release files, `ct render`, Flux and Argo CD, CI verification |

Skills load automatically when a task matches; you can also call them as `/ct:cli` etc.

The skills describe ct with `ct lock`, `ct vendor` and `ct render` (the GitOps release). On older ct versions those commands do not exist.

## Install without the plugin system

Cloud sessions are ephemeral; to have the skills in every session of a cloud environment, paste [`setup/install-skills.sh`](setup/install-skills.sh) into the environment's **Setup script** at [claude.ai/code](https://claude.ai/code).

By hand:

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
  skills/
    authoring/  SKILL.md  reference.md  examples.md
    cli/        SKILL.md  reference.md
    dev/        SKILL.md  reference.md
    gitops/     SKILL.md  reference.md
```

## Contributing

- Keep skills in step with the ct README and `docs/` in [cloudticon/ct](https://github.com/cloudticon/ct). Examples in `authoring/examples.md` must pass `ct check`.
- Bump `version` in `plugins/ct/.claude-plugin/plugin.json` with every change; users on a pinned version get updates only when it changes.
- Validate before pushing: `claude plugin validate . --strict`.

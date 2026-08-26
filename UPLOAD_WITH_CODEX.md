# Codex GitHub Publication Boundary

```text
OWNER=XN-PHL
REPOSITORY=XNP-Gensokyo-Trait-System
VISIBILITY=public
DEFAULT_BRANCH=main
REMOTE=xnp-target
FORCE_PUSH=false
```

Publication steps must verify repository identity, fetch the canonical remote, require a clean synchronized base, stage explicit release paths, inspect the staged diff, and use a normal push. Never use `git add .` or force push.

GitHub Release assets are limited to the sanitized source ZIP and its SHA256 sidecar. Do not upload raw R30 evidence, saves, console logs, runtime profiles, third-party assets, credentials, or private absolute paths.

Steam and Workshop publication are separate workflows and are not authorized by this document.
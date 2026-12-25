# Contributing

Thanks for contributing to `scripts`!

## Toolchain

CI runs inside the devcontainer defined in `.devcontainer/devcontainer.json`, which is the single source of truth for pinned tool versions (including the Roc release targeting `basic-cli` 0.28.1 and `shellcheck`).

When bumping a tool version, update `.devcontainer/devcontainer.json` and commit the refreshed `devcontainer-lock.json` alongside it.

## Checks

Run all checks locally before opening a pull request:

```sh
just check
```

This runs everything CI executes:
- `roc check` and `roc test` on every Roc app (including imported shared modules)
- `shellcheck` on all `.sh` files

## Updating `basic-cli`

Use `./roc-upgrade-basic-cli.sh <version>` to update the `basic-cli` URL across app headers and `shared/main.roc` files, then verify everything with `just roc`.

## Pull requests

1. Keep each pull request focused on a single change.
2. Ensure `just check` passes before requesting review.

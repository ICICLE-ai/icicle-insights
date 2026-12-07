# Develop the dashboard

How to run, check and build the SvelteKit dashboard in `web/`, for developers. The explanation is in
[The dashboard](../explanation/the-dashboard.md).

## Before you start

- [Node](https://nodejs.org) 26 and [pnpm](https://pnpm.io) 12.26 (matching CI and Docker).
- The API running on port 8080, from `just run`. See
  [Run Insights locally](../tutorials/run-insights-locally.md).

## Run it

```bash
just web-install   # pnpm install --frozen-lockfile, exactly as pnpm-lock.yaml records
just web           # http://localhost:5174
```

The dev server forwards `/api` and `/openapi.json` to `http://127.0.0.1:8080`. Set `INSIGHTS_API`
to use an API on another local port.

## Check it before a pull request

```bash
just web-check && just web-test && just web-build
```

These run type checks, unit tests and the static build into `web/build`. CI runs the same three.

## Regenerate the API types

After changing a route or a DTO on the server, regenerate the TypeScript types from the running API:

```bash
just run           # in one terminal
just web-types     # in another; writes and formats web/src/lib/api/schema.d.ts
```

`just run` needs a current staging `TAPIS_TOKEN`. A development boot reads the vault keyset and exits
if that read answers 401.

Route order in the OpenAPI document changes between runs, so the file's line diff is noisy. Review
the change by its path and schema names instead.

Screens import types from `#lib/api/types.ts`, which re-exports the generated schema.

## Add a shadcn-svelte component

```bash
cd web
pnpm exec shadcn-svelte add tooltip
```

Components land in `src/lib/components/ui/`. The style settings are in `web/components.json`.

## Add a dependency

```bash
cd web
pnpm add -D some-package
```

Everything the dashboard uses is a dev dependency, because the build output is static. Commit both
`package.json` and `pnpm-lock.yaml`. The Docker build runs `pnpm install --frozen-lockfile` and fails
if the lock file is stale.

If pnpm reports a package awaiting approval, it wants to run something at install time. Decide in
`web/pnpm-workspace.yaml` under `permissions`, and commit that file too.

#icicle-insights# #How-To# #Developer#

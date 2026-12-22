# Documentation site

- Never start the dev server. `cargo xtask check docs` builds the site.
- `docs/docs/` is for people who use Typewriter, `docs/develop/` for people who extend it.
- Use this site's own components, not Starlight's: `<Steps>` from `@components/steps`, and `:::` callouts
  with a variant from `src/components/aside/aside-config.ts`.
- Give every page a `description`. The build does not check it.

# Documentation site

An Astro Starlight site. Check with `cargo xtask check docs`, which runs Biome, the type check and the
production build. Never start the dev server.

- Components live in `src/components/<name>/`, shared modules in `src/lib/` (import as `@lib/*`).
- Everything interactive works by keyboard and has the right ARIA attributes.
- Style with the theme variables and Tailwind's `dark:` variants, so both themes keep working.
- Use `<script is:inline>` only for what must run before the page is interactive.

Read [the content guide](src/content/AGENTS.md) before writing pages or glossary entries.

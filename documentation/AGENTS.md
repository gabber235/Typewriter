# Starlight site

Run `cargo xtask check docs` from the repository root for the frozen install, Biome,
Astro type checks and production build. Never start the dev server.

- Put components in `src/components/<name>/` and shared modules in `src/lib/` (`@lib/*`).
  Follow [content guidance](src/content/AGENTS.md) for pages and glossary entries.
- Use PascalCase for Astro components and follow adjacent TypeScript filenames.
  Order imports by framework, local components, then types.
- Use strict TypeScript, explicit public types and inferred locals. Destructure
  `interface Props` from `Astro.props`. Prefer early returns and explain only non-obvious code.
- Use semantic HTML, keyboard navigation and appropriate ARIA attributes. Reuse theme
  variables and Tailwind `dark:` variants.
- Reserve `<script is:inline>` for hydration-critical code. Use ordinary scripts otherwise.

# Starlight content

Follow the collections in `../content.config.ts`.

- Pages in `docs/` require `title` and `description`. Optional frontmatter includes
  `badge` (new, experimental, deprecated) and `glossary: false` to disable term linking.
- Place user pages under `docs/docs/` and developer pages under `docs/develop/`. Each has
  its own sidebar. Only `index.mdx` and `glossary.mdx` belong at the collection root.
- Glossary entries in `glossary/` require `title` and at least one entry in `aliases`.
  Use `link` for an optional target.
- Use numbered lowercase filenames such as `01-example.md` and `index.md` for group
  landing pages. Prefer relative page links. Pagination is automatic.
- Frontmatter supplies H1. Start at H2 and never skip heading levels. Use inline code for
  symbols, language tags on fenced blocks and numbered lists for sequential steps.
- Use Markdown unless importing components. In MDX, import `{ Steps }` from
  `@components/steps` and wrap a numbered procedure in `<Steps>`.
- Use aside directives with an optional title. See `../components/aside/aside-config.ts`
  for supported variants.

```markdown
:::warning[Custom title]
Callout text.
:::
```

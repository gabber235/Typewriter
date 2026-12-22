# Documentation content

`docs/docs/` is for people who use Typewriter, `docs/develop/` for people who extend it. Each has its own
sidebar. `../content.config.ts` defines the frontmatter.

- Name files `01-example.md` so they sort, and `index.md` for the landing page of a group.
- Give every page a `description`. The build does not check it.
- The title in the frontmatter is the H1, so start at H2 and never skip a level.
- Link pages relatively. Previous and next links are automatic.
- Use Markdown, and MDX only when a page needs a component. Wrap a procedure in `<Steps>` from
  `@components/steps`.
- Give every code block a language.
- Callouts are directives: `:::warning[Custom title]`, closed by `:::`. The variants are in
  `../components/aside/aside-config.ts`.
- The first use of a `glossary/` term on each page is linked, by its `aliases`. Turn that off for one page with
  `glossary: false`.

# Configurations

## What it is

Configurations replace the legacy **snippet system**. A configuration is a full **root resource type** of its own, next to content like books and entries.

- Configurations are **typed**: each has its own configuration data type. Example: a dialogue configuration.
- **Extensions** define configuration types; creators create configurations of those types. Creators never define configuration types.
- Configurations are **not global settings**. They are for an extension's features: shared settings that, for example, all entries of one type use by default and can override individually. A configuration type is an ordinary record type, like other resource types.
- For a value creators want to share across their own content, they use a **definition**, which each use of a reusable book can fill in differently.
- A configuration says **where it applies**: the whole realm, or the books, pages and entries it lists. An entry holds no reference to one.
- A configuration for the whole realm is the default for every use of its type. When there are several, their order decides. Without one, the extension's own defaults apply.
- Related configuration types use **composition, not inheritance**. Example: a spoken dialogue entry uses both the dialogue configuration (text speed) and the spoken dialogue configuration (voice volume). Each type owns its own settings, and both apply.

### Overrides

| Override | Meaning |
| --- | --- |
| Content tree | A configuration applies to the realm, or to the books, pages and entries it lists, and to everything inside them. Every level adds up, so each value comes from the nearest level that sets it |
| Per entry | An entry overrides single values directly |
| Formulas | Configuration values can be formulas, so they can differ per protagonist |

```
spoken dialogue entry
  uses dialogue configuration          text speed = 2
  uses spoken dialogue configuration   voice volume = 80

each configuration type:
  whole realm    every use of the type
  listed places  a book, page or entry, and everything inside
  overrides      values on one entry, formulas
```

## Who it serves

Content creators (consistent settings in one place, overridable where needed), extension developers (declare typed settings for their features).

## Why

Most creators do not think about configurations while writing, so the entry editor keeps them out of the way: one quiet row, opening to a picker per type, then each value with where it comes from.

Snippets were loose text values. Typed, overridable configurations with defaults are better in every way.

## Horizon and maturity

| Item | Horizon | Maturity |
| --- | --- | --- |
| Configurations replace snippets | closed beta | shaped |
| Typed configuration data, default variant | closed beta | shaped |
| Configurations that list where they apply | closed beta | shaped |
| Composition of related types, not inheritance | closed beta | shaped |
| Overrides through content tree, entries, formulas | closed beta | shaped |
| Configuration types defined by extensions | closed beta | shaped |

## Open questions

- None yet.

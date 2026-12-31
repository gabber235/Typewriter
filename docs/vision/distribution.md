# Distribution

## What it is

How Typewriter and extensions are updated and delivered. Everything, first party (extensions, engines, realms) and third party, is published through the [marketplace](marketplace.md).

- **Automatic updates by default.** No owner approval needed; owners can turn it off.
- **The publisher controls the rollout**: slowly (gradual, automatic) or all at once.
- **Feature flags**, also inside extensions. A publisher can sell an extension for free and make parts paid behind a flag.
- **Frequent updates** that do not break existing setups.
- Features that exist only on some Minecraft versions are capabilities (see [engines.md](engines.md)).

### How each part reaches the user

| Part | Where it is released | How it updates |
| --- | --- | --- |
| Host (the Paper plugin and the standalone program, see [topology.md](topology.md)) | Modrinth | The owner installs it once. At start it downloads the latest versions of the parts it needs |
| Realm, engines, extensions | Typewriter's own infrastructure | Downloaded by the hosts |
| Web panel | Hosted by the Typewriter team | Always the latest version, nothing to install |
| Desktop panel | Typewriter's own infrastructure, possibly also package managers such as brew and nix | Updates the files on the user's machine by itself |
| Mobile panel | Not decided | Not decided |

### Every part has its own version

- **Own version and own release pipeline** for each part that is delivered separately. A change in the realm does not
  force anyone to upgrade their desktop app.
- **Different versions run together** as a consequence: the desktop app, the web panel, the backend, the realm and the
  engines of one installation can each be at another version.

### What exists today

- A realm takes extension, engine and realm files from a folder on its host, picks the newest versions that fit the
  host, sends them to its other hosts and goes back when a host does not stay healthy
  ([realm-rollout.md](../design/realm-rollout.md)).
- Missing: a production environment, a place to upload releases, hosts that download from it, real version numbers, a
  release on Modrinth, and any updater for the desktop app.

## Who it serves

Server owners (stable updates), extension developers (safe releases).

## Why

Update often without breaking servers.

## Horizon and maturity

| Item | Horizon | Maturity |
| --- | --- | --- |
| Everything distributed through the marketplace | later | sketch |
| Hosts on Modrinth that download the latest parts at start | later | sketch |
| Own version and release pipeline for each part | later | sketch |
| Hosted web panel that is always up to date | closed beta | shaped |
| Desktop app that updates itself | later | wish |
| Desktop app through package managers (brew, nix and others) | later? | wish |
| Mobile app releases | someday | wish |
| Automatic updates by default, can be turned off | later | shaped |
| Publisher controlled rollouts | later | shaped |
| Feature flags, including inside extensions | later | sketch |
| Frequent updates that do not break setups | later | wish |

## Open questions

- Which parts get their own version? The realm and its engines could share one or each have their own.
- How does a part know which versions of the others it can work with, and how long does an older desktop app keep working?
- Does a host also update itself, or does the owner do that through Modrinth?
- A host starts while the download is unreachable: does it run the versions it already has?
- Are first party parts downloaded from the marketplace itself, or from a separate place on the same infrastructure?
- How do closed beta testers get hosts and updates before this exists?

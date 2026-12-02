# docker-znuny

Automatically built Docker images for **[Znuny](https://www.znuny.org/) 6.5 LTS**
(Debian trixie, Apache + mod_perl, official source tarball with SHA-256 check).

When Znuny publishes a new `6.5.x` release, a GitHub Actions workflow builds and
pushes a new image to GHCR within a day. No manual step needed.

> Not an official Znuny GmbH image. Znuny itself is AGPL-3.0.
> Based on [CygnusNetworks/docker-znuny](https://github.com/CygnusNetworks/docker-znuny)
> (MIT, archived), reduced to the 6.5 LTS line only.

## Images and tags

`ghcr.io/<owner>/<repo>` (owner/repo in lowercase)

| Tag | Meaning |
|-----|---------|
| `6.5.27` (example) | Exact Znuny patch version, never moves |
| `6.5` | Newest 6.5.x we built |
| `latest` | Same as `6.5` |

Every version also gets a GitHub Release (tag = Znuny version).

## How the automation works (`.github/workflows/build.yml`)

| Trigger | Behaviour |
|---------|-----------|
| Daily 06:15 UTC | Finds the newest `rel-6_5_N` tag in [znuny/Znuny](https://github.com/znuny/Znuny), checks that tarball + `.sha256` exist on download.znuny.org, builds only if `ghcr.io/.../<version>` does not exist yet |
| Sunday 03:45 UTC | Rebuilds the newest 6.5.x anyway, to pick up Debian security updates |
| Push to `main` (Dockerfile / container / workflow) | Rebuilds the newest 6.5.x |
| Manual (`workflow_dispatch`) | Optional `version` (e.g. `6.5.26`) and `force` |

## Setup (once)

1. Create a GitHub repository and push this folder to `main`.
2. Repo **Settings → Actions → General → Workflow permissions**: *Read and write permissions*.
3. Run the workflow once manually (**Actions → Build Znuny 6.5 LTS image → Run workflow**).
   The first run creates the GHCR package.
4. Optional: set the package visibility to *public* (GHCR packages are private by default):
   repo page → **Packages** → package → **Package settings → Change visibility**.

**Caveat:** GitHub disables scheduled workflows in *public* repositories after
60 days without repository activity (commits). If the daily check stops, re-enable it
under Actions, or push a trivial commit now and then. Private repositories are not affected.

## Quick start

```bash
cd examples
cp Config.pm.example Config.pm
# edit examples/docker-compose.yml: replace ghcr.io/OWNER/REPO:6.5 with your image
docker compose up -d
```

Open `http://localhost:8080/otrs/installer.pl` for a fresh database, or point
`Config.pm` at an existing Znuny/OTRS database.

On an empty database the container starts only Apache and cron so the installer
can run. **Restart the container once after the installer has finished**
(`docker compose restart znuny`) to start the Znuny daemon and cron jobs.

## Volume design

Application code stays **in the image**, so pulling a new image is a real upgrade.
Mount only local state:

| Path | Required | Purpose |
|------|----------|---------|
| `/opt/otrs/Kernel/Config.pm` | yes | DB credentials and site config |
| `/opt/otrs/Custom` | no | Local code overrides |
| `/opt/otrs/var/article` | only with `ArticleStorageFS` | Article files on disk |

## Environment flags

| Variable | Effect |
|----------|--------|
| `ZNUNY_SKIP_REBUILD=1` | Skip package re-install and `Maint::Config::Rebuild` on start |
| `ZNUNY_SKIP_DAEMON=1` | Do not start the Znuny daemon / cron jobs |

## Upgrading a Znuny 6.5.x installation

Patch releases inside 6.5 only need a new image. Afterwards run the usual
post-update steps (`bin/otrs.Console.pl Admin::Package::UpgradeAll`,
`Maint::Config::Rebuild`, `Maint::Cache::Delete`) as described in the Znuny
update docs.

## Build locally

```bash
docker build --build-arg ZNUNY_VERSION=6.5.27 -t znuny:6.5.27 .
```

## License

MIT for the packaging files (see [LICENSE](LICENSE), original copyright
CygnusNetworks). Znuny is AGPL-3.0.

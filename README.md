# docker-znuny

Automatically built Docker images for **[Znuny](https://www.znuny.org/)**:
**6.5 LTS** and the **7.0, 7.1, 7.2, 7.3 and 7.5** series
(Debian trixie, Apache + mod_perl, official source tarball with SHA-256 check).

When Znuny publishes a new release of one of these series, a GitHub Actions
workflow builds and pushes a new image to GHCR within a day. No manual step needed.

> Not an official Znuny GmbH image. Znuny itself is AGPL-3.0.
> Based on [CygnusNetworks/docker-znuny](https://github.com/CygnusNetworks/docker-znuny)
> (MIT, archived).

## Images and tags

`ghcr.io/<owner>/<repo>` (owner/repo in lowercase)

| Tag | Meaning |
|-----|---------|
| `6.5.27`, `7.5.1`, ... | Exact Znuny version, never moves |
| `6.5`, `7.0`, `7.1`, `7.2`, `7.3`, `7.5` | Newest release we built of that series |
| `latest` | Same as `6.5` (the LTS series) |

Every version also gets a GitHub Release (tag = Znuny version).

### Differences between 6.x and 7.x

The image follows each series' upstream defaults:

| | 6.5 | 7.x |
|---|---|---|
| Install dir | `/opt/otrs` | `/opt/znuny` |
| System user | `otrs` | `znuny` |
| Web URL | `/otrs/index.pl` | `/znuny/index.pl` |
| `Config.pm` mount | `/opt/otrs/Kernel/Config.pm` | `/opt/znuny/Kernel/Config.pm` |

Helper commands work the same in every image:

```bash
docker exec <container> znuny-console Maint::Cache::Delete   # runs bin/{otrs,znuny}.Console.pl as the right user
```

## How the automation works (`.github/workflows/build.yml`)

The series are listed in `SERIES` at the top of the workflow file; `LATEST_SERIES`
picks which one also gets the `latest` tag.

| Trigger | Behaviour |
|---------|-----------|
| Daily 06:15 UTC | Finds the newest `rel-X_Y_N` tag per series in [znuny/Znuny](https://github.com/znuny/Znuny), checks that tarball + `.sha256` exist on download.znuny.org, builds only the versions whose image does not exist yet |
| Sunday 03:45 UTC | Rebuilds the newest release of every series to pick up Debian security updates |
| Push to `main` (Dockerfile / container / workflow) | Rebuilds the newest release of every series |
| Manual (`workflow_dispatch`) | Optional `series` (e.g. `7.3 7.5`), exact `version` (e.g. `7.3.4`) and `force` |

Add or remove a series by editing `SERIES` in the workflow. The first run after
adding one builds its newest release.

## Setup (once)

1. Create a GitHub repository and push this folder to `main`.
2. Repo **Settings → Actions → General → Workflow permissions**: *Read and write permissions*.
3. Run the workflow once manually (**Actions → Build Znuny images → Run workflow**).
   The first run creates the GHCR package.
4. Optional: set the package visibility to *public* (GHCR packages are private by default):
   repo page → **Packages** → package → **Package settings → Change visibility**.

### Optional: also push to Docker Hub

1. On hub.docker.com create an access token (**Account settings → Personal access tokens**, permission *Read & Write*).
2. In the GitHub repo under **Settings → Secrets and variables → Actions → Secrets** add:
   - `DOCKERHUB_USERNAME`: your Docker Hub user name
   - `DOCKERHUB_TOKEN`: the access token
3. Only if the images belong to a Docker Hub organization instead of your user: add the repository
   **variable** `DOCKERHUB_NAMESPACE` (organization name).

Without these secrets only GHCR is used. With them every build is pushed with the same tags to
`docker.io/<namespace>/<repo>` (same repository name as on GitHub, lowercase).
The Docker Hub repository is created automatically on the first push.

Existing GHCR images are skipped by the daily check, so after enabling Docker Hub run the
workflow once manually with **force** (or wait for the Sunday rebuild) to fill Docker Hub.

**Caveat:** GitHub disables scheduled workflows in *public* repositories after
60 days without repository activity (commits). If the daily check stops, re-enable it
under Actions, or push a trivial commit now and then. Private repositories are not affected.

## Quick start

```bash
cd examples
cp Config.pm.example Config.pm
cp .env.example .env     # choose the series: ZNUNY_TAG and ZNUNY_ROOT
docker compose up -d
```

Open `http://localhost:8080/otrs/installer.pl` (6.5) or
`http://localhost:8080/znuny/installer.pl` (7.x) for a fresh database, or point
`Config.pm` at an existing Znuny/OTRS database.

On an empty database the container starts only Apache and cron so the installer
can run. **Restart the container once after the installer has finished**
(`docker compose restart znuny`) to start the Znuny daemon and cron jobs.

### Known issue: Znuny 7.5 and an empty database

With 7.5.1 the web installer does not work on an empty database: the first
request ends in an endless recursion inside Znuny (logging needs the time zone
from SysConfig, which is read from the not yet existing database tables), the
page never loads. 6.5 and 7.0 to 7.3 are not affected. For 7.5, create the
schema from the shipped SQL files **before the first web request**, then restart:

```bash
docker compose exec znuny bash -c 'cd /opt/znuny/scripts/database && for f in schema.mysql.sql initial_insert.mysql.sql schema-post.mysql.sql; do mariadb -h db -uznuny -pznuny znuny < $f; done'
docker compose restart znuny
```

(`db`, `znuny`, `znuny` are host, user and password from the example stack.)
Then open `http://localhost:8080/znuny/index.pl`. Importing an existing
database is not affected.

## Volume design

Application code stays **in the image**, so pulling a new image is a real upgrade.
Mount only local state (`<root>` is `/opt/otrs` on 6.x, `/opt/znuny` on 7.x):

| Path | Required | Purpose |
|------|----------|---------|
| `<root>/Kernel/Config.pm` | yes | DB credentials and site config |
| `<root>/Custom` | no | Local code overrides |
| `<root>/var/article` | only with `ArticleStorageFS` | Article files on disk |

## Environment flags

| Variable | Effect |
|----------|--------|
| `ZNUNY_SKIP_REBUILD=1` | Skip package re-install and `Maint::Config::Rebuild` on start |
| `ZNUNY_SKIP_DAEMON=1` | Do not start the Znuny daemon / cron jobs |

## Upgrading

Patch releases inside a series only need a new image. Afterwards run the usual
post-update steps (`znuny-console Admin::Package::UpgradeAll`,
`Maint::Config::Rebuild`, `Maint::Cache::Delete`) as described in the Znuny
update docs.

**Changing the series (e.g. 6.5 → 7.x) is a real Znuny upgrade**, not just an
image swap: back up the database, follow the official upgrade guide, and note the
changed install dir and URL (table above).

## Build locally

```bash
docker build --build-arg ZNUNY_VERSION=6.5.27 -t znuny:6.5.27 .
docker build --build-arg ZNUNY_VERSION=7.5.1  -t znuny:7.5.1 .
```

## License

MIT for the packaging files (see [LICENSE](LICENSE), original copyright
CygnusNetworks). Znuny is AGPL-3.0.

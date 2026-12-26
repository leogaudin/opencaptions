---
title: "Backups and upgrades"
description: "Back up and restore the OpenCaptions database and storage, and update a running installation safely."
sidebar:
  order: 7
---

# Backups and upgrades

## What to back up

Two things hold your data: the Postgres database (accounts, projects, transcripts, styles) and the object
store (the videos, thumbnails, exports and downloaded fonts). The speech models in `models/` can be
downloaded again, and the queue holds nothing worth keeping.

## Back up and restore

In a clone of the repository, two Make targets do it:

```bash
make backup                       # writes backups/db-<time>.sql and backups/storage-<time>.tar.gz
make restore TS=20261011-143000   # restores that snapshot (asks first, and OVERWRITES what is there)
```

With only the compose file, the same thing is these commands, run in the folder that holds it:

```bash
TS=$(date +%Y%m%d-%H%M%S); mkdir -p backups

# The database
docker compose exec -T postgres pg_dump -U opencaptions opencaptions > backups/db-$TS.sql

# The storage, read through the storage container's own mounts
docker run --rm --volumes-from "$(docker compose ps -aq garage)" -v "$PWD/backups:/backups" alpine \
  sh -c "tar -czf /backups/storage-$TS.tar.gz -C /var/lib/garage ."
```

To restore, stop the storage, put the data back, and start it again:

```bash
docker compose exec -T postgres psql -U opencaptions -d postgres \
  -c 'DROP DATABASE IF EXISTS opencaptions WITH (FORCE);' -c 'CREATE DATABASE opencaptions;'
docker compose exec -T postgres psql -U opencaptions opencaptions < backups/db-$TS.sql

docker compose stop garage
docker run --rm --volumes-from "$(docker compose ps -aq garage)" -v "$PWD/backups:/backups" alpine \
  sh -c "rm -rf /var/lib/garage/* && tar -xzf /backups/storage-$TS.tar.gz -C /var/lib/garage"
docker compose start garage
```

:::caution[Restoring overwrites]
A restore replaces the current database and object storage. Take a backup of the present state first if there is
anything in it you want.
:::

Keep the database dump and the storage archive from the same moment together. If you changed the database
user, replace `opencaptions` in the commands.

## Upgrading

```bash
docker compose pull
docker compose up -d
```

The API brings the database schema up to date by itself when it starts, so there is no migration step to
run, and you should never run one by hand.

Before an upgrade, **make a backup**, and read the release notes on
[GitHub](https://github.com/leogaudin/opencaptions/releases) for anything that changes how the stack is
configured.

To stay on a release, pin it (this is the latest):

```bash
OPENCAPTIONS_VERSION=1.10.0 docker compose up -d
```

Export the variable in your shell to keep it in force. Without it, the compose file runs `latest`, the
newest release.

If an upgrade goes wrong, go back to the previous version the same way, and restore the backup if the
database was changed.

The compose file itself rarely changes between releases, and keeps the settings you added to it, so an
upgrade does not replace it. When a release changes it, the release notes say what to carry over, and
each release has its own `docker-compose.yml` attached.

## Versions

OpenCaptions follows [semantic versioning](https://semver.org). Within a major version (1.x), an
upgrade keeps working with what you have: your projects, styles and database, the settings in your
compose file, the HTTP API under `/api/v1`, and the `opencaptions` command line and MCP tools. A look
may be drawn a little differently from one release to the next, and a preset may be retired (a style
made from it keeps working); a look your projects use is not removed within a major version.

| Image tag | What it is | Security fixes |
|---|---|---|
| `latest` (the default) | The newest release | Yes |
| `X.Y.Z`, `X.Y` | One release, or the newest patch of one minor version | While it is the newest |
| `edge` | The main branch, published on every push, for amd64 only | No |
| `sha-…` | One commit of the main branch | No |

`edge` is what the next release will hold, to try before it ships. It is not covered by the
[security policy](https://github.com/leogaudin/opencaptions/blob/main/SECURITY.md), and on an
Apple-silicon Mac it runs emulated. Going back from it to a release is safe only until the main branch
changes the database: `edge` brings the database up to its own schema when it starts, and an older
release does not know that schema and fails to start. Back up before you try `edge`; to go back, restore
the backup, or stay on `edge` until the next release.

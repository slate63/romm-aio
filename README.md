# RomM all-in-one

The official [RomM](https://github.com/rommapp/romm) image with a MariaDB server
bundled inside, so the whole thing runs as one container. It takes `PUID` and
`PGID` the same way the linuxserver.io images do. A GitHub Actions workflow
rebuilds it whenever RomM publishes a new stable release and pushes it to
`ghcr.io/slate63/romm-aio`.

This is an unofficial repackaging. RomM's maintainers support the two-container
setup, not this one.

## Files

```
Dockerfile                     adds MariaDB and the PUID/PGID entrypoint to rommapp/romm
aio/entrypoint                 fixes folder ownership, then drops to PUID:PGID
aio/mariadb-run                starts the database and creates RomM's database, user and password
aio/mariadb-ready              holds RomM back until the database answers
aio/romm-db                    helper for a SQL prompt or a backup
tests/smoke.sh                 boots the image three ways and checks it works
.github/workflows/build.yml    builds, tests and publishes the image
```

## Run it

```bash
mkdir -p /volume1/docker/romm/{db,resources,redis,assets,config}

docker run \
-d \
--name romm \
-p 8080:8080/tcp \
-e TZ=America/New_York \
-e PUID=1026 \
-e PGID=100 \
-e ROMM_AUTH_SECRET_KEY=PASTE_KEY_HERE \
-v /volume1/roms:/romm/library \
-v /volume1/docker/romm/db:/var/lib/mysql \
-v /volume1/docker/romm/resources:/romm/resources \
-v /volume1/docker/romm/redis:/redis-data \
-v /volume1/docker/romm/assets:/romm/assets \
-v /volume1/docker/romm/config:/romm/config \
--stop-timeout 60 \
--restart=always \
ghcr.io/slate63/romm-aio:latest
```

Generate the key with `openssl rand -hex 32` and keep it; reusing it when you
recreate the container keeps everyone logged in.

If the pull is refused, the package is private: on GitHub go to your profile >
**Packages** > `romm-aio` > **Package settings** and change the visibility to
public, or run `docker login ghcr.io` on the NAS with a personal access token
that has `read:packages`.

## Users and permissions

- The container starts as root, makes `db`, `resources`, `redis`, `assets` and
  `config` belong to `PUID:PGID`, then runs everything (RomM, its cache, the
  web server and MariaDB) as that user.
- Without `PUID`/`PGID` it uses 1000:1000.
- The library folder is never re-owned. It has to be readable by `PUID:PGID`
  already, and writable if you want to upload through the web UI. The log shows
  a warning at start if it is not readable.
- `docker run --user 1026:100` also works instead of `PUID`/`PGID`. In that
  mode the container cannot fix ownership for you, so the folders must already
  belong to that user.

## Database

- No database settings are needed. A random database password is generated on
  first start and kept in the `db` folder. Pass `-e DB_PASSWD=...` to set your
  own.
- MariaDB listens only on 127.0.0.1 inside the container.
- Setting `-e DB_HOST=<some other host>` turns the bundled server off and uses
  that external database instead.
- `--stop-timeout 60` gives the database time to shut down cleanly.

```bash
docker exec -it romm romm-db                 # SQL prompt
docker exec romm romm-db dump > romm.sql     # backup while running
```

Copying the `db` folder is also a valid backup, but only while the container is
stopped.

## Logs and troubleshooting

`docker logs romm` shows every startup step. Lines from this image start with
`[romm-aio]`:

- `[romm-aio][init]` is the entrypoint: the user it will run as and any folder
  ownership it changes.
- `[romm-aio][mariadb]` is the database start, numbered `Step 1/5` to
  `Step 5/5`.
- `[romm-aio][db-wait]` is RomM waiting for the database. It prints a progress
  line every 15 seconds and, if the database never answers, a diagnostics block
  with the running processes and the data folder's contents.

To see only those lines:

```bash
docker logs romm 2>&1 | grep -F "[romm-aio]"
```

Add `-e AIO_DEBUG=1` to the `docker run` command to print every command the
startup scripts execute.

## Updating

```bash
docker pull ghcr.io/slate63/romm-aio:latest
docker stop romm && docker rm romm
# then run the same docker run command again
```

Version tags (for example `:5.5.2`) are published too if you prefer to pin.

## Workflow notes

- It checks for a new release once a day. Use **Actions > Build RomM
  all-in-one > Run workflow** to rebuild on demand or to build a specific
  version.
- GitHub pauses scheduled workflows in a repository that has had no activity
  for 60 days and emails you first. Re-enable it from the Actions tab.
- If a RomM release changes how its services are laid out, the build or the
  smoke test fails and nothing is published, so `:latest` stays on the last
  working version.

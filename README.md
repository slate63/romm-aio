# RomM all-in-one

The official [RomM](https://github.com/rommapp/romm) image with a MariaDB server
bundled inside, so the whole thing runs as one container. A GitHub Actions
workflow rebuilds it whenever RomM publishes a new stable release and pushes it
to `ghcr.io/<your-github-user>/romm-aio`.

This is an unofficial repackaging. RomM's maintainers support the two-container
setup, not this one.

## Files

```
Dockerfile                     adds MariaDB to rommapp/romm
aio/mariadb-run                starts the database server
aio/mariadb-ready              creates RomM's database, user and password
.github/workflows/build.yml    builds, tests and publishes the image
```

## Setup

1. Create a new GitHub repository and push these files to its `main` branch,
   keeping the folder layout above.
2. Open the repository's **Actions** tab. The first build starts on that push
   and takes a few minutes. It only publishes if the image boots and RomM
   answers.
3. On the NAS, pull and run it (replace `YOUR_GITHUB_USER`, lowercase):

```bash
mkdir -p /volume1/dockerssd/romm/{db,resources,redis,assets,config}

docker run \
-d \
--name romm \
-p 8080:8080/tcp \
-e TZ=America/New_York \
-e ROMM_AUTH_SECRET_KEY=PASTE_KEY_HERE \
-v /volume1/roms:/romm/library \
-v /volume1/dockerssd/romm/db:/var/lib/mysql \
-v /volume1/dockerssd/romm/resources:/romm/resources \
-v /volume1/dockerssd/romm/redis:/redis-data \
-v /volume1/dockerssd/romm/assets:/romm/assets \
-v /volume1/dockerssd/romm/config:/romm/config \
--stop-timeout 60 \
--restart=always \
ghcr.io/YOUR_GITHUB_USER/romm-aio:latest
```

Generate the key with `openssl rand -hex 32`.

If the pull is refused, the package is private: on GitHub go to your profile >
**Packages** > `romm-aio` > **Package settings** and change the visibility to
public, or run `docker login ghcr.io` on the NAS with a personal access token
that has `read:packages`.

## How it behaves

- No database settings are needed. A random database password is generated on
  first start and kept in the `db` folder. Pass `-e DB_PASSWD=...` to set your
  own.
- MariaDB listens only on 127.0.0.1 inside the container.
- Setting `-e DB_HOST=<some other host>` turns the bundled server off and uses
  that external database instead.
- Do not pass `--user`. The container must start as root; MariaDB and nginx
  drop privileges themselves.
- `--stop-timeout 60` gives the database time to shut down cleanly.

## Updating

```bash
docker pull ghcr.io/YOUR_GITHUB_USER/romm-aio:latest
docker stop romm && docker rm romm
# then run the same docker run command again
```

Version tags (for example `:5.5.2`) are published too if you prefer to pin.

## Backups

Everything the database needs is in `/volume1/dockerssd/romm/db`. Copy it only
while the container is stopped, or take a dump from the running container:

```bash
docker exec romm mariadb-dump --socket=/run/mysqld/mysqld.sock -uroot romm > romm.sql
```

## Workflow notes

- It checks for a new release once a day. Use **Actions > Build RomM
  all-in-one > Run workflow** to rebuild on demand or to build a specific
  version.
- GitHub pauses scheduled workflows in a repository that has had no activity
  for 60 days and emails you first. Re-enable it from the Actions tab.
- If a RomM release changes how its services are laid out, the build or the
  smoke test fails and nothing is published, so `:latest` stays on the last
  working version.

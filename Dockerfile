# syntax=docker/dockerfile:1
#
# RomM all-in-one: the official RomM image plus a bundled MariaDB server,
# supervised by the s6-overlay that RomM already ships.
#
# Build:  docker build --build-arg ROMM_VERSION=5.5.2 -t romm-aio .

ARG ROMM_IMAGE=rommapp/romm
ARG ROMM_VERSION=latest
FROM ${ROMM_IMAGE}:${ROMM_VERSION}

# The mysql user is created before the package is installed so its UID/GID stay
# the same across rebuilds, which keeps the files in /var/lib/mysql readable.
RUN set -eux; \
    addgroup -S -g 3306 mysql; \
    adduser -S -D -H -u 3306 -G mysql -h /var/lib/mysql -s /sbin/nologin mysql; \
    apk add --no-cache mariadb mariadb-client; \
    apk add --no-cache mariadb-server-utils || true; \
    for bin in mariadbd mariadb-install-db mariadb mariadb-admin; do command -v "${bin}"; done; \
    rm -rf /var/lib/mysql; \
    mkdir -p /var/lib/mysql /run/mysqld; \
    chown mysql:mysql /var/lib/mysql /run/mysqld

COPY --chmod=755 aio/mariadb-run   /etc/s6-overlay/s6-rc.d/aio-mariadb/run
COPY --chmod=755 aio/mariadb-ready /etc/s6-overlay/scripts/aio-mariadb-ready

# Register two services with RomM's supervisor:
#   aio-mariadb        the database server (longrun)
#   aio-mariadb-ready  waits for it, then creates the database and user (oneshot)
# and make RomM's migrations wait for the second one. The two `test` lines make
# the build fail loudly if a future RomM release changes its service layout.
RUN set -eux; \
    s6=/etc/s6-overlay; \
    test -d "${s6}/s6-rc.d/romm-migrations/dependencies.d"; \
    test -d "${s6}/user-bundles.d/user/contents.d"; \
    mkdir -p "${s6}/s6-rc.d/aio-mariadb/dependencies.d" \
             "${s6}/s6-rc.d/aio-mariadb-ready/dependencies.d"; \
    echo longrun > "${s6}/s6-rc.d/aio-mariadb/type"; \
    echo 20000   > "${s6}/s6-rc.d/aio-mariadb/timeout-kill"; \
    touch          "${s6}/s6-rc.d/aio-mariadb/dependencies.d/base"; \
    echo oneshot > "${s6}/s6-rc.d/aio-mariadb-ready/type"; \
    echo "${s6}/scripts/aio-mariadb-ready" > "${s6}/s6-rc.d/aio-mariadb-ready/up"; \
    touch "${s6}/s6-rc.d/aio-mariadb-ready/dependencies.d/aio-mariadb"; \
    touch "${s6}/s6-rc.d/romm-migrations/dependencies.d/aio-mariadb-ready"; \
    touch "${s6}/user-bundles.d/user/contents.d/aio-mariadb" \
          "${s6}/user-bundles.d/user/contents.d/aio-mariadb-ready"

# RomM talks to the bundled server over loopback. DB_PASSWD is generated on
# first start and kept in /var/lib/mysql unless you pass your own.
# Setting DB_HOST to anything other than 127.0.0.1/localhost turns the bundled
# server off and uses that external database instead.
ENV DB_HOST=127.0.0.1 \
    DB_PORT=3306 \
    DB_NAME=romm \
    DB_USER=romm-user \
    ROMM_DB_DRIVER=mariadb \
    S6_SERVICES_GRACETIME=30000

VOLUME ["/var/lib/mysql"]

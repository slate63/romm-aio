# syntax=docker/dockerfile:1
#
# RomM all-in-one: the official RomM image plus a bundled MariaDB server,
# supervised by the s6-overlay that RomM already ships, with linuxserver-style
# PUID/PGID handling.
#
# Build:  docker build --build-arg ROMM_VERSION=5.5.2 -t romm-aio .

ARG ROMM_IMAGE=rommapp/romm
ARG ROMM_VERSION=latest
FROM ${ROMM_IMAGE}:${ROMM_VERSION}

# Shown in the startup log so it is clear which build is running.
ARG ROMM_VERSION
RUN echo "${ROMM_VERSION}" > /romm-aio-version

# The checks after the install make the build fail loudly if a future RomM
# release drops something this image relies on.
RUN set -eux; \
    apk add --no-cache mariadb mariadb-client su-exec; \
    apk add --no-cache mariadb-server-utils || true; \
    for bin in mariadbd mariadb-install-db mariadb mariadb-admin mariadb-dump su-exec; do \
        command -v "${bin}"; \
    done; \
    test -x /docker-entrypoint.sh; \
    id romm; \
    rm -rf /var/lib/mysql /run/mysqld; \
    mkdir -p /var/lib/mysql /run/mysqld; \
    chown romm:romm /var/lib/mysql; \
    chmod 1777 /run/mysqld

COPY --chmod=755 aio/entrypoint    /aio-entrypoint
COPY --chmod=755 aio/mariadb-run   /etc/s6-overlay/s6-rc.d/aio-mariadb/run
COPY --chmod=755 aio/mariadb-ready /etc/s6-overlay/scripts/aio-mariadb-ready
COPY --chmod=755 aio/romm-db       /usr/local/bin/romm-db

# Register two services with RomM's supervisor:
#   aio-mariadb        the database server (longrun)
#   aio-mariadb-ready  waits for it and hands RomM the password (oneshot)
# and make RomM's migrations wait for the second one.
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

# Declaring ENTRYPOINT clears the CMD inherited from the base image, so it is
# repeated here. /aio-entrypoint hands over to RomM's own /docker-entrypoint.sh.
ENTRYPOINT ["/aio-entrypoint"]
CMD ["/init"]

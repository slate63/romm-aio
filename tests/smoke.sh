#!/usr/bin/env bash
# Boots the image three ways and checks that RomM comes up on the bundled
# database each time, running as the expected user:
#
#   1. PUID/PGID, with data folders that start out owned by root
#   2. no settings at all (defaults, Docker-managed volumes)
#   3. docker run --user
#
# Usage: tests/smoke.sh <image>

set -o errexit
set -o nounset
set -o pipefail

IMAGE="${1:?usage: smoke.sh <image>}"
NAME=romm-aio-test
PORT=8080
TEST_UID=1026
TEST_GID=100
WORK="$(mktemp -d)"

fail() {
	echo "::error::$*"
	# Repeated lines (a service restarting in a loop) are collapsed so the
	# start of the log, where the cause usually is, stays visible.
	echo "----- container logs, first 150 distinct lines -----"
	docker logs "${NAME}" 2>&1 |
		sed -E 's/\x1b\[[0-9;]*m//g; s/[0-9]{4}[-\/][0-9]{2}[-\/][0-9]{2} [0-9:]{8}//g; s/[0-9]+#[0-9]+//g' |
		awk '!seen[$0]++' | head -n 150 || true
	echo "----- container logs, last 40 lines -----"
	docker logs "${NAME}" 2>&1 | tail -n 40 || true
	exit 1
}

cleanup() {
	docker rm -f -v "${NAME}" >/dev/null 2>&1 || true
	sudo rm -rf "${WORK}"
}
trap cleanup EXIT

wait_for_romm() {
	local label=$1 tries
	# Up to 10 minutes: a first start runs every database migration.
	for tries in $(seq 1 300); do
		if curl -fs -o /dev/null "http://127.0.0.1:${PORT}/api/heartbeat"; then
			echo "RomM answered after about $((tries * 2))s (${label})"
			return 0
		fi
		if [[ "$(docker inspect -f '{{.State.Running}}' "${NAME}" 2>/dev/null)" != "true" ]]; then
			fail "Container exited (${label})"
		fi
		# Every 20s, show what the container is doing instead of curl errors.
		if ((tries % 10 == 0)); then
			echo "  waiting $((tries * 2))s: $(docker logs --tail 1 "${NAME}" 2>&1 | cut -c1-160)"
		fi
		sleep 2
	done
	fail "RomM did not answer within 10 minutes (${label})"
}

check_tables() {
	local label=$1 tables
	tables="$(docker exec "${NAME}" romm-db -N -B \
		-e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = DATABASE()")" ||
		fail "Could not query the bundled database (${label})"
	echo "Tables in the bundled database: ${tables} (${label})"
	[[ ${tables} -ge 1 ]] || fail "RomM created no tables in the bundled database (${label})"
}

# The UID that PID 1 ends up running as inside the container.
check_uid() {
	local label=$1 want=$2 got
	got="$(docker exec "${NAME}" awk '/^Uid:/ {print $2}' /proc/1/status)"
	echo "Container processes run as UID ${got} (${label})"
	[[ ${got} == "${want}" ]] || fail "Expected UID ${want}, got ${got} (${label})"
}

make_dirs() {
	local owner=$1
	sudo rm -rf "${WORK:?}"/*
	sudo mkdir -p "${WORK}"/{library/roms,db,resources,redis,assets,config}
	sudo chown -R "${owner}" "${WORK}"
	sudo chmod 755 "${WORK}"
}

declare -a MOUNTS=(
	-v "${WORK}/library:/romm/library"
	-v "${WORK}/db:/var/lib/mysql"
	-v "${WORK}/resources:/romm/resources"
	-v "${WORK}/redis:/redis-data"
	-v "${WORK}/assets:/romm/assets"
	-v "${WORK}/config:/romm/config"
)

run() {
	docker rm -f -v "${NAME}" >/dev/null 2>&1 || true
	docker run -d --name "${NAME}" -p "${PORT}:8080" \
		-e ROMM_AUTH_SECRET_KEY="$(openssl rand -hex 32)" \
		"$@" "${IMAGE}" >/dev/null
}

echo "::group::1. PUID/PGID with root-owned folders"
make_dirs root:root
run -e PUID="${TEST_UID}" -e PGID="${TEST_GID}" "${MOUNTS[@]}"
wait_for_romm "PUID/PGID"
check_uid "PUID/PGID" "${TEST_UID}"
check_tables "PUID/PGID"
owner="$(sudo stat -c '%u:%g' "${WORK}/db/mysql")"
[[ ${owner} == "${TEST_UID}:${TEST_GID}" ]] ||
	fail "Database files are owned by ${owner}, expected ${TEST_UID}:${TEST_GID}"
# A second start proves the existing data directory is picked up again.
docker restart -t 60 "${NAME}" >/dev/null
sleep 5
wait_for_romm "PUID/PGID, after restart"
check_tables "PUID/PGID, after restart"
# Pretend the data came from an older MariaDB series so the system table
# upgrade path runs, and prove the container still comes up afterwards.
echo "10.11" | sudo tee "${WORK}/db/.romm-aio-mariadb-series" >/dev/null
sudo chown "${TEST_UID}:${TEST_GID}" "${WORK}/db/.romm-aio-mariadb-series"
docker restart -t 60 "${NAME}" >/dev/null
sleep 5
wait_for_romm "PUID/PGID, after forced upgrade"
check_tables "PUID/PGID, after forced upgrade"
docker logs "${NAME}" 2>&1 | grep -F "[romm-aio][mariadb" | tail -n 8 || true
echo "::endgroup::"

echo "::group::2. Defaults"
run
wait_for_romm "defaults"
check_uid "defaults" 1000
check_tables "defaults"
echo "::endgroup::"

echo "::group::3. docker run --user"
make_dirs "${TEST_UID}:${TEST_GID}"
run --user "${TEST_UID}:${TEST_GID}" "${MOUNTS[@]}"
wait_for_romm "--user"
check_uid "--user" "${TEST_UID}"
check_tables "--user"
echo "::endgroup::"

echo "All smoke tests passed"

#!/bin/bash
# Znuny container entrypoint (6.x and 7.x).
#
# Series-specific values (root dir, user, script prefix, URL) come from
# /etc/znuny-image.env, written at image build time.
#
# Expects Kernel/Config.pm to be bind-mounted with valid DB credentials.
# Environment flags:
#   ZNUNY_SKIP_REBUILD=1   skip Maint::Config::Rebuild (e.g. before running a
#                          migration script)
#   ZNUNY_SKIP_DAEMON=1    do not start the Znuny daemon / cron jobs
set -e

# shellcheck disable=SC1091
. /etc/znuny-image.env
cd "$ZNUNY_ROOT"

# Run a command as the Znuny user inside the Znuny root.
as_znuny() { runuser -u "$ZNUNY_USER" -- "$@"; }

# If a command is given (e.g. docker run ... bash), run it directly instead of
# booting the full stack.
if [ $# -gt 0 ]; then
    exec "$@"
fi

if ! grep -q 'DatabaseHost' Kernel/Config.pm; then
    echo "WARNING: Kernel/Config.pm looks like a placeholder - did you forget to mount it?" >&2
fi

/usr/local/bin/znuny-setpermissions

echo "Waiting for database..."
DB_EMPTY=0
for i in $(seq 1 60); do
    # znuny-dbcheck: 0 = ready, 3 = reachable but empty (fresh database), else not reachable.
    # An empty database is fine: we still must start Apache so the web installer
    # can create the schema.
    CHECK_OUT=$(/usr/local/bin/znuny-dbcheck 2>&1) && CHECK_RC=0 || CHECK_RC=$?
    if [ "$CHECK_RC" = "0" ]; then
        echo "Database is up."
        break
    fi
    if [ "$CHECK_RC" = "3" ]; then
        echo "Database is reachable but empty - start the web installer (/${ZNUNY_URL}/installer.pl)."
        echo "Restart this container after the installer has finished to start the daemon and cron jobs."
        DB_EMPTY=1
        break
    fi
    if [ "$i" = "60" ]; then
        echo "ERROR: database not reachable after 300s" >&2
        echo "$CHECK_OUT" | tail -n 5 >&2
        exit 1
    fi
    sleep 5
done

if [ "$DB_EMPTY" = "1" ]; then
    # Nothing to rebuild and no daemon to run until the installer has created the schema.
    exec /usr/bin/supervisord -n -c /etc/supervisor/supervisord.conf
fi

if [ "${ZNUNY_SKIP_REBUILD}" != "1" ]; then
    # OPM package files live in the container layer and are lost on container
    # recreate; the DB (package_repository) still has them - restore the files.
    /usr/local/bin/znuny-console Admin::Package::ReinstallAll || true
    /usr/local/bin/znuny-console Maint::Config::Rebuild || true
    /usr/local/bin/znuny-console Maint::Cache::Delete || true
fi

if [ "${ZNUNY_SKIP_DAEMON}" != "1" ]; then
    # Install cron jobs (includes the daemon watchdog) and start the daemon.
    as_znuny sh -c 'cd var/cron && for f in *.dist; do cp -n "$f" "${f%.dist}"; done'
    as_znuny bin/Cron.sh start || true
    as_znuny "bin/${ZNUNY_CMD}.Daemon.pl" start || true
fi

exec /usr/bin/supervisord -n -c /etc/supervisor/supervisord.conf

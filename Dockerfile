# Znuny (6.5 LTS and 7.x) on Debian, built from the vanilla upstream tarball.
#
# Build:
#   docker build --build-arg ZNUNY_VERSION=6.5.27 -t znuny:6.5.27 .
#   docker build --build-arg ZNUNY_VERSION=7.5.1  -t znuny:7.5.1 .
#
# Layout follows the upstream default of each series:
#   6.x: /opt/otrs,   user otrs,   URL /otrs/,   scripts bin/otrs.*.pl
#   7.x: /opt/znuny,  user znuny,  URL /znuny/,  scripts bin/znuny.*.pl
# These values are written to /etc/znuny-image.env at build time and used by
# the entrypoint and the helper scripts (znuny-console, znuny-setpermissions,
# znuny-healthcheck), so everything else is series-agnostic.
#
# Volume design: the application stays inside the image. Only Kernel/Config.pm,
# optional Custom/ code and article storage are mounted at runtime, so an image
# update is a real code update.

FROM debian:trixie-slim

ARG ZNUNY_VERSION
ENV ZNUNY_VERSION=${ZNUNY_VERSION}
ENV LANG=C.UTF-8

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    apache2 \
    libapache2-mod-perl2 \
    libapache2-reload-perl \
    supervisor \
    cron \
    curl \
    ca-certificates \
    procps \
    mariadb-client \
    libarchive-zip-perl \
    libauthen-ntlm-perl \
    libauthen-sasl-perl \
    libcrypt-eksblowfish-perl \
    libdata-uuid-perl \
    libhash-merge-perl \
    libical-parser-perl \
    libcss-minifier-xs-perl \
    libjavascript-minifier-xs-perl \
    libdatetime-perl \
    libdatetime-timezone-perl \
    libdbi-perl \
    libdbd-mysql-perl \
    libencode-hanextra-perl \
    libgd-graph-perl \
    libgd-text-perl \
    libio-socket-ssl-perl \
    libjson-xs-perl \
    libmail-imapclient-perl \
    libmoo-perl \
    libnamespace-clean-perl \
    libnet-dns-perl \
    libnet-ldap-perl \
    libtemplate-perl \
    libtext-csv-xs-perl \
    libtimedate-perl \
    libxml-libxml-perl \
    libxml-libxslt-perl \
    libxml-parser-perl \
    libyaml-libyaml-perl \
    libspreadsheet-xlsx-perl \
    && rm -rf /var/lib/apt/lists/*

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Series-specific layout (see header). Everything below sources this file.
RUN set -eu; \
    test -n "${ZNUNY_VERSION}"; \
    major="${ZNUNY_VERSION%%.*}"; \
    if [ "${major}" -ge 7 ]; then name=znuny; else name=otrs; fi; \
    printf 'ZNUNY_ROOT=/opt/%s\nZNUNY_USER=%s\nZNUNY_CMD=%s\nZNUNY_URL=%s\n' \
        "${name}" "${name}" "${name}" "${name}" > /etc/znuny-image.env; \
    . /etc/znuny-image.env; \
    useradd -d "${ZNUNY_ROOT}" -c 'Znuny user' -s /bin/bash -G www-data "${ZNUNY_USER}"

# Official tarball + checksum from download.znuny.org.
# Keep the upstream filename so sha256sum -c matches the published .sha256 file.
RUN set -eu; \
    . /etc/znuny-image.env; \
    cd /tmp; \
    curl -fsSL "https://download.znuny.org/releases/znuny-${ZNUNY_VERSION}.tar.gz" \
      -o "znuny-${ZNUNY_VERSION}.tar.gz"; \
    curl -fsSL "https://download.znuny.org/releases/znuny-${ZNUNY_VERSION}.tar.gz.sha256" \
      -o "znuny-${ZNUNY_VERSION}.tar.gz.sha256"; \
    sha256sum -c "znuny-${ZNUNY_VERSION}.tar.gz.sha256"; \
    tar -xzf "znuny-${ZNUNY_VERSION}.tar.gz" -C /opt; \
    mv "/opt/znuny-${ZNUNY_VERSION}" "${ZNUNY_ROOT}"; \
    rm -f "znuny-${ZNUNY_VERSION}.tar.gz" "znuny-${ZNUNY_VERSION}.tar.gz.sha256"

COPY container/znuny-console container/znuny-setpermissions container/znuny-healthcheck container/znuny-dbcheck /usr/local/bin/
RUN chmod 755 /usr/local/bin/znuny-console /usr/local/bin/znuny-setpermissions \
        /usr/local/bin/znuny-healthcheck /usr/local/bin/znuny-dbcheck

# Placeholder config; bind-mount a real Kernel/Config.pm at runtime.
RUN . /etc/znuny-image.env \
    && cp "${ZNUNY_ROOT}/Kernel/Config.pm.dist" "${ZNUNY_ROOT}/Kernel/Config.pm"

# Fail the build if a required Perl module is missing or core modules do not compile.
RUN . /etc/znuny-image.env \
    && cd "${ZNUNY_ROOT}" \
    && "bin/${ZNUNY_CMD}.CheckModules.pl" | tee /tmp/checkmodules.out \
    && ! { grep 'Not installed!' /tmp/checkmodules.out | grep -v '(optional' | grep -q .; } \
    && rm /tmp/checkmodules.out \
    && perl -I. -I Kernel/cpan-lib -cw Kernel/System/Queue.pm \
    && perl -I. -I Kernel/cpan-lib -cw Kernel/System/TemplateGenerator.pm \
    && perl -I. -I Kernel/cpan-lib -cw "bin/${ZNUNY_CMD}.Console.pl"

# Apache: mod_perl needs the prefork MPM; Znuny ships its own include config.
RUN . /etc/znuny-image.env \
    && a2dismod -q mpm_event \
    && a2enmod -q mpm_prefork headers \
    && ln -s "${ZNUNY_ROOT}/scripts/apache2-httpd.include.conf" /etc/apache2/conf-enabled/zzz_znuny.conf \
    && echo 'ServerName localhost' > /etc/apache2/conf-enabled/servername.conf \
    && rm -f /etc/apache2/sites-enabled/000-default.conf \
    && ln -sf /dev/stdout /var/log/apache2/access.log \
    && ln -sf /dev/stderr /var/log/apache2/error.log

# Pass REMOTE_USER from a reverse proxy (X-Forwarded-User) for
# Kernel::System::Auth::HTTPBasicAuth / SSO setups.
RUN printf 'SetEnvIf X-Forwarded-User "(.*)" REMOTE_USER=$1\n' > /etc/apache2/conf-enabled/auth-forward.conf

RUN /usr/local/bin/znuny-setpermissions

COPY container/supervisord.conf /etc/supervisor/conf.d/znuny.conf
COPY container/entrypoint.sh /entrypoint.sh
RUN chmod 755 /entrypoint.sh

EXPOSE 80

HEALTHCHECK --interval=1m --timeout=10s --retries=3 --start-period=2m \
    CMD ["/usr/local/bin/znuny-healthcheck"]

ENTRYPOINT ["/entrypoint.sh"]

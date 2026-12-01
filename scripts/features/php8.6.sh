#!/usr/bin/env bash

if [ -f ~/.homestead-features/wsl_user_name ]; then
    WSL_USER_NAME="$(cat ~/.homestead-features/wsl_user_name)"
    WSL_USER_GROUP="$(cat ~/.homestead-features/wsl_user_group)"
else
    WSL_USER_NAME=vagrant
    WSL_USER_GROUP=vagrant
fi

export DEBIAN_FRONTEND=noninteractive

SERVICE_STATUS=$(systemctl is-enabled php8.6-fpm.service)

if [ "$SERVICE_STATUS" == "disabled" ];
then
  systemctl enable php8.6-fpm
  service php8.6-fpm restart
fi

if [ -f /home/$WSL_USER_NAME/.homestead-features/php86 ]
then
    echo "PHP 8.6 already installed."
    exit 0
fi

touch /home/$WSL_USER_NAME/.homestead-features/php86
chown -Rf $WSL_USER_NAME:$WSL_USER_GROUP /home/$WSL_USER_NAME/.homestead-features

# PHP 8.6
apt-get install -y --allow-change-held-packages \
php8.6 php8.6-bcmath php8.6-bz2 php8.6-cgi php8.6-cli php8.6-common php8.6-curl php8.6-dba php8.6-dev \
php8.6-enchant php8.6-fpm php8.6-gd php8.6-gmp php8.6-interbase php8.6-intl php8.6-ldap \
php8.6-mbstring php8.6-mysql php8.6-odbc php8.6-pgsql php8.6-phpdbg php8.6-readline \
php8.6-snmp php8.6-soap php8.6-sqlite3 php8.6-sybase php8.6-tidy php8.6-xml php8.6-xsl php8.6-zip

PIE_VERSION=1.5.5
PIE_SHA256=2ca0dff6868f1b53c095625674deef38ac698588e0a25e4321cd834a5b7553bc
apt-get install -y autoconf automake libtool m4 pkg-config unzip php-pear \
libmagickwand-dev libmemcached-dev zlib1g-dev
if [ ! -x /usr/local/bin/pie ]; then
    if curl -fsSL --retry 5 --retry-all-errors -o /usr/local/bin/pie \
        "https://github.com/php/pie/releases/download/${PIE_VERSION}/pie.phar" \
        && echo "${PIE_SHA256}  /usr/local/bin/pie" | sha256sum -c -; then
        chmod 755 /usr/local/bin/pie
    else
        rm -f /usr/local/bin/pie
        echo "WARNING: could not download and verify PIE ${PIE_VERSION}; falling back to pecl"
    fi
fi

pecl channel-update pecl.php.net || true

# php_ext_enable PHPVER EXT [zend]: register a self-built extension the way
# Sury's packages do, so phpenmod/phpdismod treat it the same.
php_ext_enable() {
    local directive=extension
    [ "${3:-}" = "zend" ] && directive=zend_extension
    printf '; priority=20\n%s=%s.so\n' "$directive" "$2" > "/etc/php/$1/mods-available/$2.ini"
    phpenmod -v "$1" -s ALL "$2"
}

# php_ext PHPVER EXT PIE_PACKAGE PECL_PACKAGE [zend]   ("-" = no package there)
php_ext() {
    if apt-cache show "php$1-$2" >/dev/null 2>&1; then
        apt-get install -y --allow-change-held-packages "php$1-$2" && return 0
    fi
    if [ "$3" != "-" ] && [ -x /usr/local/bin/pie ] \
        && php8.6 /usr/local/bin/pie install --no-interaction --skip-enable-extension \
            --with-php-config="/usr/bin/php-config$1" "$3"; then
        php_ext_enable "$1" "$2" "${5:-}"
        echo "INFO: php$1 $2 built with PIE ($3)"
        return 0
    fi
    if [ "$4" != "-" ] && printf '\n\n\n\n\n\n\n\n' | pecl -d "php_suffix=$1" install -f "$4"; then
        pecl uninstall -r "$2" >/dev/null 2>&1 || true   # drop pecl's registry entry, keep the .so
        php_ext_enable "$1" "$2" "${5:-}"
        echo "INFO: php$1 $2 built with pecl ($4)"
        return 0
    fi
    echo "WARNING: php$1 $2 is not packaged and did not build with PIE or pecl; skipping"
    return 0
}

php_ext 8.6 xdebug    "xdebug/xdebug:3.6.0alpha1" xdebug zend
php_ext 8.6 redis     "phpredis/phpredis:dev-develop#a6ce1e60b3e81ce3b25174aa5aaefd5590dc64fd" redis
php_ext 8.6 imagick   "imagick/imagick:dev-master#55ed2e9fda264395636a2e27e51f31673f5566ab" imagick
php_ext 8.6 memcached "php-memcached/php-memcached:dev-master#0b52d3657140750fa0eddd20cdbfc6edc8fbdadd" memcached
php_ext 8.6 imap      - imap
php_ext 8.6 pspell    - pspell
php_ext 8.6 xmlrpc    - xmlrpc-beta
rm -rf "${HOME:-/root}/.config/pie" /tmp/pie_* /tmp/pear

# Configure php.ini for CLI
sed -i "s/error_reporting = .*/error_reporting = E_ALL/" /etc/php/8.6/cli/php.ini
sed -i "s/display_errors = .*/display_errors = On/" /etc/php/8.6/cli/php.ini
sed -i "s/memory_limit = .*/memory_limit = 512M/" /etc/php/8.6/cli/php.ini
sed -i "s/;date.timezone.*/date.timezone = UTC/" /etc/php/8.6/cli/php.ini

# Configure Xdebug (only if the extension was available to install)
if [ -f /etc/php/8.6/mods-available/xdebug.ini ]; then
    echo "xdebug.mode = debug" >> /etc/php/8.6/mods-available/xdebug.ini
    echo "xdebug.discover_client_host = true" >> /etc/php/8.6/mods-available/xdebug.ini
    echo "xdebug.client_port = 9003" >> /etc/php/8.6/mods-available/xdebug.ini
    echo "xdebug.max_nesting_level = 512" >> /etc/php/8.6/mods-available/xdebug.ini
fi
echo "opcache.revalidate_freq = 0" >> /etc/php/8.6/mods-available/opcache.ini

# Configure php.ini for FPM
sed -i "s/error_reporting = .*/error_reporting = E_ALL/" /etc/php/8.6/fpm/php.ini
sed -i "s/display_errors = .*/display_errors = On/" /etc/php/8.6/fpm/php.ini
sed -i "s/;cgi.fix_pathinfo=1/cgi.fix_pathinfo=0/" /etc/php/8.6/fpm/php.ini
sed -i "s/memory_limit = .*/memory_limit = 512M/" /etc/php/8.6/fpm/php.ini
sed -i "s/upload_max_filesize = .*/upload_max_filesize = 100M/" /etc/php/8.6/fpm/php.ini
sed -i "s/post_max_size = .*/post_max_size = 100M/" /etc/php/8.6/fpm/php.ini
sed -i "s/;date.timezone.*/date.timezone = UTC/" /etc/php/8.6/fpm/php.ini

printf "[openssl]\n" | tee -a /etc/php/8.6/fpm/php.ini
printf "openssl.cainfo = /etc/ssl/certs/ca-certificates.crt\n" | tee -a /etc/php/8.6/fpm/php.ini
printf "[curl]\n" | tee -a /etc/php/8.6/fpm/php.ini
printf "curl.cainfo = /etc/ssl/certs/ca-certificates.crt\n" | tee -a /etc/php/8.6/fpm/php.ini

# Configure FPM
sed -i "s/user = www-data/user = vagrant/" /etc/php/8.6/fpm/pool.d/www.conf
sed -i "s/group = www-data/group = vagrant/" /etc/php/8.6/fpm/pool.d/www.conf
sed -i "s/listen\.owner.*/listen.owner = vagrant/" /etc/php/8.6/fpm/pool.d/www.conf
sed -i "s/listen\.group.*/listen.group = vagrant/" /etc/php/8.6/fpm/pool.d/www.conf
sed -i "s/;listen\.mode.*/listen.mode = 0666/" /etc/php/8.6/fpm/pool.d/www.conf

touch /home/vagrant/.homestead-features/php86

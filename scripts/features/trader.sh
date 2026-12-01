#!/usr/bin/env bash

if [ -f ~/.homestead-features/wsl_user_name ]; then
    WSL_USER_NAME="$(cat ~/.homestead-features/wsl_user_name)"
    WSL_USER_GROUP="$(cat ~/.homestead-features/wsl_user_group)"
else
    WSL_USER_NAME=vagrant
    WSL_USER_GROUP=vagrant
fi

export DEBIAN_FRONTEND=noninteractive

if [ -f /home/$WSL_USER_NAME/.homestead-features/trader ]
then
    echo "Trader PHP extension already installed."
    exit 0
fi

touch /home/$WSL_USER_NAME/.homestead-features/trader
chown -Rf $WSL_USER_NAME:$WSL_USER_GROUP /home/$WSL_USER_NAME/.homestead-features

# Trader has no PIE package (https://packagist.org/extensions) and Sury does not
# package it, so build it with pecl, once per installed PHP (7.4+), against
# that version's own php-config. A .so only loads in the PHP ABI it was built for.
apt-get install -y php-pear autoconf automake libtool m4 pkg-config
pecl channel-update pecl.php.net

for config in /usr/bin/php-config[0-9]*; do
    version="${config#/usr/bin/php-config}"
    case "$version" in 5.*|7.[0-3]) continue ;; esac
    [ -d "/etc/php/$version/mods-available" ] || continue

    # pecl refuses to rebuild an extension that is already loaded, so on a
    # re-provision reuse the existing build.
    if [ -f "$("$config" --extension-dir)/trader.so" ] \
        || { printf '\n' | pecl -d "php_suffix=$version" install -f trader \
             && { pecl uninstall -r trader >/dev/null 2>&1 || true; }; }; then
        printf '; priority=20\nextension=trader.so\n' > "/etc/php/$version/mods-available/trader.ini"
        phpenmod -v "$version" -s ALL trader
        # Features run after FPM has started, so reload it to pick trader up.
        if systemctl is-active --quiet "php$version-fpm"; then
            systemctl restart "php$version-fpm"
        fi
        echo "INFO: php$version trader installed"
    else
        echo "WARNING: trader did not build for php$version; skipping"
    fi
done

rm -rf /tmp/pear

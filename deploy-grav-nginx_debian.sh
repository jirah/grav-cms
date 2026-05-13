#!/usr/bin/env bash

set -euo pipefail

SITE_NAME="${1:-grav}"
WEB_ROOT="${2:-/var/www/${SITE_NAME}}"
PRIMARY_SERVER_NAME="${3:-$(hostname -s 2>/dev/null || echo grav)}"

GRAV_ZIP_URL="https://getgrav.org/download/core/grav-admin/latest"
NGINX_SITE_AVAILABLE="/etc/nginx/sites-available/${SITE_NAME}"
NGINX_SITE_ENABLED="/etc/nginx/sites-enabled/${SITE_NAME}"

echo "================================================="
echo " Grav CMS + Admin deployment for Debian + Nginx"
echo "================================================="
echo "Site name:           ${SITE_NAME}"
echo "Web root:            ${WEB_ROOT}"
echo "Primary server name: ${PRIMARY_SERVER_NAME}"
echo

if [[ "${EUID}" -ne 0 ]]; then
  echo "ERROR: Run this script as root or with sudo."
  exit 1
fi

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "ERROR: Required command missing: $1"
    exit 1
  fi
}

echo "[1/9] Updating package metadata..."
apt update

echo "[2/9] Installing Nginx, PHP-FPM, PHP extensions, and tools..."
apt install -y \
  nginx \
  php-fpm \
  php-cli \
  php-common \
  php-curl \
  php-gd \
  php-mbstring \
  php-xml \
  php-zip \
  php-intl \
  php-apcu \
  unzip \
  curl \
  rsync \
  ca-certificates

require_cmd nginx
require_cmd php
require_cmd curl
require_cmd unzip
require_cmd rsync

PHP_VERSION="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || true)"

if [[ -z "${PHP_VERSION}" ]]; then
  echo "ERROR: Could not detect PHP version."
  exit 1
fi

PHP_FPM_SERVICE="php${PHP_VERSION}-fpm"
PHP_FPM_SOCK="/run/php/php${PHP_VERSION}-fpm.sock"

echo "Detected PHP version: ${PHP_VERSION}"
echo "Expected PHP-FPM service: ${PHP_FPM_SERVICE}"
echo "Expected PHP-FPM socket:  ${PHP_FPM_SOCK}"

if ! systemctl list-unit-files | grep -q "^${PHP_FPM_SERVICE}.service"; then
  echo "ERROR: PHP-FPM service not found: ${PHP_FPM_SERVICE}"
  echo "Available PHP-FPM units:"
  systemctl list-unit-files | grep 'php.*fpm' || true
  exit 1
fi

echo "[3/9] Starting PHP-FPM and Nginx..."
systemctl enable "${PHP_FPM_SERVICE}"
systemctl restart "${PHP_FPM_SERVICE}"

systemctl enable nginx
systemctl restart nginx

if [[ ! -S "${PHP_FPM_SOCK}" ]]; then
  echo "ERROR: PHP-FPM socket not found: ${PHP_FPM_SOCK}"
  echo "Available sockets:"
  ls -la /run/php/ || true
  exit 1
fi

echo "[4/9] Downloading Grav CMS with Admin..."
TMP_DIR="$(mktemp -d)"
TMP_ZIP="${TMP_DIR}/grav-admin.zip"

curl -fL "${GRAV_ZIP_URL}" -o "${TMP_ZIP}"

echo "[5/9] Extracting Grav..."
unzip -q "${TMP_ZIP}" -d "${TMP_DIR}"

GRAV_EXTRACTED_DIR="$(find "${TMP_DIR}" -maxdepth 1 -type d -name 'grav-admin*' | head -n 1)"

if [[ -z "${GRAV_EXTRACTED_DIR}" || ! -d "${GRAV_EXTRACTED_DIR}" ]]; then
  echo "ERROR: Could not find extracted Grav directory."
  echo "Contents of temp directory:"
  find "${TMP_DIR}" -maxdepth 2 -type d -print
  exit 1
fi

echo "[6/9] Installing Grav into ${WEB_ROOT}..."
mkdir -p "${WEB_ROOT}"
rsync -a --delete "${GRAV_EXTRACTED_DIR}/" "${WEB_ROOT}/"

if [[ ! -f "${WEB_ROOT}/index.php" ]]; then
  echo "ERROR: Grav index.php was not installed correctly at ${WEB_ROOT}/index.php"
  exit 1
fi

if [[ ! -d "${WEB_ROOT}/user/plugins/admin" ]]; then
  echo "ERROR: Grav Admin plugin was not installed correctly."
  exit 1
fi

echo "[7/9] Setting ownership and permissions..."
chown -R www-data:www-data "${WEB_ROOT}"

find /var/www -type d -exec chmod 755 {} \;
find "${WEB_ROOT}" -type f -exec chmod 644 {} \;

for writable in cache logs images assets user backup tmp; do
  if [[ -d "${WEB_ROOT}/${writable}" ]]; then
    chmod -R 775 "${WEB_ROOT}/${writable}"
    chown -R www-data:www-data "${WEB_ROOT}/${writable}"
  fi
done

echo "[8/9] Cleaning old/conflicting Nginx configs for this Grav install..."

# Remove common stale/conflicting Grav site links, except the target one.
for stale in /etc/nginx/sites-enabled/grav-site /etc/nginx/sites-enabled/grav-admin /etc/nginx/sites-enabled/_; do
  if [[ "${stale}" != "${NGINX_SITE_ENABLED}" && -e "${stale}" ]]; then
    echo "Removing stale enabled site: ${stale}"
    rm -f "${stale}"
  fi
done

# Disable default site to avoid IP-based routing conflicts.
if [[ -e /etc/nginx/sites-enabled/default ]]; then
  echo "Disabling default Nginx site..."
  rm -f /etc/nginx/sites-enabled/default
fi

echo "[9/9] Creating canonical Nginx site config..."

cat > "${NGINX_SITE_AVAILABLE}" <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;

    server_name ${SITE_NAME} ${PRIMARY_SERVER_NAME} _;

    root ${WEB_ROOT};
    index index.php index.html;

    client_max_body_size 64M;

    access_log /var/log/nginx/${SITE_NAME}-access.log;
    error_log  /var/log/nginx/${SITE_NAME}-error.log;

    location / {
        try_files \$uri \$uri/ /index.php?\$query_string;
    }

    # Deny direct access to sensitive Grav paths.
    location ~* /(\.git|cache|bin|logs|backup|tests)/.*\$ {
        return 403;
    }

    location ~* /(system|vendor)/.*\.(txt|xml|md|html|json|yaml|yml|php|pl|py|cgi|twig|sh|bat)\$ {
        return 403;
    }

    location ~* /user/.*\.(txt|md|json|yaml|yml|php|pl|py|cgi|twig|sh|bat)\$ {
        return 403;
    }

    location ~* /(LICENSE|composer.lock|composer.json|nginx.conf|web.config|htaccess.txt|\.htaccess)\$ {
        return 403;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:${PHP_FPM_SOCK};
    }

    location ~* \.(?:css|js|jpe?g|gif|png|ico|webp|svg|woff2?|ttf|eot)\$ {
        expires 7d;
        add_header Cache-Control "public";
        try_files \$uri \$uri/ /index.php?\$query_string;
    }
}
EOF

ln -sf "${NGINX_SITE_AVAILABLE}" "${NGINX_SITE_ENABLED}"

echo "Testing Nginx config..."
nginx -t

echo "Reloading services..."
systemctl restart "${PHP_FPM_SERVICE}"
systemctl reload nginx

echo "Cleaning temporary files..."
rm -rf "${TMP_DIR}"

echo
echo "================================================="
echo " Grav CMS with Admin is installed"
echo "================================================="
echo "Open one of these:"
echo
echo "  http://$(hostname -I 2>/dev/null | awk '{print $1}')"
echo "  http://${PRIMARY_SERVER_NAME}"
echo
echo "Admin setup happens in the browser on first visit."
echo
echo "To validate the deployment, run:"
echo
echo "  sudo ./check-grav-nginx.sh ${SITE_NAME}"
echo

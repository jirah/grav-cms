#!/usr/bin/env bash

set -u

SITE_NAME="${1:-grav}"
WEB_ROOT="${2:-/var/www/${SITE_NAME}}"
SITE_AVAILABLE="/etc/nginx/sites-available/${SITE_NAME}"
SITE_ENABLED="/etc/nginx/sites-enabled/${SITE_NAME}"

PASS=0
WARN=0
FAIL=0

ok() {
  echo "✅ PASS: $1"
  PASS=$((PASS + 1))
}

warn() {
  echo "⚠️  WARN: $1"
  WARN=$((WARN + 1))
}

fail() {
  echo "❌ FAIL: $1"
  FAIL=$((FAIL + 1))
}

section() {
  echo
  echo "----------------------------------------"
  echo "$1"
  echo "----------------------------------------"
}

echo "========================================"
echo " Grav + Nginx diagnostic check"
echo "========================================"
echo "Site name:         ${SITE_NAME}"
echo "Expected web root: ${WEB_ROOT}"
echo

section "1. Root privileges"

if [[ "${EUID}" -eq 0 ]]; then
  ok "Running as root."
else
  fail "Not running as root. Re-run with sudo."
fi

section "2. Required commands"

for cmd in nginx php curl find grep awk sed systemctl stat; do
  if command -v "$cmd" >/dev/null 2>&1; then
    ok "Command found: ${cmd}"
  else
    fail "Missing command: ${cmd}"
  fi
done

section "3. PHP and PHP-FPM"

PHP_VERSION="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || true)"

if [[ -n "${PHP_VERSION}" ]]; then
  ok "PHP CLI detected: ${PHP_VERSION}"
else
  fail "PHP CLI not detected."
fi

PHP_FPM_SERVICE="php${PHP_VERSION}-fpm"
PHP_FPM_SOCK="/run/php/php${PHP_VERSION}-fpm.sock"

if [[ -n "${PHP_VERSION}" ]] && systemctl list-unit-files | grep -q "^${PHP_FPM_SERVICE}.service"; then
  ok "PHP-FPM service exists: ${PHP_FPM_SERVICE}"
else
  fail "PHP-FPM service not found: ${PHP_FPM_SERVICE}"
  echo "Available PHP-FPM units:"
  systemctl list-unit-files | grep 'php.*fpm' || true
fi

if [[ -n "${PHP_VERSION}" ]] && systemctl is-active --quiet "${PHP_FPM_SERVICE}"; then
  ok "PHP-FPM is running: ${PHP_FPM_SERVICE}"
else
  fail "PHP-FPM is not running: ${PHP_FPM_SERVICE}"
fi

if [[ -S "${PHP_FPM_SOCK}" ]]; then
  ok "PHP-FPM socket exists: ${PHP_FPM_SOCK}"
else
  fail "PHP-FPM socket missing: ${PHP_FPM_SOCK}"
  echo "Available PHP sockets:"
  ls -la /run/php/ 2>/dev/null || true
fi

section "4. Nginx service and syntax"

if systemctl is-active --quiet nginx; then
  ok "Nginx is running."
else
  fail "Nginx is not running."
fi

if nginx -t >/tmp/nginx-test.out 2>&1; then
  ok "Nginx configuration syntax is valid."
else
  fail "Nginx configuration has errors."
  cat /tmp/nginx-test.out
fi

section "5. Nginx site files"

if [[ -f "${SITE_AVAILABLE}" ]]; then
  ok "Site config exists: ${SITE_AVAILABLE}"
else
  fail "Site config missing: ${SITE_AVAILABLE}"
fi

if [[ -L "${SITE_ENABLED}" || -f "${SITE_ENABLED}" ]]; then
  ok "Site is enabled: ${SITE_ENABLED}"
else
  fail "Site is not enabled: ${SITE_ENABLED}"
fi

if [[ -e /etc/nginx/sites-enabled/default ]]; then
  warn "Default Nginx site is still enabled and may intercept IP-based requests."
else
  ok "Default Nginx site is disabled."
fi

echo
echo "Enabled Nginx sites:"
ls -la /etc/nginx/sites-enabled/ 2>/dev/null || true

section "6. Duplicate/conflicting Grav Nginx configs"

GRAV_CONFIGS="$(grep -RIl 'root /var/www/grav\|root /var/www/_\|fastcgi_pass unix:/var/run/php/php-fpm.sock\|server_name grav\|server_name electric-sheep' /etc/nginx/sites-enabled/ /etc/nginx/conf.d/ 2>/dev/null || true)"
CONFIG_COUNT="$(echo "${GRAV_CONFIGS}" | sed '/^\s*$/d' | wc -l | awk '{print $1}')"

if [[ "${CONFIG_COUNT}" -le 1 ]]; then
  ok "No obvious duplicate Grav Nginx configs detected."
else
  warn "Multiple possible Grav-related Nginx configs detected:"
  echo "${GRAV_CONFIGS}"
  echo
  echo "You usually want only one active Grav site config."
fi

if grep -R "fastcgi_pass unix:/var/run/php/php-fpm.sock" /etc/nginx/sites-enabled/ /etc/nginx/conf.d/ >/dev/null 2>&1; then
  fail "Found stale PHP-FPM socket reference: /var/run/php/php-fpm.sock"
  grep -R "fastcgi_pass unix:/var/run/php/php-fpm.sock" /etc/nginx/sites-enabled/ /etc/nginx/conf.d/ || true
else
  ok "No stale /var/run/php/php-fpm.sock reference found."
fi

section "7. Active site config content"

if [[ -f "${SITE_AVAILABLE}" ]]; then
  ROOT_IN_CONF="$(grep -E '^\s*root\s+' "${SITE_AVAILABLE}" | head -n 1 | awk '{print $2}' | sed 's/;//')"

  if [[ "${ROOT_IN_CONF}" == "${WEB_ROOT}" ]]; then
    ok "Nginx root matches expected web root: ${ROOT_IN_CONF}"
  else
    fail "Nginx root mismatch. Config has '${ROOT_IN_CONF}', expected '${WEB_ROOT}'."
  fi

  if grep -qE '^\s*listen\s+80\s+default_server;' "${SITE_AVAILABLE}"; then
    ok "IPv4 listen 80 default_server is configured."
  else
    warn "IPv4 listen 80 default_server is not configured."
  fi

  if grep -qE '^\s*listen\s+\[::\]:80\s+default_server;' "${SITE_AVAILABLE}"; then
    ok "IPv6 listen [::]:80 default_server is configured."
  else
    warn "IPv6 listen [::]:80 default_server is not configured."
  fi

  if grep -qE '^\s*server_name\s+' "${SITE_AVAILABLE}"; then
    SERVER_NAME_IN_CONF="$(grep -E '^\s*server_name\s+' "${SITE_AVAILABLE}" | head -n 1 | sed -E 's/^\s*server_name\s+//; s/;//')"
    ok "Server name configured: ${SERVER_NAME_IN_CONF}"
  else
    fail "No server_name found in site config."
  fi

  if grep -q "try_files.*index.php" "${SITE_AVAILABLE}"; then
    ok "Grav-style try_files rule found."
  else
    fail "Missing Grav-style try_files rule."
  fi

  if grep -q "fastcgi_pass unix:${PHP_FPM_SOCK}" "${SITE_AVAILABLE}"; then
    ok "Nginx points to detected PHP-FPM socket: ${PHP_FPM_SOCK}"
  else
    fail "Nginx does not point to detected PHP-FPM socket: ${PHP_FPM_SOCK}"
    echo "fastcgi_pass lines:"
    grep -R "fastcgi_pass" "${SITE_AVAILABLE}" || true
  fi
fi

section "8. Grav web root"

if [[ -d "${WEB_ROOT}" ]]; then
  ok "Web root directory exists: ${WEB_ROOT}"
else
  fail "Web root directory missing: ${WEB_ROOT}"
fi

if [[ -f "${WEB_ROOT}/index.php" ]]; then
  ok "Grav index.php exists."
else
  fail "Missing ${WEB_ROOT}/index.php"
fi

if [[ -d "${WEB_ROOT}/user/plugins/admin" ]]; then
  ok "Admin plugin is installed."
else
  fail "Admin plugin not found at ${WEB_ROOT}/user/plugins/admin."
fi

for dir in user system vendor cache logs images assets backup tmp; do
  if [[ -d "${WEB_ROOT}/${dir}" ]]; then
    ok "Directory exists: ${dir}"
  else
    warn "Directory missing: ${dir}"
  fi
done

if [[ -f "${WEB_ROOT}/bin/grav" ]]; then
  ok "Grav CLI exists: bin/grav"
else
  warn "Grav CLI not found: bin/grav"
fi

section "9. Directory traversal permissions"

if [[ -d "${WEB_ROOT}" ]]; then
  CURRENT_PATH=""
  IFS='/' read -ra PARTS <<< "${WEB_ROOT}"

  for part in "${PARTS[@]}"; do
    [[ -z "${part}" ]] && continue
    CURRENT_PATH="${CURRENT_PATH}/${part}"

    if [[ -x "${CURRENT_PATH}" ]]; then
      ok "Directory is traversable: ${CURRENT_PATH}"
    else
      fail "Directory is not traversable by Nginx/PHP: ${CURRENT_PATH}"
    fi
  done
fi

section "10. Ownership and writable paths"

if [[ -d "${WEB_ROOT}" ]]; then
  OWNER="$(stat -c '%U:%G' "${WEB_ROOT}")"

  if [[ "${OWNER}" == "www-data:www-data" ]]; then
    ok "Web root ownership is www-data:www-data."
  else
    warn "Web root ownership is ${OWNER}; expected www-data:www-data."
  fi

  for writable in cache logs images assets user backup tmp; do
    if [[ -d "${WEB_ROOT}/${writable}" ]]; then
      if sudo -u www-data test -w "${WEB_ROOT}/${writable}"; then
        ok "www-data can write to ${writable}."
      else
        fail "www-data cannot write to ${writable}."
      fi
    fi
  done
fi

section "11. PHP extensions"

REQUIRED_EXTENSIONS=(
  curl
  gd
  mbstring
  xml
  zip
  intl
  apcu
)

for ext in "${REQUIRED_EXTENSIONS[@]}"; do
  if php -m | grep -qi "^${ext}$"; then
    ok "PHP extension loaded: ${ext}"
  else
    fail "PHP extension missing: ${ext}"
  fi
done

section "12. Local HTTP tests"

HTTP_CODE_LOCALHOST="$(curl -s -o /tmp/grav-localhost.out -w '%{http_code}' http://127.0.0.1/ || true)"

if [[ "${HTTP_CODE_LOCALHOST}" == "200" ]]; then
  ok "Local request to http://127.0.0.1/ returned 200."
elif [[ "${HTTP_CODE_LOCALHOST}" == "301" || "${HTTP_CODE_LOCALHOST}" == "302" ]]; then
  ok "Local request returned redirect: ${HTTP_CODE_LOCALHOST}"
else
  fail "Local request to http://127.0.0.1/ returned HTTP ${HTTP_CODE_LOCALHOST}."
  echo "First lines of response:"
  head -n 20 /tmp/grav-localhost.out || true
fi

HTTP_CODE_SITE="$(curl -s -H "Host: ${SITE_NAME}" -o /tmp/grav-site.out -w '%{http_code}' http://127.0.0.1/ || true)"

if [[ "${HTTP_CODE_SITE}" == "200" ]]; then
  ok "Local request with Host '${SITE_NAME}' returned 200."
elif [[ "${HTTP_CODE_SITE}" == "301" || "${HTTP_CODE_SITE}" == "302" ]]; then
  ok "Local request with Host '${SITE_NAME}' returned redirect: ${HTTP_CODE_SITE}"
else
  fail "Local request with Host '${SITE_NAME}' returned HTTP ${HTTP_CODE_SITE}."
  echo "First lines of response:"
  head -n 20 /tmp/grav-site.out || true
fi

section "13. Recent Nginx logs"

echo "Global Nginx error log:"
tail -n 30 /var/log/nginx/error.log 2>/dev/null || true

echo
echo "Site-specific Nginx error log, if present:"
tail -n 30 "/var/log/nginx/${SITE_NAME}-error.log" 2>/dev/null || true

section "14. Suggested repair commands"

echo "To reset permissions:"
echo
echo "sudo chown -R www-data:www-data ${WEB_ROOT}"
echo "sudo find /var/www -type d -exec chmod 755 {} \\;"
echo "sudo find ${WEB_ROOT} -type f -exec chmod 644 {} \\;"
echo "sudo chmod -R 775 ${WEB_ROOT}/cache ${WEB_ROOT}/logs ${WEB_ROOT}/images ${WEB_ROOT}/assets ${WEB_ROOT}/user ${WEB_ROOT}/backup ${WEB_ROOT}/tmp"
echo

echo "To remove common duplicate/stale Grav configs:"
echo
echo "sudo rm -f /etc/nginx/sites-enabled/grav-site"
echo "sudo rm -f /etc/nginx/sites-enabled/_"
echo "sudo rm -f /etc/nginx/sites-enabled/default"
echo "sudo nginx -t && sudo systemctl reload nginx"
echo

echo "To replace stale PHP-FPM socket references:"
echo
echo "sudo grep -R \"fastcgi_pass\" /etc/nginx/sites-enabled/ /etc/nginx/conf.d/"
echo "sudo sed -i 's#unix:/var/run/php/php-fpm.sock#unix:${PHP_FPM_SOCK}#g' /etc/nginx/sites-enabled/*"
echo "sudo nginx -t && sudo systemctl reload nginx"
echo

echo "========================================"
echo " Summary"
echo "========================================"
echo "PASS: ${PASS}"
echo "WARN: ${WARN}"
echo "FAIL: ${FAIL}"
echo

if [[ "${FAIL}" -gt 0 ]]; then
  echo "Some checks failed. Review the FAIL items above."
  exit 1
else
  echo "No critical failures detected."
  exit 0
fi

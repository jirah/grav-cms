# Grav CMS + Admin Deployment for Debian with Nginx

This repository contains two Bash scripts to deploy and validate a Grav CMS installation with the Admin interface on a Debian-based Linux server using Nginx and PHP-FPM.

## Scripts

| Script | Purpose |
|---|---|
| `deploy-grav-nginx.sh` | Installs Grav CMS with Admin, Nginx, PHP-FPM, required PHP extensions, and creates a canonical Nginx site config |
| `check-grav-nginx.sh` | Runs a full diagnostic check for Nginx, PHP-FPM, Grav files, permissions, sockets, duplicate configs, and local HTTP responses |

## What Gets Installed

The deployment script installs:

- Nginx
- PHP-FPM
- PHP CLI
- Required PHP extensions for Grav
- Grav CMS Core + Admin plugin
- A dedicated Nginx server block
- Proper file ownership and permissions for Grav

Default installation values:

```text
Site name: grav
Web root: /var/www/grav
Primary server name: system hostname
Nginx site config: /etc/nginx/sites-available/grav
Enabled site: /etc/nginx/sites-enabled/grav
Requirements

Tested for Debian-based Linux systems.

You need:

Debian 12 or newer recommended
Root or sudo access
Public internet access from the server
Port 80 open in your firewall or cloud security group
Quick Start

Clone the repository:

git clone https://github.com/YOUR_USERNAME/YOUR_REPOSITORY.git
cd YOUR_REPOSITORY

Make the scripts executable:

chmod +x deploy-grav-nginx.sh check-grav-nginx.sh

Run the deployment:

sudo ./deploy-grav-nginx.sh

Then validate the installation:

sudo ./check-grav-nginx.sh grav

Open your server in a browser:

http://YOUR_SERVER_IP

Grav Admin will ask you to create the first admin user on first visit.

Custom Deployment

You can pass custom values to the deployment script:

sudo ./deploy-grav-nginx.sh SITE_NAME WEB_ROOT SERVER_NAME

Example:

sudo ./deploy-grav-nginx.sh grav /var/www/grav electric-sheep

This creates:

Site name: grav
Web root: /var/www/grav
Server names: grav electric-sheep _

The _ server name is included so the site can respond to IP-based requests.

Diagnostic Script

Run:

sudo ./check-grav-nginx.sh grav

The checker validates:

Root privileges
Required commands
PHP version
PHP-FPM service
PHP-FPM socket
Nginx service status
Nginx syntax
Enabled site config
Duplicate or stale Nginx configs
Incorrect PHP-FPM socket references
Grav web root
Grav Admin plugin
Directory traversal permissions
Writable Grav directories
Required PHP extensions
Local HTTP responses
Recent Nginx logs
Common Issue: 404 Not Found

If Nginx returns:

404 Not Found
nginx

Run:

sudo ./check-grav-nginx.sh grav

Common causes include:

The wrong Nginx site is enabled
The default Nginx site is intercepting requests
Duplicate Grav configs exist
Nginx points to the wrong web root
Grav was installed in a different directory
Nginx is not configured as the default_server

The deployment script disables the default site and creates a canonical default server block to prevent this.

Common Issue: Permission Denied

If the Nginx logs show something like:

stat() "/var/www/grav/" failed (13: Permission denied)

Reset permissions:

sudo chown -R www-data:www-data /var/www/grav
sudo find /var/www -type d -exec chmod 755 {} \;
sudo find /var/www/grav -type f -exec chmod 644 {} \;

sudo chmod -R 775 \
  /var/www/grav/cache \
  /var/www/grav/logs \
  /var/www/grav/images \
  /var/www/grav/assets \
  /var/www/grav/user \
  /var/www/grav/backup \
  /var/www/grav/tmp

Then reload services:

sudo nginx -t
sudo systemctl reload nginx
Common Issue: Wrong PHP-FPM Socket

The checker looks for stale Nginx configs using:

/var/run/php/php-fpm.sock

Modern Debian PHP-FPM installations usually expose versioned sockets like:

/run/php/php8.4-fpm.sock

To inspect active socket references:

sudo grep -R "fastcgi_pass" /etc/nginx/sites-enabled/ /etc/nginx/conf.d/

To replace a stale socket reference:

PHP_VERSION="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
PHP_FPM_SOCK="/run/php/php${PHP_VERSION}-fpm.sock"

sudo sed -i "s#unix:/var/run/php/php-fpm.sock#unix:${PHP_FPM_SOCK}#g" /etc/nginx/sites-enabled/*
sudo nginx -t
sudo systemctl reload nginx
Clean Up Duplicate Nginx Configs

If you previously tested multiple configs, remove stale enabled sites:

sudo rm -f /etc/nginx/sites-enabled/grav-site
sudo rm -f /etc/nginx/sites-enabled/_
sudo rm -f /etc/nginx/sites-enabled/default

sudo nginx -t
sudo systemctl reload nginx
File Structure

Expected Grav installation structure:

/var/www/grav
├── assets
├── backup
├── bin
├── cache
├── images
├── index.php
├── logs
├── system
├── tmp
├── user
└── vendor

The Admin plugin should exist at:

/var/www/grav/user/plugins/admin
Security Notes

The generated Nginx config blocks direct access to sensitive Grav paths, including:

.git
cache
bin
logs
backup
tests
system
vendor
sensitive files under user
.htaccess
composer.json
composer.lock

For production use, you should also configure HTTPS.

Adding HTTPS with Certbot

After pointing a real domain to your server, install Certbot:

sudo apt install -y certbot python3-certbot-nginx

Then run:

sudo certbot --nginx -d your-domain.com

Validate:

sudo nginx -t
sudo systemctl reload nginx
Recommended Production Checklist

Before using the site in production:

Point a real DNS name to the server
Enable HTTPS with Certbot
Create the first Grav Admin user
Update Grav and plugins from the Admin panel
Configure backups
Restrict SSH access
Enable a firewall
Confirm cloud firewall allows only required ports
Monitor /var/log/nginx/
Run the checker after any Nginx or PHP changes
Troubleshooting Commands

Check Nginx syntax:

sudo nginx -t

Check enabled sites:

ls -la /etc/nginx/sites-enabled/

Check PHP-FPM:

systemctl status php*-fpm --no-pager

Check PHP-FPM sockets:

ls -la /run/php/

Check active Nginx roots and sockets:

sudo grep -R "server_name\|root\|fastcgi_pass\|listen" /etc/nginx/sites-enabled/ /etc/nginx/conf.d/

Check local response:

curl -I http://127.0.0.1/

Check with a specific Host header:

curl -I -H "Host: grav" http://127.0.0.1/

View Nginx errors:

sudo tail -n 50 /var/log/nginx/error.log

View site-specific errors:

sudo tail -n 50 /var/log/nginx/grav-error.log
License

MIT License.

Disclaimer

These scripts are designed for simple Debian-based VM deployments. Review the scripts before running them on production infrastructure.

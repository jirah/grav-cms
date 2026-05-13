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

#!/bin/bash
# ═══════════════════════════════════════════════════════════════
# NETHRA Database Setup Script
# Run once on fresh server
# ═══════════════════════════════════════════════════════════════

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[✓]${NC} $1"; }
log_error() { echo -e "${RED}[✗]${NC} $1"; }

if [ "$EUID" -ne 0 ]; then
  log_error "Please run as root"
  exit 1
fi

DB_NAME="thoughtfirst"
DB_USER="thoughtfirst"

log_info "Setting up NETHRA database..."

# Install MariaDB if not present
if ! command -v mysql &> /dev/null; then
  log_info "Installing MariaDB..."
  apt update -qq
  apt install -y -qq mariadb-server > /dev/null 2>&1
  systemctl enable mariadb
  systemctl start mariadb
  log_success "MariaDB installed"
fi

# Generate secure password
DB_PASSWORD=$(openssl rand -base64 20 | tr -dc 'a-zA-Z0-9' | head -c 20)
log_info "Generated secure database password"

# Create database and user
mysql << MYSQLSCRIPT
CREATE DATABASE IF NOT EXISTS \`$DB_NAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$DB_USER'@'localhost' IDENTIFIED BY '$DB_PASSWORD';
GRANT ALL PRIVILEGES ON \`$DB_NAME\`.* TO '$DB_USER'@'localhost';
FLUSH PRIVILEGES;
MYSQLSCRIPT

log_success "Database '$DB_NAME' created"
log_success "User '$DB_USER' created"

# Save credentials to file
cat > /root/.my.cnf << MYCNF
[client]
user=$DB_USER
password=$DB_PASSWORD
database=$DB_NAME
MYCNF
chmod 600 /root/.my.cnf
log_success "Credentials saved to /root/.my.cnf (chmod 600)"

# Create backup directory
mkdir -p /root/backups
chown root:root /root/backups
chmod 700 /root/backups
log_success "Backup directory created"

# Output credentials
echo ""
log_success "═══════════════════════════════════════════════════════"
log_success "  Database Setup Complete!"
log_success "═══════════════════════════════════════════════════════"
echo ""
log_info "Database: $DB_NAME"
log_info "Username: $DB_USER"
log_info "Password: $DB_PASSWORD"
echo ""
log_warn "IMPORTANT: Copy this password to your .env file:"
log_warn "DB_PASSWORD=$DB_PASSWORD"
echo ""
log_info "Test connection: mysql $DB_NAME"
echo ""

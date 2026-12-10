#!/bin/bash
# ═══════════════════════════════════════════════════════════════
# NETHRA Production Deployment Script
# Version: 2.0.0
# Run: curl -sL https://raw.githubusercontent.com/vishnudantu/pos-v1/main/scripts/deploy.sh | bash
# ═══════════════════════════════════════════════════════════════

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Config
APP_DIR="/root/nethra-thought"
FRONTEND_DIR="/var/www/thoughtfirst-frontend"
DOMAIN="thoughtfirst.in"
WWW_DOMAIN="www.thoughtfirst.in"
DB_NAME="thoughtfirst"
DB_USER="thoughtfirst"
PM2_APP_NAME="thoughtfirst-api"
GITHUB_REPO="https://github.com/vishnudantu/pos-v1.git"
GITHUB_BRANCH="main"

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[✓]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[!]${NC} $1"; }
log_error() { echo -e "${RED}[✗]${NC} $1"; }

# Check if running as root
if [ "$EUID" -ne 0 ]; then
  log_error "Please run as root (sudo -i)"
  exit 1
fi

log_info "Starting NETHRA production deployment..."
log_info "Domain: $DOMAIN"
log_info "App Directory: $APP_DIR"
echo ""

# Step 1: Install system dependencies
log_info "Step 1/10: Installing system dependencies..."
apt update -qq
apt install -y -qq nodejs npm nginx certbot python3-certbot-nginx ufw fail2ban mysql-client jq > /dev/null 2>&1
log_success "System dependencies installed"

# Step 2: Install/Update Node.js to v20
log_info "Step 2/10: Setting up Node.js v20..."
if ! command -v node &> /dev/null || [ "$(node -v | cut -d'v' -f2 | cut -d'.' -f1)" -lt 20 ]; then
  curl -fsSL https://deb.nodesource.com/setup_20.x | bash - > /dev/null 2>&1
  apt install -y -qq nodejs > /dev/null 2>&1
fi
npm install -g pm2 > /dev/null 2>&1
log_success "Node.js $(node -v) and PM2 installed"

# Step 3: Clone/Update application
log_info "Step 3/10: Fetching application code..."
if [ -d "$APP_DIR/.git" ]; then
  cd $APP_DIR
  git fetch origin $GITHUB_BRANCH
  git reset --hard origin/$GITHUB_BRANCH
  log_success "Application updated from GitHub"
else
  mkdir -p $APP_DIR
  git clone $GITHUB_REPO $APP_DIR
  cd $APP_DIR
  log_success "Application cloned from GitHub"
fi

# Step 4: Install dependencies
log_info "Step 4/10: Installing dependencies..."
cd $APP_DIR
npm install --production --silent
log_success "Dependencies installed"

# Step 5: Build frontend
log_info "Step 5/10: Building frontend..."
cd $APP_DIR/apps/web
npm run build --silent > /dev/null 2>&1
mkdir -p $FRONTEND_DIR
cp -r dist/* $FRONTEND_DIR/
log_success "Frontend built and deployed to $FRONTEND_DIR"

# Step 6: Environment configuration
log_info "Step 6/10: Configuring environment..."
if [ ! -f "$APP_DIR/.env" ]; then
  log_warn "No .env file found. Creating template..."
  cat > $APP_DIR/.env << 'ENVTEMPLATE'
# Server
PORT=3002
NODE_ENV=production
FRONTEND_URL=https://thoughtfirst.in

# Database
DB_HOST=localhost
DB_NAME=thoughtfirst
DB_USER=thoughtfirst
DB_PASSWORD=CHANGE_ME_SECURE_DB_PASSWORD

# JWT
JWT_SECRET=CHANGE_ME_SECURE_JWT_SECRET_MIN_32_CHARS

# Email (SMTP)
SMTP_HOST=smtp.yourprovider.com
SMTP_PORT=587
SMTP_USER=noreply@thoughtfirst.in
SMTP_PASS=YOUR_SMTP_PASSWORD
SMTP_FROM=noreply@thoughtfirst.in

# AI Keys
MISTRAL_API_KEY=CHANGE_ME_MISTRAL_KEY
GROQ_API_KEY=CHANGE_ME_GROQ_KEY
NVIDIA_API_KEY=CHANGE_ME_NVIDIA_KEY
OPENROUTER_API_KEY=CHANGE_ME_OPENROUTER_KEY

# WhatsApp
WHATSAPP_WEBHOOK_SECRET=CHANGE_ME_WEBHOOK_SECRET

# SMS
FAST2SMS_API_KEY=CHANGE_ME_FAST2SMS_KEY
ENVTEMPLATE
  log_error "Please edit $APP_DIR/.env with your actual credentials!"
  log_error "Then run: pm2 restart $PM2_APP_NAME"
  exit 1
else
  log_success "Environment file exists"
fi

# Step 7: PM2 configuration
log_info "Step 7/10: Configuring PM2..."
cat > $APP_DIR/ecosystem.config.cjs << PM2CONFIG
module.exports = {
  apps: [{
    name: '$PM2_APP_NAME',
    script: './index.js',
    cwd: '$APP_DIR/apps/api',
    instances: 'max',
    exec_mode: 'cluster',
    env: {
      NODE_ENV: 'production',
      PORT: 3002
    },
    error_file: '/var/log/nethra/api-error.log',
    out_file: '/var/log/nethra/api-out.log',
    log_file: '/var/log/nethra/api-combined.log',
    time: true,
    merge_logs: true,
    autorestart: true,
    max_memory_restart: '1G'
  }]
};
PM2CONFIG
mkdir -p /var/log/nethra
cd $APP_DIR
pm2 delete $PM2_APP_NAME 2>/dev/null || true
pm2 start ecosystem.config.cjs
pm2 save
pm2 startup | tail -1 | bash 2>/dev/null || true
log_success "PM2 configured and started"

# Step 8: Nginx configuration
log_info "Step 8/10: Configuring Nginx..."
cat > /etc/nginx/sites-available/$DOMAIN << NGINXCONFIG
server {
    listen 80;
    server_name $DOMAIN $WWW_DOMAIN;
    
    # ACME challenge for Let's Encrypt
    location /.well-known/acme-challenge/ {
        root /var/www/certbot;
    }
    
    # Redirect to HTTPS (except for ACME)
    location / {
        return 301 https://\$server_name\$request_uri;
    }
}

server {
    listen 443 ssl http2;
    server_name $DOMAIN $WWW_DOMAIN;

    # SSL
    ssl_certificate /etc/letsencrypt/live/$DOMAIN/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$DOMAIN/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;
    ssl_prefer_server_ciphers on;
    ssl_session_cache shared:SSL:10m;
    ssl_session_timeout 10m;

    # Security headers
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
    add_header Content-Security-Policy "default-src 'self'; script-src 'self' 'unsafe-inline' 'unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:; font-src 'self' data:; connect-src 'self' https:; frame-ancestors 'self';" always;
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;

    # Frontend
    root $FRONTEND_DIR;
    index index.html;

    # SPA routing
    location / {
        try_files \$uri \$uri/ /index.html;
    }

    # API proxy
    location /api/ {
        proxy_pass http://localhost:3002;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_cache_bypass \$http_upgrade;
        proxy_read_timeout 90;
        
        # Rate limiting
        limit_req zone=api_limit burst=20 nodelay;
    }

    # Static assets
    location ~* \.(jpg|jpeg|png|gif|ico|css|js|svg|woff|woff2|ttf|eot)$ {
        expires 1y;
        add_header Cache-Control "public, immutable";
    }

    # Gzip compression
    gzip on;
    gzip_vary on;
    gzip_min_length 1024;
    gzip_types text/plain text/css text/xml text/javascript application/javascript application/xml+rss application/json image/svg+xml;
}

# Rate limiting zone
limit_req_zone \$binary_remote_addr zone=api_limit:10m rate=10r/s;
NGINXCONFIG

# Create certbot directory
mkdir -p /var/www/certbot

# Test nginx config
if nginx -t > /dev/null 2>&1; then
  ln -sf /etc/nginx/sites-available/$DOMAIN /etc/nginx/sites-enabled/$DOMAIN
  rm -f /etc/nginx/sites-enabled/default
  systemctl reload nginx
  log_success "Nginx configured"
else
  log_error "Nginx configuration test failed"
  nginx -t
  exit 1
fi

# Step 9: SSL Certificate
log_info "Step 9/10: Setting up SSL certificate..."
if [ ! -f "/etc/letsencrypt/live/$DOMAIN/fullchain.pem" ]; then
  log_warn "SSL certificate not found. Attempting to obtain..."
  certbot --nginx -d $DOMAIN -d $WWW_DOMAIN --non-interactive --agree-tos --email admin@$DOMAIN 2>/dev/null || {
    log_warn "Automatic SSL failed. You may need to run manually:"
    log_warn "certbot --nginx -d $DOMAIN -d $WWW_DOMAIN"
  }
else
  log_success "SSL certificate exists"
fi

# Step 10: Security hardening
log_info "Step 10/10: Applying security hardening..."

# Firewall
ufw default deny incoming > /dev/null 2>&1
ufw default allow outgoing > /dev/null 2>&1
ufw allow 22/tcp > /dev/null 2>&1
ufw allow 80/tcp > /dev/null 2>&1
ufw allow 443/tcp > /dev/null 2>&1
ufw --force enable > /dev/null 2>&1 || log_warn "UFW may already be enabled"
log_success "Firewall configured"

# Fail2Ban
systemctl enable fail2ban > /dev/null 2>&1
systemctl start fail2ban > /dev/null 2>&1
log_success "Fail2Ban enabled"

# Log rotation
cat > /etc/logrotate.d/nethra << LOGROTATE
/var/log/nethra/*.log {
    daily
    rotate 7
    compress
    delaycompress
    missingok
    notifempty
    create 0640 root root
    sharedscripts
    postrotate
        pm2 reload $PM2_APP_NAME > /dev/null 2>&1 || true
    endscript
}
LOGROTATE
log_success "Log rotation configured"

# Backup script
mkdir -p /root/scripts/backup
cat > /root/scripts/backup/daily-backup.sh << 'BACKUPSCRIPT'
#!/bin/bash
DATE=$(date +%Y%m%d-%H%M)
BACKUP_DIR="/root/backups"
DB_NAME="thoughtfirst"
DB_USER="thoughtfirst"

mkdir -p $BACKUP_DIR

# Database backup (reads from /root/.my.cnf)
mysqldump $DB_NAME > $BACKUP_DIR/db-$DATE.sql 2>/dev/null

# Compress
tar -czf $BACKUP_DIR/snapshot-$DATE.tar.gz \
    $BACKUP_DIR/db-$DATE.sql \
    /var/www/thoughtfirst-frontend/ \
    /root/nethra-thought/ 2>/dev/null

# Keep only last 7 days
find $BACKUP_DIR -name "snapshot-*.tar.gz" -mtime +7 -delete

echo "Backup completed: snapshot-$DATE.tar.gz"
BACKUPSCRIPT
chmod +x /root/scripts/backup/daily-backup.sh

# Add to crontab (if not already present)
if ! crontab -l 2>/dev/null | grep -q "daily-backup.sh"; then
  (crontab -l 2>/dev/null; echo "0 3 * * * /root/scripts/backup/daily-backup.sh >> /var/log/backup.log 2>&1") | crontab -
  log_success "Daily backups scheduled (3 AM)"
fi

# Final verification
echo ""
log_success "═══════════════════════════════════════════════════════"
log_success "  NETHRA Deployment Complete!"
log_success "═══════════════════════════════════════════════════════"
echo ""

# Health checks
log_info "Running health checks..."
sleep 3

# Check PM2
if pm2 status $PM2_APP_NAME | grep -q "online"; then
  log_success "PM2: Application running"
else
  log_error "PM2: Application not running. Check logs: pm2 logs $PM2_APP_NAME"
fi

# Check Nginx
if systemctl is-active --quiet nginx; then
  log_success "Nginx: Running"
else
  log_error "Nginx: Not running"
fi

# Check API
if curl -s --max-time 5 http://localhost:3002/api/health | grep -q "ok"; then
  log_success "API: Responding on port 3002"
else
  log_error "API: Not responding. Check logs: pm2 logs $PM2_APP_NAME"
fi

# Check HTTPS
if curl -s --max-time 5 -k https://localhost/api/health | grep -q "ok"; then
  log_success "HTTPS: Working"
else
  log_warn "HTTPS: May need manual SSL setup. Run: certbot --nginx -d $DOMAIN -d $WWW_DOMAIN"
fi

echo ""
log_info "Next steps:"
echo "  1. Edit .env file: nano $APP_DIR/.env"
echo "  2. Set secure passwords and API keys"
echo "  3. Restart app: pm2 restart $PM2_APP_NAME"
echo "  4. Check logs: pm2 logs $PM2_APP_NAME"
echo "  5. Visit: https://$DOMAIN"
echo ""
log_info "View logs: pm2 logs $PM2_APP_NAME"
log_info "Monitor: pm2 monit"
log_info "Status: pm2 status"
echo ""

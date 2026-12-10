# 🏗️ NETHRA Production Build & Deployment Guide

**Version:** 2.0.0  
**Last Updated:** May 4, 2026  
**Status:** Production Ready

---

## ⚠️ CRITICAL SECURITY NOTICE

**If you have shared credentials anywhere (chat, gist, email, etc.):**

1. **CHANGE ROOT PASSWORD** on VPS immediately
2. **ROTATE DATABASE PASSWORD** and update `.env`
3. **REVOKE & REGENERATE** all API keys:
   - GitHub PAT
   - Mistral API Key
   - Nvidia API Keys
   - Groq API Key
   - HuggingFace Token
4. **CHANGE ALL USER PASSWORDS** in the application

This is not optional. Do this before deploying.

---

## 📦 Package Manager: Use **npm**

This monorepo uses Turborepo with npm workspaces. While pnpm is superior for monorepos, switching mid-crisis adds complexity. Use npm for now.

**Requirements:**
- Node.js >= 20.0.0
- npm >= 9.0.0
- MariaDB 10.6+
- PM2 (for process management)
- Nginx (for reverse proxy)

---

## 🔧 Step 1: Local Build (On Your Dev Machine)

```bash
# Clone fresh
git clone https://github.com/vishnudantu/pos-v1.git
cd pos-v1

# Install dependencies
npm install

# Type check (zero errors required)
npm run typecheck

# Build both apps
npm run build

# Verify build outputs exist
ls -la apps/web/dist/
ls -la apps/api/
```

---

## 📤 Step 2: Deploy to VPS

### 2.1 Upload Build Artifacts

```bash
# From your local machine
scp -r apps/web/dist/* root@47.82.211.183:/var/www/thoughtfirst-frontend/
scp -r apps/api/* root@47.82.211.183:/root/nethra-thought/
scp package.json root@47.82.211.183:/root/nethra-thought/
```

### 2.2 On VPS — Install Dependencies

```bash
ssh root@47.82.211.183
cd /root/nethra-thought

# Install production dependencies only
npm install --production

# Verify PM2 is installed
pm2 version || npm install -g pm2
```

### 2.3 Environment Configuration

Create `/root/nethra-thought/.env`:

```bash
# Server
PORT=3002
NODE_ENV=production
FRONTEND_URL=https://thoughtfirst.in

# Database
DB_HOST=localhost
DB_NAME=thoughtfirst
DB_USER=thoughtfirst
DB_PASSWORD=YOUR_NEW_SECURE_DB_PASSWORD

# JWT
JWT_SECRET=YOUR_NEW_SECURE_JWT_SECRET_MIN_32_CHARS

# Email (SMTP)
SMTP_HOST=smtp.yourprovider.com
SMTP_PORT=587
SMTP_USER=noreply@thoughtfirst.in
SMTP_PASS=YOUR_SMTP_PASSWORD
SMTP_FROM=noreply@thoughtfirst.in

# AI Keys (use environment variables, NOT hardcoded)
MISTRAL_API_KEY=YOUR_NEW_MISTRAL_KEY
GROQ_API_KEY=YOUR_NEW_GROQ_KEY
NVIDIA_API_KEY=YOUR_NEW_NVIDIA_KEY
OPENROUTER_API_KEY=YOUR_NEW_OPENROUTER_KEY

# WhatsApp
WHATSAPP_WEBHOOK_SECRET=YOUR_WEBHOOK_SECRET

# SMS
FAST2SMS_API_KEY=YOUR_FAST2SMS_KEY
```

**Generate secure secrets:**

```bash
# JWT Secret (64 chars)
openssl rand -hex 32

# DB Password (20 chars, alphanumeric + symbols)
openssl rand -base64 20
```

### 2.4 Restart PM2

```bash
cd /root/nethra-thought
pm2 restart thoughtfirst-api --update-env
pm2 save
pm2 logs thoughtfirst-api --lines 50
```

### 2.5 Nginx Configuration

Ensure `/etc/nginx/sites-available/thoughtfirst.in`:

```nginx
server {
    listen 80;
    server_name thoughtfirst.in www.thoughtfirst.in;
    return 301 https://$server_name$request_uri;
}

server {
    listen 443 ssl http2;
    server_name thoughtfirst.in www.thoughtfirst.in;

    ssl_certificate /etc/letsencrypt/live/thoughtfirst.in/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/thoughtfirst.in/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;

    # Security headers
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
    add_header Content-Security-Policy "default-src 'self'; script-src 'self' 'unsafe-inline' 'unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:; font-src 'self' data:; connect-src 'self' https:; frame-ancestors 'self';" always;

    # Frontend
    root /var/www/thoughtfirst-frontend;
    index index.html;

    location / {
        try_files $uri $uri/ /index.html;
    }

    # API proxy
    location /api/ {
        proxy_pass http://localhost:3002;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_cache_bypass $http_upgrade;
        proxy_read_timeout 90;
    }

    # Static assets
    location ~* \.(jpg|jpeg|png|gif|ico|css|js|svg|woff|woff2)$ {
        expires 1y;
        add_header Cache-Control "public, immutable";
    }

    # Rate limiting
    location /api/ {
        limit_req zone=api_limit burst=20 nodelay;
        proxy_pass http://localhost:3002;
    }
}

# Rate limiting zone
limit_req_zone $binary_remote_addr zone=api_limit:10m rate=10r/s;
```

Apply:

```bash
nginx -t && systemctl reload nginx
```

### 2.6 SSL Certificate (Let's Encrypt)

```bash
certbot --nginx -d thoughtfirst.in -d www.thoughtfirst.in
```

---

## 🔐 Step 3: Security Hardening

### 3.1 Firewall (UFW)

```bash
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp        # SSH
ufw allow 80/tcp        # HTTP
ufw allow 443/tcp       # HTTPS
ufw enable
ufw status
```

### 3.2 Fail2Ban (SSH Protection)

```bash
apt update && apt install -y fail2ban
systemctl enable fail2ban
systemctl start fail2ban
```

Create `/etc/fail2ban/jail.local`:

```ini
[sshd]
enabled = true
port = 22
filter = sshd
logpath = /var/log/auth.log
maxretry = 3
bantime = 3600
findtime = 600
```

### 3.3 Database Security

```bash
mysql -u root -p

# Remove anonymous users
DELETE FROM mysql.user WHERE User='';

# Remove remote root access
DELETE FROM mysql.user WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1', '::1');

# Remove test database
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\_%';

# Flush privileges
FLUSH PRIVILEGES;
EXIT;
```

### 3.4 Automatic Backups

Create `/root/scripts/backup/daily-backup.sh`:

```bash
#!/bin/bash
DATE=$(date +%Y%m%d-%H%M)
BACKUP_DIR="/root/backups"
DB_NAME="thoughtfirst"
DB_USER="thoughtfirst"

mkdir -p $BACKUP_DIR

# Database backup
mysqldump --defaults-file=/tmp/.my.cnf $DB_NAME > $BACKUP_DIR/db-$DATE.sql

# Compress
tar -czf $BACKUP_DIR/snapshot-$DATE.tar.gz \
    $BACKUP_DIR/db-$DATE.sql \
    /var/www/thoughtfirst-frontend/ \
    /root/nethra-thought/

# Keep only last 7 days
find $BACKUP_DIR -name "snapshot-*.tar.gz" -mtime +7 -delete

echo "Backup completed: snapshot-$DATE.tar.gz"
```

Add to crontab:

```bash
crontab -e

# Daily backup at 3 AM
0 3 * * * /root/scripts/backup/daily-backup.sh >> /var/log/backup.log 2>&1
```

---

## 📊 Step 4: Monitoring

### 4.1 PM2 Monitoring

```bash
pm2 monit
pm2 logs thoughtfirst-api
pm2 status
```

### 4.2 Log Rotation

Create `/etc/logrotate.d/nethra`:

```
/var/log/nethra/*.log {
    daily
    rotate 7
    compress
    delaycompress
    missingok
    notifempty
    create 0640 root root
}
```

### 4.3 Uptime Monitoring

Set up external monitoring (UptimeRobot, Pingdom, or self-hosted Uptime Kuma) to hit:
- `https://thoughtfirst.in/api/health`
- `https://thoughtfirst.in/`

---

## ✅ Step 5: Verification Checklist

Before declaring success:

- [ ] HTTPS works (no mixed content warnings)
- [ ] Login works (admin and politician accounts)
- [ ] API responds: `curl https://thoughtfirst.in/api/health`
- [ ] Database queries work (check grievances, voters, etc.)
- [ ] AI endpoints respond (test AI Studio)
- [ ] File uploads work (test photo upload)
- [ ] SMS sends (test darshan confirmation)
- [ ] Backups run automatically
- [ ] Logs are rotating
- [ ] Firewall is active
- [ ] SSL auto-renewal configured

```bash
# Quick health check
curl -I https://thoughtfirst.in
curl https://thoughtfirst.in/api/health
pm2 status
systemctl status nginx
ufw status
```

---

## 🚨 Emergency Rollback

If something breaks:

```bash
# Stop PM2
pm2 stop thoughtfirst-api

# Find last good backup
ls -lah /root/backups/snapshot-*.tar.gz

# Extract
tar -xzf /root/backups/snapshot-YYYYMMDD-HHMM.tar.gz -C /tmp/

# Restore frontend
cp -r /tmp/snapshot-*/production-frontend/* /var/www/thoughtfirst-frontend/

# Restore database
mysql -u thoughtfirst -p thoughtfirst < /tmp/snapshot-*/database-backup.sql

# Restart
pm2 restart thoughtfirst-api
systemctl reload nginx
```

---

## 📞 Support

**GitHub:** https://github.com/vishnudantu/pos-v1  
**Production:** https://thoughtfirst.in  
**Staging:** http://staging.thoughtfirst.in

---

**Built with ❤️ for Political Intelligence**  
**Copyright © 2026 ThoughtFirst. All rights reserved.**

# 自宅サーバー構築：完全実装手順

## 事前準備

### 環境確認とツールインストール

```bash
# OrbStack動作確認
docker ps

# 必要ツールのインストール
brew install cloudflare/cloudflare/cloudflared tailscale jq

# プロジェクト構造作成
mkdir -p ~/homeserver/{web-app1,web-app2,web-app3,cloudflare,pihole,backups}
cd ~/homeserver

# バージョン確認
cloudflared --version
tailscale version
```

### 外部サービス準備

**必要なアカウント:**
- Cloudflareアカウント + ドメイン（washo3.com）
- Tailscaleアカウント

**DNS設定:**
- ドメインのネームサーバーをCloudflareに変更
- DNS反映確認：`nslookup -type=NS washo3.com`

---

## Phase 1: Cloudflare Tunnel基盤構築

### 1-1: Cloudflare認証

```bash
cloudflared tunnel login
ls -la ~/.cloudflared/cert.pem
```

### 1-2: トンネル作成とDNS設定

```bash
cloudflared tunnel create homeserver-public

TUNNEL_ID=$(cloudflared tunnel list | grep homeserver-public | awk '{print $1}')
echo $TUNNEL_ID > ~/homeserver/.tunnel-id

cloudflared tunnel route dns homeserver-public web1.washo3.com
cloudflared tunnel route dns homeserver-public web2.washo3.com
```

### 1-3: トンネル設定ファイル

```bash
mkdir -p ~/.cloudflared
cat > ~/.cloudflared/config.yml << EOF
tunnel: $(cat ~/homeserver/.tunnel-id)
credentials-file: ${HOME}/.cloudflared/$(cat ~/homeserver/.tunnel-id).json

ingress:
  - hostname: web1.washo3.com
    service: http://localhost:8081
  - hostname: web2.washo3.com
    service: http://localhost:8082
  - service: http_status:404

loglevel: info
EOF
```

---

## Phase 2: web-app1構築（パブリック）

### 2-1: Docker Compose設定

```bash
cd ~/homeserver/web-app1

cat > docker-compose.yml << 'EOF'
version: '3.8'

services:
  web-app1:
    image: nginx:alpine
    container_name: web-app1
    restart: unless-stopped
    ports:
      - "127.0.0.1:8081:80"
    volumes:
      - ./html:/usr/share/nginx/html:ro
      - ./nginx.conf:/etc/nginx/nginx.conf:ro
    environment:
      - TZ=Asia/Tokyo
    logging:
      driver: "json-file"
      options:
        max-size: "10m"
        max-file: "3"
    healthcheck:
      test: ["CMD", "wget", "--quiet", "--tries=1", "--spider", "http://localhost/health"]
      interval: 30s
      timeout: 10s
      retries: 3

networks:
  default:
    name: web-app1-network
EOF
```

### 2-2: Nginx設定

```bash
cat > nginx.conf << 'EOF'
events {
    worker_connections 1024;
}

http {
    include       /etc/nginx/mime.types;
    default_type  application/octet-stream;
    
    server_tokens off;
    sendfile on;
    keepalive_timeout 65;
    
    # Cloudflare Real IP
    set_real_ip_from 173.245.48.0/20;
    set_real_ip_from 103.21.244.0/22;
    set_real_ip_from 103.22.200.0/22;
    set_real_ip_from 103.31.4.0/22;
    set_real_ip_from 141.101.64.0/18;
    set_real_ip_from 108.162.192.0/18;
    set_real_ip_from 190.93.240.0/20;
    set_real_ip_from 188.114.96.0/20;
    set_real_ip_from 197.234.240.0/22;
    set_real_ip_from 198.41.128.0/17;
    set_real_ip_from 162.158.0.0/15;
    set_real_ip_from 104.16.0.0/13;
    set_real_ip_from 104.24.0.0/14;
    set_real_ip_from 172.64.0.0/13;
    set_real_ip_from 131.0.72.0/22;
    real_ip_header CF-Connecting-IP;
    
    server {
        listen 80;
        server_name web1.washo3.com localhost;
        root /usr/share/nginx/html;
        index index.html;
        
        add_header X-Frame-Options "SAMEORIGIN" always;
        add_header X-Content-Type-Options "nosniff" always;
        add_header X-XSS-Protection "1; mode=block" always;
        
        location / {
            try_files $uri $uri/ =404;
        }
        
        location /health {
            access_log off;
            return 200 "healthy\n";
            add_header Content-Type text/plain;
        }
    }
}
EOF
```

### 2-3: コンテンツ作成

```bash
mkdir -p html
cat > html/index.html << 'EOF'
<!DOCTYPE html>
<html lang="ja">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Web App 1 - Public Service</title>
    <style>
        body {
            font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
            background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
            color: white;
            min-height: 100vh;
            display: flex;
            align-items: center;
            justify-content: center;
            margin: 0;
            padding: 20px;
        }
        .container {
            max-width: 800px;
            background: rgba(255, 255, 255, 0.1);
            padding: 50px;
            border-radius: 20px;
            backdrop-filter: blur(15px);
            text-align: center;
        }
        .status-badge {
            background: #00ff88;
            color: #000;
            padding: 10px 20px;
            border-radius: 25px;
            font-weight: bold;
            display: inline-block;
            margin-bottom: 20px;
        }
        h1 { font-size: 3em; margin: 20px 0; }
        .info-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(200px, 1fr));
            gap: 20px;
            margin-top: 30px;
        }
        .info-card {
            background: rgba(255, 255, 255, 0.1);
            padding: 20px;
            border-radius: 10px;
        }
    </style>
</head>
<body>
    <div class="container">
        <span class="status-badge">✅ PUBLIC ACCESS</span>
        <h1>Web Application 1</h1>
        <p>Cloudflare Tunnel経由でHTTPS公開されたパブリックサービス</p>
        <div class="info-grid">
            <div class="info-card">
                <h3>🌐 アクセス情報</h3>
                <p>ドメイン: web1.washo3.com</p>
                <p>プロトコル: HTTPS</p>
            </div>
            <div class="info-card">
                <h3>🛡️ セキュリティ</h3>
                <p>暗号化: TLS 1.3</p>
                <p>WAF: Cloudflare</p>
            </div>
            <div class="info-card">
                <h3>⚡ パフォーマンス</h3>
                <p>CDN: Cloudflare Edge</p>
                <p>HTTP/2: サポート</p>
            </div>
        </div>
    </div>
</body>
</html>
EOF
```

### 2-4: 起動と確認

```bash
docker-compose up -d
docker-compose ps
curl http://localhost:8081/health
```

---

## Phase 3: web-app2構築（パブリック）

### 3-1: Docker Compose設定

```bash
cd ~/homeserver/web-app2

cat > docker-compose.yml << 'EOF'
version: '3.8'

services:
  web-app2:
    image: httpd:alpine
    container_name: web-app2
    restart: unless-stopped
    ports:
      - "127.0.0.1:8082:80"
    volumes:
      - ./htdocs:/usr/local/apache2/htdocs:ro
    environment:
      - TZ=Asia/Tokyo
    logging:
      driver: "json-file"
      options:
        max-size: "10m"
        max-file: "3"

networks:
  default:
    name: web-app2-network
EOF
```

### 3-2: コンテンツ作成

```bash
mkdir -p htdocs
cat > htdocs/index.html << 'EOF'
<!DOCTYPE html>
<html lang="ja">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Web App 2 - Apache Server</title>
    <style>
        body {
            font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
            background: linear-gradient(135deg, #f093fb 0%, #f5576c 100%);
            color: white;
            min-height: 100vh;
            display: flex;
            align-items: center;
            justify-content: center;
            margin: 0;
            padding: 20px;
        }
        .container {
            max-width: 800px;
            background: rgba(255, 255, 255, 0.1);
            padding: 50px;
            border-radius: 20px;
            backdrop-filter: blur(15px);
            text-align: center;
        }
        .status-badge {
            background: #ff6b6b;
            color: white;
            padding: 10px 20px;
            border-radius: 25px;
            font-weight: bold;
        }
        .server-badge {
            background: #4ecdc4;
            color: white;
            padding: 5px 15px;
            border-radius: 15px;
            font-size: 0.9em;
            margin-left: 10px;
        }
        h1 { font-size: 3em; margin: 20px 0; }
    </style>
</head>
<body>
    <div class="container">
        <span class="status-badge">✅ PUBLIC ACCESS</span>
        <span class="server-badge">Apache HTTP Server</span>
        <h1>Web Application 2</h1>
        <p>Apache HTTPd上で動作するパブリックサービス</p>
    </div>
</body>
</html>
EOF

echo "healthy" > htdocs/health.txt
```

### 3-3: 起動と確認

```bash
docker-compose up -d
curl http://localhost:8082/health.txt
```

---

## Phase 4: Cloudflare Tunnel起動

### 4-1: Docker設定

```bash
cd ~/homeserver/cloudflare

cat > docker-compose.yml << 'EOF'
version: '3.8'

services:
  cloudflared:
    image: cloudflare/cloudflared:latest
    container_name: cloudflared-tunnel
    restart: unless-stopped
    command: tunnel --config /etc/cloudflared/config.yml run
    volumes:
      - ~/.cloudflared:/etc/cloudflared:ro
    network_mode: host
    logging:
      driver: "json-file"
      options:
        max-size: "10m"
        max-file: "3"

networks:
  default:
    name: cloudflare-network
EOF
```

### 4-2: 起動と確認

```bash
docker-compose up -d
docker-compose logs -f  # 「Connection registered」確認後 Ctrl+C

curl -I https://web1.washo3.com
curl -I https://web2.washo3.com
```

---

## Phase 5: Tailscale VPN環境構築

### 5-1: Tailscale初期設定

```bash
sudo tailscale up
tailscale status

TAILSCALE_IP=$(tailscale ip -4)
TAILSCALE_HOSTNAME=$(tailscale status --json | jq -r '.Self.HostName')
TAILSCALE_DOMAIN=$(tailscale status --json | jq -r '.MagicDNSSuffix')

cat > ~/homeserver/.tailscale-info << EOF
TAILSCALE_IP=$TAILSCALE_IP
TAILSCALE_HOSTNAME=$TAILSCALE_HOSTNAME
TAILSCALE_DOMAIN=$TAILSCALE_DOMAIN
TAILSCALE_FQDN=${TAILSCALE_HOSTNAME}${TAILSCALE_DOMAIN}
EOF
```

### 5-2: Tailscale管理コンソール設定

https://login.tailscale.com/admin で:
1. 「DNS」→「MagicDNS」: ON
2. 「HTTPS Certificates」: ON
3. Save

### 5-3: web-app3構築

```bash
cd ~/homeserver/web-app3

cat > docker-compose.yml << 'EOF'
version: '3.8'

services:
  web-app3:
    image: nginx:alpine
    container_name: web-app3
    restart: unless-stopped
    ports:
      - "127.0.0.1:8083:80"
    volumes:
      - ./html:/usr/share/nginx/html:ro
    environment:
      - TZ=Asia/Tokyo
    logging:
      driver: "json-file"
      options:
        max-size: "10m"
        max-file: "3"
    labels:
      - "com.example.access=vpn-only"

networks:
  default:
    name: web-app3-network
EOF
```

### 5-4: プライベートコンテンツ作成

```bash
mkdir -p html
cat > html/index.html << 'EOF'
<!DOCTYPE html>
<html lang="ja">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Web App 3 - Private Admin</title>
    <style>
        body {
            font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
            background: linear-gradient(135deg, #1a1a2e 0%, #16213e 50%, #0f3460 100%);
            color: #e0e0e0;
            min-height: 100vh;
            display: flex;
            align-items: center;
            justify-content: center;
            margin: 0;
            padding: 20px;
        }
        .container {
            max-width: 900px;
            background: rgba(255, 255, 255, 0.05);
            padding: 50px;
            border-radius: 20px;
            backdrop-filter: blur(15px);
            border: 1px solid rgba(255, 255, 255, 0.1);
        }
        .status-badge {
            background: #dc3545;
            color: white;
            padding: 10px 25px;
            border-radius: 25px;
            font-weight: bold;
            animation: pulse 2s infinite;
        }
        @keyframes pulse {
            0%, 100% { opacity: 1; }
            50% { opacity: 0.7; }
        }
        .lock-icon { font-size: 4em; text-align: center; margin-bottom: 20px; }
        h1 { font-size: 3em; margin: 20px 0; text-align: center; }
        .info-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(250px, 1fr));
            gap: 25px;
            margin: 30px 0;
        }
        .info-card {
            background: rgba(52, 152, 219, 0.15);
            padding: 25px;
            border-radius: 12px;
            border-left: 4px solid #3498db;
        }
        .info-card h3 { color: #3498db; margin-bottom: 15px; }
        .warning-box {
            background: rgba(231, 76, 60, 0.15);
            padding: 25px;
            border-radius: 10px;
            margin-top: 30px;
            border-left: 4px solid #e74c3c;
        }
        .warning-box h3 { color: #e74c3c; margin-bottom: 15px; }
    </style>
</head>
<body>
    <div class="container">
        <div class="lock-icon">🔐</div>
        <span class="status-badge">PRIVATE ACCESS ONLY</span>
        <h1>Web Application 3</h1>
        <p style="text-align: center; font-size: 1.2em;">
            管理者専用ダッシュボード - Tailscale VPN経由でのみアクセス可能
        </p>
        <div class="info-grid">
            <div class="info-card">
                <h3>🌐 アクセス情報</h3>
                <p><strong>ドメイン:</strong> web3.washo3.com</p>
                <p><strong>プロトコル:</strong> HTTPS</p>
            </div>
            <div class="info-card">
                <h3>🔒 セキュリティ</h3>
                <p><strong>VPN:</strong> WireGuard</p>
                <p><strong>認証:</strong> デバイス単位</p>
            </div>
            <div class="info-card">
                <h3>🛡️ 保護機能</h3>
                <p><strong>外部遮断:</strong> インターネット直接アクセス不可</p>
            </div>
        </div>
        <div class="warning-box">
            <h3>⚠️ セキュリティ警告</h3>
            <p>このページはTailscale VPN経由でのみアクセス可能です。</p>
        </div>
    </div>
</body>
</html>
EOF
```

### 5-5: Tailscale Serve公開

```bash
docker-compose up -d
sudo tailscale serve --bg --https=443 http://localhost:8083
sudo tailscale serve status
```

---

## Phase 6: Pi-hole構築

### 6-1: Docker設定

**重要変更点（移行時）:**
- DNSポートを`0.0.0.0:53`に変更（ローカルネットワーク全体でアクセス可能）
- CloudflaredをDoH（DNS over HTTPS）アップストリームとして統合
- Webポートを`8053`に変更

```bash
cd ~/homeserver/pihole

cat > docker-compose.yml << 'EOF'
version: "3.8"

services:
  cloudflared:
    container_name: cloudflared
    image: cloudflare/cloudflared:latest
    command: >
      proxy-dns
      --address 0.0.0.0
      --port 5053
      --upstream https://1.1.1.1/dns-query
      --upstream https://1.0.0.1/dns-query
    restart: unless-stopped
    networks:
      - dnsnet
    logging:
      driver: "json-file"
      options:
        max-size: "10m"
        max-file: "3"

  pihole:
    container_name: pihole
    image: pihole/pihole:latest
    restart: unless-stopped
    ports:
      - "0.0.0.0:53:53/tcp"
      - "0.0.0.0:53:53/udp"
      - "8053:80/tcp"
    environment:
      TZ: "Asia/Tokyo"
      DNSMASQ_LISTENING: "all"
      FTLCONF_DNS_UPSTREAMS: "cloudflared#5053"
      FTLCONF_LOCAL_NETWORK: "192.168.1.0/24"
      FTLCONF_webserver_api_password: "ChangeThisSecurePassword123!"
      FTLCONF_LOCAL_IPV4: "127.0.0.1"
      VIRTUAL_HOST: "pihole.washo3.com"
    volumes:
      - ./etc-pihole:/etc/pihole
      - ./etc-dnsmasq.d:/etc/dnsmasq.d
    depends_on:
      - cloudflared
    networks:
      - dnsnet
    logging:
      driver: "json-file"
      options:
        max-size: "10m"
        max-file: "3"

networks:
  dnsnet:
    driver: bridge
EOF
```

### 6-1-2: カスタムdnsmasq設定

```bash
cat > etc-dnsmasq.d/99-custom.conf << 'EOF'
strict-order
localnet=192.168.1.0/24
server=/168.192.in-addr.arpa/192.168.1.1
listen-address=0.0.0.0
EOF
```

### 6-2: 起動

```bash
docker-compose up -d
docker-compose logs -f  # 「FTL started!」確認後 Ctrl+C
open http://localhost:8053/admin
```

**注意:** DNSポート53は特権ポートのため、macOSでは`sudo`が必要な場合があります。OrbStack環境では通常問題ありませんが、エラーが出る場合は権限を確認してください。

### 6-3: ローカルDNSレコード設定

Pi-hole管理画面（Local DNS → DNS Records）で追加:
- `web1.washo3.com` → `127.0.0.1`
- `web2.washo3.com` → `127.0.0.1`
- `web3.washo3.com` → `<TAILSCALE_IP>`
- `pihole.washo3.com` → `<TAILSCALE_IP>`

### 6-4: Pi-holeのTailscale公開

```bash
sudo tailscale serve --bg --https=8085 http://localhost:8053
```

### 6-5: macOS DNS設定

**変更点:** Pi-holeが直接`0.0.0.0:53`でリスニングしているため、macOSのDNS設定を直接Pi-holeを指すように変更。

```bash
# 現在のDNS設定をバックアップ
networksetup -getdnsservers Wi-Fi > ~/homeserver/.dns-backup.txt

# Pi-holeコンテナのIPアドレスを取得（OrbStack環境）
PIHOLE_IP=$(docker inspect pihole | grep -i "ipaddress" | head -1 | awk '{print $2}' | tr -d '",')

# macOSのDNS設定をPi-holeに変更
sudo networksetup -setdnsservers Wi-Fi $PIHOLE_IP 8.8.8.8

# DNSキャッシュをクリア
sudo dscacheutil -flushcache
sudo killall -HUP mDNSResponder

# 動作確認
dig @$PIHOLE_IP google.com
```

**代替案（dnsmasq経由）:**
ローカルでdnsmasqを経由させたい場合：

```bash
brew install dnsmasq

cat > /usr/local/etc/dnsmasq.conf << 'EOF'
server=127.0.0.1#53
cache-size=1000
EOF

sudo brew services start dnsmasq
sudo networksetup -setdnsservers Wi-Fi 127.0.0.1 8.8.8.8
```

---

## Phase 7: 統合管理システム

### 7-1: manage.sh作成

```bash
cat > ~/homeserver/manage.sh << 'EOF'
#!/bin/bash

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

print_header() {
    echo -e "${BLUE}╔══════════════════════════════════════╗${NC}"
    echo -e "${BLUE}║${NC} $1"
    echo -e "${BLUE}╚══════════════════════════════════════╝${NC}"
}

print_success() { echo -e "${GREEN}✅ $1${NC}"; }
print_error() { echo -e "${RED}❌ $1${NC}"; }
print_info() { echo -e "${BLUE}ℹ️  $1${NC}"; }

start_service() {
    local service=$1
    echo -e "${BLUE}🚀 Starting $service...${NC}"
    cd "$SCRIPT_DIR/$service" && docker-compose up -d
    [ $? -eq 0 ] && print_success "$service started" || print_error "Failed to start $service"
}

stop_service() {
    local service=$1
    echo -e "${YELLOW}🛑 Stopping $service...${NC}"
    cd "$SCRIPT_DIR/$service" && docker-compose down
    [ $? -eq 0 ] && print_success "$service stopped" || print_error "Failed to stop $service"
}

case "$1" in
    start)
        print_header "Starting All Services"
        start_service "web-app1"
        start_service "web-app2"
        start_service "cloudflare"
        start_service "web-app3"
        start_service "pihole"
        print_info "Configuring Tailscale Serve..."
        sudo tailscale serve --bg --https=443 http://localhost:8083
        sudo tailscale serve --bg --https=8085 http://localhost:8053
        print_success "All services started"
        ;;
    stop)
        print_header "Stopping All Services"
        stop_service "web-app1"
        stop_service "web-app2"
        stop_service "web-app3"
        stop_service "pihole"
        stop_service "cloudflare"
        print_success "All services stopped"
        ;;
    restart)
        print_header "Restarting All Services"
        $0 stop
        sleep 5
        $0 start
        ;;
    status)
        print_header "System Status"
        echo -e "${BLUE}📦 Docker Containers:${NC}"
        docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" | grep -E "web-app|pihole|cloudflared"
        echo ""
        echo -e "${BLUE}🏠 Local Tests:${NC}"
        for port in 8081 8082 8083 8053; do
            curl -s -o /dev/null -w "localhost:$port: HTTP %{http_code}\n" http://localhost:$port 2>/dev/null || echo "localhost:$port: Failed"
        done
        echo ""
        echo -e "${BLUE}🔗 Tailscale:${NC}"
        tailscale status | head -3
        ;;
    test)
        print_header "System Test"
        RUNNING=$(docker ps --format "{{.Names}}" | grep -E "web-app|pihole|cloudflared" | wc -l)
        [ "$RUNNING" -ge 6 ] && print_success "All containers running ($RUNNING/6)" || print_error "Some down ($RUNNING/6)"
        ;;
    logs)
        [ -z "$2" ] && echo "Usage: $0 logs <service>" && exit 1
        cd "$SCRIPT_DIR/$2" && docker-compose logs -f --tail=50
        ;;
    backup)
        print_header "Creating Backup"
        BACKUP_DIR="$SCRIPT_DIR/backups/$(date +%Y%m%d_%H%M%S)"
        mkdir -p "$BACKUP_DIR"
        for svc in web-app1 web-app2 web-app3 pihole cloudflare; do
            [ -d "$SCRIPT_DIR/$svc" ] && cp -r "$SCRIPT_DIR/$svc" "$BACKUP_DIR/"
        done
        cp ~/.cloudflared/config.yml "$BACKUP_DIR/" 2>/dev/null
        print_success "Backup: $BACKUP_DIR"
        ;;
    *)
        echo "Usage: $0 {start|stop|restart|status|test|logs <svc>|backup}"
        ;;
esac
EOF

chmod +x ~/homeserver/manage.sh
```

### 7-2: エイリアス設定

```bash
cat >> ~/.zshrc << 'EOF'

# Homeserver管理
alias hs='~/homeserver/manage.sh'
alias hs-start='~/homeserver/manage.sh start'
alias hs-stop='~/homeserver/manage.sh stop'
alias hs-status='~/homeserver/manage.sh status'
alias hs-test='~/homeserver/manage.sh test'
EOF

source ~/.zshrc
```

### 7-3: 自動起動設定

```bash
cat > ~/Library/LaunchAgents/com.homeserver.autostart.plist << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.homeserver.autostart</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>-c</string>
        <string>sleep 60 && $HOME/homeserver/manage.sh start</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
</dict>
</plist>
EOF

launchctl load ~/Library/LaunchAgents/com.homeserver.autostart.plist
```

---

## Phase 8: 最終確認

```bash
hs start
hs status
hs test

# 外部アクセス確認
curl -I https://web1.washo3.com
curl -I https://web2.washo3.com

# セキュリティ確認（外部ポートなし）
sudo lsof -iTCP -sTCP:LISTEN -n -P | grep -v "127.0.0.1"
docker ps --format "table {{.Names}}\t{{.Ports}}"
```

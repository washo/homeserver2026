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
        TS="/Applications/Tailscale.app/Contents/MacOS/Tailscale"
        $TS serve --bg --https=443 http://localhost:8083 2>/dev/null
        $TS serve --bg --https=8085 http://localhost:8085 2>/dev/null
        print_success "All services started"
        echo ""
        print_info "Access URLs:"
        echo -e "  🌐 ${GREEN}https://web1.washo3.com${NC} (Public)"
        echo -e "  🌐 ${GREEN}https://web2.washo3.com${NC} (Public)"
        TS="/Applications/Tailscale.app/Contents/MacOS/Tailscale"
        FQDN=$($TS status --json 2>/dev/null | jq -r '.Self.HostName + "." + .Self.MagicDNSSuffix' 2>/dev/null || echo "macstudio-3.tail62572.ts.net")
        echo -e "  🔒 ${YELLOW}https://${FQDN}${NC} (Private - VPN Required)"
        echo -e "  🛡️  ${BLUE}http://localhost:8085/admin${NC} (Pi-hole Local)"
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
        echo ""
        echo -e "${BLUE}📦 Docker Containers:${NC}"
        docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" | grep -E "web-app|pihole|cloudflared" || echo "No containers running"
        echo ""
        echo -e "${BLUE}🏠 Local Service Tests:${NC}"
        for port in 8081 8082 8083 8085; do
            curl -s -o /dev/null -w "localhost:$port: HTTP %{http_code}\n" http://localhost:$port 2>/dev/null || echo "localhost:$port: Failed"
        done
        echo ""
        echo -e "${BLUE}🌐 Public Service Tests:${NC}"
        curl -s -o /dev/null -w "web1.washo3.com: HTTP %{http_code}\n" https://web1.washo3.com 2>/dev/null || echo "web1.washo3.com: Failed"
        curl -s -o /dev/null -w "web2.washo3.com: HTTP %{http_code}\n" https://web2.washo3.com 2>/dev/null || echo "web2.washo3.com: Failed"
        echo ""
        echo -e "${BLUE}🔗 Tailscale Network:${NC}"
        TS="/Applications/Tailscale.app/Contents/MacOS/Tailscale"
        $TS status 2>/dev/null | head -3 || echo "Tailscale not connected"
        ;;
    test)
        print_header "Comprehensive System Test"
        RUNNING=$(docker ps --format "{{.Names}}" | grep -E "web-app|pihole|cloudflared" | wc -l | tr -d ' ')
        if [ "$RUNNING" -ge 5 ]; then
            print_success "All containers running ($RUNNING/5)"
        else
            print_error "Some containers may be down ($RUNNING/5)"
        fi
        echo ""
        echo -e "${BLUE}2. Public HTTPS Access Test${NC}"
        for domain in web1.washo3.com web2.washo3.com; do
            if curl -s -o /dev/null -w "%{http_code}" https://$domain | grep -q "200"; then
                print_success "$domain: HTTPS OK"
            else
                print_error "$domain: HTTPS Failed"
            fi
        done
        echo ""
        echo -e "${BLUE}3. Tailscale VPN Test${NC}"
        TS="/Applications/Tailscale.app/Contents/MacOS/Tailscale"
        if $TS status >/dev/null 2>&1; then
            print_success "Tailscale VPN: Connected"
        else
            print_error "Tailscale VPN: Disconnected"
        fi
        ;;
    logs)
        SERVICE=$2
        if [ -z "$SERVICE" ]; then
            print_error "Service name required"
            echo "Usage: $0 logs [web-app1|web-app2|web-app3|pihole|cloudflare]"
            exit 1
        fi
        print_header "Logs for $SERVICE"
        cd "$SCRIPT_DIR/$SERVICE" && docker-compose logs -f --tail=50
        ;;
    backup)
        print_header "Creating Configuration Backup"
        BACKUP_DIR="$SCRIPT_DIR/backups/$(date +%Y%m%d_%H%M%S)"
        mkdir -p "$BACKUP_DIR"
        for svc in web-app1 web-app2 web-app3 pihole cloudflare; do
            [ -d "$SCRIPT_DIR/$svc" ] && cp -r "$SCRIPT_DIR/$svc" "$BACKUP_DIR/" 2>/dev/null
        done
        cp ~/.cloudflared/config.yml "$BACKUP_DIR/cloudflare-config.yml" 2>/dev/null
        print_success "Backup created: $BACKUP_DIR"
        ;;
    *)
        echo -e "${BLUE}Homeserver Management Script${NC}"
        echo ""
        echo "Usage: $0 {command}"
        echo ""
        echo -e "${GREEN}Main Commands:${NC}"
        echo "  start       - Start all services"
        echo "  stop        - Stop all services"
        echo "  restart     - Restart all services"
        echo "  status      - Show system status"
        echo "  test        - Run comprehensive tests"
        echo ""
        echo -e "${YELLOW}Utility Commands:${NC}"
        echo "  logs <svc>  - Show logs for specific service"
        echo "  backup      - Create configuration backup"
        ;;
esac

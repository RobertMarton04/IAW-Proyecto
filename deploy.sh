#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Ejecuta este script como root o con sudo: sudo bash $0" >&2
  exit 1
fi

# shellcheck disable=SC1091
source /etc/os-release
OS_ID="${ID:-}"
CODENAME="${VERSION_CODENAME:-}"

case "$OS_ID" in
  ubuntu|debian) ;;
  *)
    echo "Este script está pensado para Ubuntu o Debian (detectado: $OS_ID)." >&2
    exit 1
    ;;
esac

export DEBIAN_FRONTEND=noninteractive

# 1. Actualizar e instalar utilidades web, de red y OpenSSL
apt-get update -y
apt-get install -y \
  ca-certificates \
  curl \
  wget \
  gnupg \
  lsb-release \
  jq \
  unzip \
  htop \
  dnsutils \
  net-tools \
  openssl

# 2. Instalar Docker CE y Docker Compose v2 desde repositorio oficial
if ! command -v docker >/dev/null 2>&1; then
  for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do
    apt-get remove -y "$pkg" >/dev/null 2>&1 || true
  done

  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL "https://download.docker.com/linux/${OS_ID}/gpg" -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc

  cat >/etc/apt/sources.list.d/docker.list <<EOF
deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${OS_ID} ${CODENAME} stable
EOF

  apt-get update -y
  apt-get install -y \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin
fi

systemctl enable --now docker

if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
  usermod -aG docker "${SUDO_USER}"
fi

# 3. Detectar IP pública actual (o local si no hay salida externa)
PUBLIC_IP="$(curl -4fsS --max-time 4 https://checkip.amazonaws.com 2>/dev/null || curl -4fsS --max-time 4 https://ifconfig.me 2>/dev/null || hostname -I | awk '{print $1}')"
PRESTASHOP_HOST="prestashop.${PUBLIC_IP}.nip.io"
NEXTCLOUD_HOST="nextcloud.${PUBLIC_IP}.nip.io"
GHOST_HOST="ghost.${PUBLIC_IP}.nip.io"
DEFAULT_TRUSTED_PROXIES="172.16.0.0/12,10.0.0.0/8,192.168.0.0/16"

# 4. Directorio de trabajo y variables (.env)
APP_DIR="/opt/web-stack"
mkdir -p "$APP_DIR/certs"
cd "$APP_DIR"

if [[ ! -f .env ]]; then
  cat <<EOF > .env
PUBLIC_IP=${PUBLIC_IP}
PRESTASHOP_HOST=${PRESTASHOP_HOST}
NEXTCLOUD_HOST=${NEXTCLOUD_HOST}
GHOST_HOST=${GHOST_HOST}
TRUSTED_PROXIES=${DEFAULT_TRUSTED_PROXIES}
MARIADB_ROOT_PASSWORD=cambiar_root_pass_seguro
MARIADB_DATABASE=ghost_db
MARIADB_USER=ghost_user
MARIADB_PASSWORD=cambiar_ghost_pass
NEXTCLOUD_DB_NAME=nextcloud_db
NEXTCLOUD_DB_USER=nextcloud_user
NEXTCLOUD_DB_PASSWORD=cambiar_nextcloud_pass
PRESTASHOP_DB_NAME=prestashop_db
PRESTASHOP_DB_USER=prestashop_user
PRESTASHOP_DB_PASSWORD=cambiar_prestashop_pass

# --- Configuración SMTP opcional para Ghost (ej. Brevo para correos @alu.edu.gva.es) ---
# GHOST_MAIL_FROM='Ghost Clase' <tu_usuario@alu.edu.gva.es>
# GHOST_MAIL_HOST=smtp-relay.brevo.com
# GHOST_MAIL_PORT=587
# GHOST_MAIL_SECURE=false
# GHOST_MAIL_USER=TU_SMTP_LOGIN_DE_BREVO
# GHOST_MAIL_PASS=TU_CLAVE_SMTP_DE_BREVO
EOF
  chmod 600 .env
else
  sed -i "s|^PUBLIC_IP=.*|PUBLIC_IP=${PUBLIC_IP}|" .env
  sed -i "s|^PRESTASHOP_HOST=.*|PRESTASHOP_HOST=${PRESTASHOP_HOST}|" .env
  sed -i "s|^NEXTCLOUD_HOST=.*|NEXTCLOUD_HOST=${NEXTCLOUD_HOST}|" .env
  if grep -q "^GHOST_HOST=" .env; then
    sed -i "s|^GHOST_HOST=.*|GHOST_HOST=${GHOST_HOST}|" .env
  else
    echo "GHOST_HOST=${GHOST_HOST}" >> .env
  fi
  if ! grep -q "^TRUSTED_PROXIES=" .env; then
    echo "TRUSTED_PROXIES=${DEFAULT_TRUSTED_PROXIES}" >> .env
  fi
  chmod 600 .env
fi

# shellcheck disable=SC1091
set -a
source .env
set +a

# 5. Generar certificado SSL autofirmado para *.nip.io y los subdominios actuales
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout "$APP_DIR/certs/selfsigned.key" \
  -out "$APP_DIR/certs/selfsigned.crt" \
  -subj "/C=ES/ST=Valencia/L=Valencia/O=WebStack/CN=*.${PUBLIC_IP}.nip.io" \
  -addext "subjectAltName=DNS:${PRESTASHOP_HOST},DNS:${NEXTCLOUD_HOST},DNS:${GHOST_HOST},DNS:*.${PUBLIC_IP}.nip.io,IP:${PUBLIC_IP}" >/dev/null 2>&1
chmod 600 "$APP_DIR/certs/selfsigned.key"

# 6. Script SQL inicial de MariaDB (se ejecuta al crear db_data por primera vez)
cat <<EOF > init-db.sql
CREATE DATABASE IF NOT EXISTS \`${MARIADB_DATABASE}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${MARIADB_USER}'@'%' IDENTIFIED BY '${MARIADB_PASSWORD}';
GRANT ALL PRIVILEGES ON \`${MARIADB_DATABASE}\`.* TO '${MARIADB_USER}'@'%';

CREATE DATABASE IF NOT EXISTS \`${NEXTCLOUD_DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${NEXTCLOUD_DB_USER}'@'%' IDENTIFIED BY '${NEXTCLOUD_DB_PASSWORD}';
GRANT ALL PRIVILEGES ON \`${NEXTCLOUD_DB_NAME}\`.* TO '${NEXTCLOUD_DB_USER}'@'%';

CREATE DATABASE IF NOT EXISTS \`${PRESTASHOP_DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${PRESTASHOP_DB_USER}'@'%' IDENTIFIED BY '${PRESTASHOP_DB_PASSWORD}';
GRANT ALL PRIVILEGES ON \`${PRESTASHOP_DB_NAME}\`.* TO '${PRESTASHOP_DB_USER}'@'%';

FLUSH PRIVILEGES;
EOF

# 7. Configuracion de Nginx con redireccion HTTP -> HTTPS y SSL en puerto 443
cat <<EOF > nginx.conf
events {}

http {
    client_max_body_size 10G;

    ssl_certificate     /etc/nginx/certs/selfsigned.crt;
    ssl_certificate_key /etc/nginx/certs/selfsigned.key;
    ssl_protocols       TLSv1.2 TLSv1.3;
    ssl_ciphers         HIGH:!aNULL:!MD5;

    # Redireccionar todo HTTP (80) a HTTPS (443)
    server {
        listen 80;
        server_name ${PRESTASHOP_HOST} ${NEXTCLOUD_HOST} ${GHOST_HOST};
        return 301 https://\$host\$request_uri;
    }

    server {
        listen 443 ssl;
        server_name ${PRESTASHOP_HOST};

        location / {
            proxy_pass http://prestashop:80;
            proxy_set_header Host \$host;
            proxy_set_header X-Real-IP \$remote_addr;
            proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto https;
            proxy_set_header X-Forwarded-Port 443;
        }
    }

    server {
        listen 443 ssl;
        server_name ${NEXTCLOUD_HOST};

        location / {
            proxy_pass http://nextcloud:80;
            proxy_set_header Host \$host;
            proxy_set_header X-Real-IP \$remote_addr;
            proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto https;
            proxy_set_header X-Forwarded-Port 443;
        }
    }

    server {
        listen 443 ssl;
        server_name ${GHOST_HOST};

        location / {
            proxy_pass http://ghost:2368;
            proxy_set_header Host \$host;
            proxy_set_header X-Real-IP \$remote_addr;
            proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto https;
            proxy_set_header X-Forwarded-Port 443;
        }
    }

    server {
        listen 80 default_server;
        listen 443 ssl default_server;
        server_name _;
        return 444;
    }
}
EOF

# 8. Docker Compose (puertos 80 y 443 + montaje de certificados + SMTP comentado)
cat <<'EOF' > docker-compose.yml
services:
  db:
    image: mariadb:lts
    container_name: mariadb
    restart: unless-stopped
    environment:
      MARIADB_ROOT_PASSWORD: ${MARIADB_ROOT_PASSWORD}
      MARIADB_DATABASE: ${MARIADB_DATABASE}
      MARIADB_USER: ${MARIADB_USER}
      MARIADB_PASSWORD: ${MARIADB_PASSWORD}
    volumes:
      - "db_data:/var/lib/mysql"
      - "./init-db.sql:/docker-entrypoint-initdb.d/init-db.sql:ro"
    networks:
      - app_net
    healthcheck:
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 10s
      timeout: 5s
      retries: 10

  nginx:
    image: nginx:latest
    container_name: nginx-proxy
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - "./nginx.conf:/etc/nginx/nginx.conf:ro"
      - "./certs:/etc/nginx/certs:ro"
    networks:
      - app_net
    depends_on:
      - ghost
      - nextcloud
      - prestashop

  ghost:
    image: ghost:latest
    container_name: ghost
    restart: unless-stopped
    expose:
      - "2368"
    volumes:
      - "ghost_data:/var/lib/ghost/content"
    environment:
      url: "https://${GHOST_HOST}"
      database__client: "mysql2"
      database__connection__host: "db"
      database__connection__port: "3306"
      database__connection__user: "${MARIADB_USER}"
      database__connection__password: "${MARIADB_PASSWORD}"
      database__connection__database: "${MARIADB_DATABASE}"
      # Descomentar para habilitar envío de correos/invitaciones en Ghost (configurar en .env):
      # mail__transport: "SMTP"
      # mail__from: "${GHOST_MAIL_FROM}"
      # mail__options__host: "${GHOST_MAIL_HOST}"
      # mail__options__port: "${GHOST_MAIL_PORT}"
      # mail__options__secure: "${GHOST_MAIL_SECURE}"
      # mail__options__auth__user: "${GHOST_MAIL_USER}"
      # mail__options__auth__pass: "${GHOST_MAIL_PASS}"
    networks:
      - app_net
    depends_on:
      db:
        condition: service_healthy

  nextcloud:
    image: nextcloud:latest
    container_name: nextcloud
    restart: unless-stopped
    expose:
      - "80"
    volumes:
      - "nextcloud_data:/var/www/html"
    environment:
      NEXTCLOUD_TRUSTED_DOMAINS: "*.nip.io * localhost"
      NEXTCLOUD_TRUSTED_PROXIES: "${TRUSTED_PROXIES}"
      OVERWRITECLIURL: "https://${NEXTCLOUD_HOST}"
      OVERWRITEPROTOCOL: "https"
      MYSQL_HOST: "db"
      MYSQL_DATABASE: "${NEXTCLOUD_DB_NAME}"
      MYSQL_USER: "${NEXTCLOUD_DB_USER}"
      MYSQL_PASSWORD: "${NEXTCLOUD_DB_PASSWORD}"
    networks:
      - app_net
    depends_on:
      db:
        condition: service_healthy

  prestashop:
    image: prestashop/prestashop:latest
    container_name: prestashop
    restart: unless-stopped
    expose:
      - "80"
    volumes:
      - "prestashop_data:/var/www/html"
    environment:
      PS_DEV_MODE: "0"
      PS_TRUSTED_PROXIES: "${TRUSTED_PROXIES}"
      DB_SERVER: "db"
      DB_NAME: "${PRESTASHOP_DB_NAME}"
      DB_USER: "${PRESTASHOP_DB_USER}"
      DB_PASSWD: "${PRESTASHOP_DB_PASSWORD}"
    networks:
      - app_net
    depends_on:
      db:
        condition: service_healthy

networks:
  app_net:
    driver: bridge

volumes:
  db_data:
  ghost_data:
  nextcloud_data:
  prestashop_data:
EOF

# 9. Levantar base de datos y asegurar bases de datos/usuarios de todas las apps
docker compose up -d db
until [[ "$(docker inspect -f '{{.State.Health.Status}}' mariadb 2>/dev/null || true)" == "healthy" ]]; do
  sleep 2
done

docker compose exec -T db mariadb -u root -p"${MARIADB_ROOT_PASSWORD}" -e "
  CREATE DATABASE IF NOT EXISTS \`${MARIADB_DATABASE}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
  CREATE USER IF NOT EXISTS '${MARIADB_USER}'@'%' IDENTIFIED BY '${MARIADB_PASSWORD}';
  ALTER USER '${MARIADB_USER}'@'%' IDENTIFIED BY '${MARIADB_PASSWORD}';
  GRANT ALL PRIVILEGES ON \`${MARIADB_DATABASE}\`.* TO '${MARIADB_USER}'@'%';

  CREATE DATABASE IF NOT EXISTS \`${NEXTCLOUD_DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
  CREATE USER IF NOT EXISTS '${NEXTCLOUD_DB_USER}'@'%' IDENTIFIED BY '${NEXTCLOUD_DB_PASSWORD}';
  ALTER USER '${NEXTCLOUD_DB_USER}'@'%' IDENTIFIED BY '${NEXTCLOUD_DB_PASSWORD}';
  GRANT ALL PRIVILEGES ON \`${NEXTCLOUD_DB_NAME}\`.* TO '${NEXTCLOUD_DB_USER}'@'%';

  CREATE DATABASE IF NOT EXISTS \`${PRESTASHOP_DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
  CREATE USER IF NOT EXISTS '${PRESTASHOP_DB_USER}'@'%' IDENTIFIED BY '${PRESTASHOP_DB_PASSWORD}';
  ALTER USER '${PRESTASHOP_DB_USER}'@'%' IDENTIFIED BY '${PRESTASHOP_DB_PASSWORD}';
  GRANT ALL PRIVILEGES ON \`${PRESTASHOP_DB_NAME}\`.* TO '${PRESTASHOP_DB_USER}'@'%';

  FLUSH PRIVILEGES;
"

# Levantar el resto de servicios y recrear si cambió el entorno
docker compose up -d --remove-orphans --force-recreate ghost nextcloud prestashop nginx
docker compose exec -T nginx nginx -s reload 2>/dev/null || true

# Configurar Apache en PrestaShop para detectar HTTPS desde proxy inverso
docker compose exec -T prestashop sh -c '
  a2enmod setenvif headers >/dev/null 2>&1 || true
  printf "SetEnvIf X-Forwarded-Proto \"^https$\" HTTPS=on\n" > /etc/apache2/conf-available/proxy-https.conf
  printf "ServerName localhost\n" > /etc/apache2/conf-available/servername.conf
  a2enconf proxy-https servername >/dev/null 2>&1 || true
  apache2ctl graceful
' >/dev/null 2>&1 || true

# 10. Actualizar Nextcloud a HTTPS y dominio actual si ya estaba instalado
if docker compose exec -T nextcloud test -f /var/www/html/config/config.php 2>/dev/null; then
  docker compose exec -T -u www-data nextcloud php occ config:system:set trusted_domains 0 --value="*.nip.io" >/dev/null 2>&1 || true
  docker compose exec -T -u www-data nextcloud php occ config:system:set trusted_domains 1 --value="${NEXTCLOUD_HOST}" >/dev/null 2>&1 || true
  docker compose exec -T -u www-data nextcloud php occ config:system:set overwrite.cli.url --value="https://${NEXTCLOUD_HOST}" >/dev/null 2>&1 || true
  docker compose exec -T -u www-data nextcloud php occ config:system:set overwriteprotocol --value="https" >/dev/null 2>&1 || true
fi

# 11. Actualizar PrestaShop a HTTPS y dominio actual si ya estaba instalado
SHOP_URL_TABLE="$(docker compose exec -T db mariadb -N -s -u"${PRESTASHOP_DB_USER}" -p"${PRESTASHOP_DB_PASSWORD}" -e "SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA='${PRESTASHOP_DB_NAME}' AND TABLE_NAME LIKE '%shop_url' LIMIT 1;" 2>/dev/null || true)"
if [[ -n "${SHOP_URL_TABLE}" ]]; then
  PREFIX="${SHOP_URL_TABLE%shop_url}"
  docker compose exec -T db mariadb -u"${PRESTASHOP_DB_USER}" -p"${PRESTASHOP_DB_PASSWORD}" "${PRESTASHOP_DB_NAME}" -e "
    UPDATE \`${PREFIX}shop_url\` SET domain='${PRESTASHOP_HOST}', domain_ssl='${PRESTASHOP_HOST}', physical_uri='/';
    UPDATE \`${PREFIX}configuration\` SET value='${PRESTASHOP_HOST}' WHERE name IN ('PS_SHOP_DOMAIN','PS_SHOP_DOMAIN_SSL');
    UPDATE \`${PREFIX}configuration\` SET value='1' WHERE name IN ('PS_SSL_ENABLED','PS_SSL_ENABLED_EVERYWHERE');
  " >/dev/null 2>&1 || true
fi
docker compose exec -T prestashop rm -rf /var/www/html/var/cache/prod/* /var/www/html/var/cache/dev/* 2>/dev/null || true

echo "Stack desplegado con HTTPS:"
echo "  - PrestaShop: https://${PRESTASHOP_HOST}/"
echo "  - Nextcloud:  https://${NEXTCLOUD_HOST}/"
echo "  - Ghost:      https://${GHOST_HOST}/ (Admin: https://${GHOST_HOST}/ghost/)"

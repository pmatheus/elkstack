#!/usr/bin/env bash
set -euo pipefail

# --- CONFIGURAÇÕES PADRÃO ---
DEFAULT_STACK_VERSION="9.6.0"
DEFAULT_CLUSTER_NAME="mme-forensics"

CLEAN=0
FLEET_ARG=""

usage() {
    cat <<EOF
Uso: ./bootstrap.sh [OPÇÕES]

Opções:
  --fleet, --with-fleet         Habilita o Fleet Server (Elasticsearch + Kibana + Fleet)
  --no-fleet, --without-fleet   Desabilita o Fleet Server (somente Elasticsearch + Kibana)
  --clean                       Remove volumes e certificados anteriores antes de iniciar
  -h, --help                    Exibe esta ajuda

Variáveis de ambiente:
  ENABLE_FLEET=true|false       Alternativa às flags --fleet / --no-fleet (padrão: true em novo .env)

Exemplos:
  ./bootstrap.sh                   # Inicia Elasticsearch + Kibana + Fleet Server (ou preserva .env)
  ./bootstrap.sh --no-fleet        # Inicia somente Elasticsearch + Kibana
  ./bootstrap.sh --fleet           # Habilita e inicia o Fleet Server
  ./bootstrap.sh --clean --no-fleet
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --fleet|--with-fleet)
            FLEET_ARG="true"
            shift
            ;;
        --no-fleet|--without-fleet)
            FLEET_ARG="false"
            shift
            ;;
        --clean)
            CLEAN=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Opção desconhecida: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

# Precedência para Fleet: flag CLI > variável ENABLE_FLEET > .env existente > padrão (true)
if [[ -z "$FLEET_ARG" && -n "${ENABLE_FLEET:-}" ]]; then
    case "$(printf '%s' "$ENABLE_FLEET" | tr '[:upper:]' '[:lower:]')" in
        1|true|yes|on) FLEET_ARG="true" ;;
        0|false|no|off) FLEET_ARG="false" ;;
        *)
            echo "Valor inválido para ENABLE_FLEET: '$ENABLE_FLEET' (use true ou false)" >&2
            exit 1
            ;;
    esac
fi

# --- DESCOBERTA DE IP ---
detect_host_ip() {
    local ip=""
    if command -v ip >/dev/null 2>&1; then
        ip=$(ip route get 1.1.1.1 2>/dev/null | awk '/src/ {for(i=1;i<=NF;i++) if($i=="src") {print $(i+1); exit}}' || true)
    fi
    if [[ -z "$ip" ]] && command -v hostname >/dev/null 2>&1; then
        ip=$(hostname -I 2>/dev/null | awk '{print $1}' || true)
    fi
    if [[ -z "$ip" ]] && command -v ipconfig >/dev/null 2>&1; then
        ip=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)
    fi
    if [[ -z "$ip" ]]; then
        ip="127.0.0.1"
    fi
    printf '%s' "$ip"
}

generate_password() {
    local raw
    raw=$(openssl rand -base64 24 | tr -dc 'a-zA-Z0-9')
    printf '%s' "${raw:0:16}"
}

set_env_var() {
    local key="$1"
    local val="$2"
    local file=".env"
    local tmp
    tmp=$(mktemp)
    awk -v k="$key" -v v="$val" '
        BEGIN { found = 0 }
        $0 ~ ("^" k "=") { print k "=" v; found = 1; next }
        { print }
        END { if (!found) print k "=" v }
    ' "$file" > "$tmp"
    mv "$tmp" "$file"
}

get_env_var() {
    local key="$1"
    awk -F= -v k="$key" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' .env
}

HOST_IP=$(detect_host_ip)

echo "---[ ELK Stack Bootstrap ]---"
echo "IP Detectado: $HOST_IP"

# --- GERAÇÃO / ATUALIZAÇÃO DO .env ---
if [[ ! -f .env ]]; then
    echo "Criando arquivo .env com configurações seguras..."
    ELASTIC_PASSWORD=$(generate_password)
    KIBANA_PASSWORD=$(generate_password)
    ENCRYPTION_KEY=$(openssl rand -base64 32)
    if [[ "$FLEET_ARG" == "false" ]]; then
        COMPOSE_PROFILES_VAL=""
    else
        COMPOSE_PROFILES_VAL="fleet"
    fi

    cat <<EOF > .env
STACK_VERSION=$DEFAULT_STACK_VERSION
CLUSTER_NAME=$DEFAULT_CLUSTER_NAME
LICENSE=basic
COMPOSE_PROFILES=$COMPOSE_PROFILES_VAL
ES_PORT=9200
KIBANA_PORT=5601
FLEET_PORT=8220
HOST_IP=$HOST_IP
ELASTIC_PASSWORD=$ELASTIC_PASSWORD
KIBANA_PASSWORD=$KIBANA_PASSWORD
ENCRYPTION_KEY=$ENCRYPTION_KEY
ES_MEM_LIMIT=4g
ES_JAVA_OPTS=-Xms2g -Xmx2g
KB_MEM_LIMIT=2g
FLEET_MEM_LIMIT=1g
EOF
    echo "OK: .env criado."
else
    echo "Aviso: Arquivo .env já existe. Pulando geração de senhas."
    set_env_var "HOST_IP" "$HOST_IP"
    if [[ "$FLEET_ARG" == "true" ]]; then
        set_env_var "COMPOSE_PROFILES" "fleet"
    elif [[ "$FLEET_ARG" == "false" ]]; then
        set_env_var "COMPOSE_PROFILES" ""
    elif ! grep -q '^COMPOSE_PROFILES=' .env; then
        set_env_var "COMPOSE_PROFILES" "fleet"
    fi
fi

ACTIVE_VERSION=$(get_env_var "STACK_VERSION")
ACTIVE_PROFILES=$(get_env_var "COMPOSE_PROFILES")
KIBANA_PORT_VAL=$(get_env_var "KIBANA_PORT")
FLEET_PORT_VAL=$(get_env_var "FLEET_PORT")
KIBANA_PORT_VAL=${KIBANA_PORT_VAL:-5601}
FLEET_PORT_VAL=${FLEET_PORT_VAL:-8220}

if [[ -n "$ACTIVE_VERSION" && "$ACTIVE_VERSION" != "$DEFAULT_STACK_VERSION" ]]; then
    echo "Aviso: .env está configurado com STACK_VERSION=$ACTIVE_VERSION (versão padrão do repo: $DEFAULT_STACK_VERSION)."
fi

FLEET_ENABLED=0
if [[ ",${ACTIVE_PROFILES}," == *",fleet,"* ]]; then
    FLEET_ENABLED=1
fi

# --- LIMPEZA DE ESTADO ANTERIOR ---
if [[ "$CLEAN" -eq 1 ]]; then
    echo "Limpando volumes e certificados anteriores..."
    docker compose --profile fleet down -v --remove-orphans
    rm -rf certs/
fi

# --- START ---
if [[ "$FLEET_ENABLED" -eq 1 ]]; then
    echo "Modo: Elasticsearch + Kibana + Fleet Server (Elastic ${ACTIVE_VERSION:-$DEFAULT_STACK_VERSION})"
    echo "Iniciando infraestrutura..."
    docker compose --profile fleet up -d
else
    echo "Modo: Elasticsearch + Kibana (Fleet Server desabilitado, Elastic ${ACTIVE_VERSION:-$DEFAULT_STACK_VERSION})"
    # Garante que serviços do Fleet de execuções anteriores não permaneçam ativos
    docker compose --profile fleet rm -sf fleet-server kibana-setup >/dev/null 2>&1 || true
    echo "Iniciando infraestrutura..."
    COMPOSE_PROFILES="" docker compose up -d
fi

echo "------------------------------------------------"
echo "Aguardando inicialização (pode levar alguns minutos)..."
echo "Acesse o Kibana em: https://$HOST_IP:$KIBANA_PORT_VAL"
if [[ "$FLEET_ENABLED" -eq 1 ]]; then
    echo "Fleet Server em:    https://$HOST_IP:$FLEET_PORT_VAL"
fi
echo "Usuário: elastic"
echo "Senha: $(get_env_var "ELASTIC_PASSWORD")"
echo "------------------------------------------------"

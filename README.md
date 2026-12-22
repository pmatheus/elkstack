# ELK Stack for Forensics & Lab (Elastic 9.6.0)

Este projeto fornece um ambiente ELK (Elasticsearch, Kibana e Fleet Server opcional) rodando **Elastic Stack 9.6.0**, pronto para uso em investigações forenses e laboratórios de segurança.

## Diferenciais desta versão:
- **Elastic Stack 9.6.0:** Elasticsearch, Kibana e Elastic Agent (Fleet Server) atualizados para a última versão estável (suporte multi-arch `amd64`/`arm64`).
- **Fleet Server opcional:** Ative ou desative o Fleet Server via flag (`--fleet` / `--no-fleet`), variável de ambiente (`ENABLE_FLEET`) ou perfil do Docker Compose (`fleet`).
- **Autodescoberta de Rede:** Detecta o IP do host automaticamente (Linux e macOS) e gera os certificados SSL.
- **Segurança Nativa:** HTTPS habilitado em todos os níveis com senhas aleatórias.
- **Lab Mode:** Desabilita automaticamente o bloqueio de escrita por falta de espaço em disco (Watermarks).
- **Plug-and-Play:** Um único script configura tudo.

## Como usar:

1. **Iniciar o ambiente completo (Elasticsearch + Kibana + Fleet Server):**
   ```bash
   chmod +x bootstrap.sh
   ./bootstrap.sh
   # ou explicitamente:
   ./bootstrap.sh --fleet
   ```

2. **Iniciar somente Elasticsearch + Kibana (sem Fleet Server):**
   ```bash
   ./bootstrap.sh --no-fleet
   # ou via variável de ambiente:
   ENABLE_FLEET=false ./bootstrap.sh
   ```

3. **Usando `docker compose` diretamente:**
   ```bash
   # Somente Elasticsearch + Kibana (deixe COMPOSE_PROFILES= vazio no .env):
   COMPOSE_PROFILES= docker compose up -d

   # Com Fleet Server:
   docker compose --profile fleet up -d
   ```

4. **Limpar e reiniciar do zero (Cuidado: apaga dados):**
   ```bash
   ./bootstrap.sh --clean
   # Combinável com as flags do Fleet:
   ./bootstrap.sh --clean --no-fleet
   ```

5. **Acesso:**
   - O script imprimirá as URLs e a senha do usuário `elastic`.
   - Kibana: `https://<HOST_IP>:5601`
   - Elasticsearch: `https://<HOST_IP>:9200`
   - Fleet Server (quando habilitado): `https://<HOST_IP>:8220`

## Estrutura:
- `.env`: Gerado automaticamente com senhas, IP e `COMPOSE_PROFILES` (`fleet` ou vazio).
- `env.example`: Modelo de configuração para cópia manual (`cp env.example .env`).
- `kibana.yml`: Configurações pré-definidas para o Kibana e políticas do Fleet.
- `docker-compose.yml`: Definição de todos os serviços, perfis (`fleet`) e volumes.

#!/usr/bin/env bash
# vigia.sh - confere se os enderecos do ADV Flexx estao no ar.
# Sai com codigo 1 se qualquer endereco falhar (e isso faz o GitHub avisar).
#
# Uso:
#   bash vigia.sh                      -> usa a lista padrao abaixo
#   VIGIA_URLS="https://a https://b"   -> so confere HTTP 200 + certificado
#   bash vigia.sh 'https://a|trecho'   -> teste local: endereco|trecho esperado

set -u
set -f # nao deixa o shell expandir * ou ? vindos de entrada de fora

TENTATIVAS="${VIGIA_TENTATIVAS:-3}"
ESPERA="${VIGIA_ESPERA:-10}"
TIMEOUT=20
DIAS_MINIMOS=10
UA='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36'

# Lista padrao: endereco|trecho que precisa aparecer no corpo da pagina.
# Os trechos sao textos fixos das paginas (nao mudam a cada deploy).
# Nao ha rota de saude no app (/api/health apenas redireciona para /login).
ALVOS_PADRAO=(
  'https://app.advflexx.com.br/login|Acesse o painel do seu escrit'
  'https://advflexx.com.br/|<title>ADV Flexx'
)

alvos=()
if [ "$#" -gt 0 ]; then
  alvos=("$@")
elif [ -n "${VIGIA_URLS:-}" ]; then
  lista="$(printf '%s' "$VIGIA_URLS" | tr '\n\r\t' '   ')"
  read -r -a pedidos <<<"$lista"
  for u in "${pedidos[@]}"; do alvos+=("$u"); done
else
  alvos=("${ALVOS_PADRAO[@]}")
fi

if [ "${#alvos[@]}" -eq 0 ]; then
  echo "ERRO: nenhum endereco para conferir." >&2
  exit 1
fi

REGEX_URL='^https?://[A-Za-z0-9._~:/?#@%&=+,!*()-]+$'

tmp="$(mktemp -d)"
trap 'rm -r -f "$tmp"' EXIT
corpo="$tmp/corpo"
erro="$tmp/erro"

# Dias que faltam para o certificado vencer (falha se nao conseguiu ler).
# Tenta 3 vezes: uma leitura que falha sozinha nao pode virar alarme falso.
dias_certificado() {
  local fim ts n
  for n in 1 2 3; do
    fim="$(timeout 10 openssl s_client -connect "$1:$2" -servername "$1" </dev/null 2>/dev/null |
      openssl x509 -noout -enddate 2>/dev/null)"
    fim="${fim#notAfter=}"
    if [ -n "$fim" ] && ts="$(date -d "$fim" +%s 2>/dev/null)" && [ -n "$ts" ]; then
      echo $(((ts - $(date +%s)) / 86400))
      return 0
    fi
    if [ "$n" -lt 3 ]; then sleep 3; fi
  done
  return 1
}

falhas=0
linhas=()
motivos=()

for alvo in "${alvos[@]}"; do
  url="${alvo%%|*}"
  marcador=""
  case "$alvo" in *"|"*) marcador="${alvo#*|}" ;; esac

  if ! [[ "$url" =~ $REGEX_URL ]]; then
    echo "ERRO: endereco invalido ou com caractere nao permitido: contado como falha."
    linhas+=("(endereco invalido)|-|-|-|FALHA")
    motivos+=("endereco invalido na lista")
    falhas=$((falhas + 1))
    continue
  fi

  sem_esquema="${url#*://}"
  host_porta="${sem_esquema%%[/?#]*}"
  host_porta="${host_porta##*@}"
  host="${host_porta%%:*}"
  porta="${host_porta##*:}"
  if [ "$porta" = "$host_porta" ]; then porta=443; fi

  http="000"
  tempo_ms="-"
  motivo=""
  ok=0

  for ((i = 1; i <= TENTATIVAS; i++)); do
    rm -f "$corpo"
    : >"$erro"
    saida="$(curl -sS -L --max-redirs 5 -m "$TIMEOUT" -A "$UA" \
      -o "$corpo" -w '%{http_code} %{time_total}' -- "$url" 2>"$erro")"
    rc=$?
    http="${saida%% *}"
    tempo_s="${saida#* }"
    tempo_ms="$(awk -v t="$tempo_s" 'BEGIN{printf "%d", t*1000}' 2>/dev/null || echo "-")"

    if [ "$rc" -ne 0 ]; then
      motivo="curl erro $rc: $(head -n 1 "$erro" | cut -c1-120)"
    elif [ "$http" != "200" ]; then
      motivo="HTTP $http (esperado 200)"
    elif [ -n "$marcador" ] && ! grep -qF -- "$marcador" "$corpo"; then
      motivo="HTTP 200, mas o texto esperado nao apareceu"
    else
      ok=1
      motivo=""
      break
    fi

    echo "  tentativa $i/$TENTATIVAS falhou para $host: $motivo"
    if [ "$i" -lt "$TENTATIVAS" ]; then sleep "$ESPERA"; fi
  done

  # Certificado (so para https)
  cert="-"
  case "$url" in
    https://*)
      if dias="$(dias_certificado "$host" "$porta")"; then
        cert="${dias}d"
        if [ "$dias" -lt "$DIAS_MINIMOS" ]; then
          ok=0
          if [ -n "$motivo" ]; then motivo="$motivo; "; fi
          motivo="${motivo}certificado vence em ${dias} dias (minimo ${DIAS_MINIMOS})"
        fi
      else
        ok=0
        cert="?"
        if [ -n "$motivo" ]; then motivo="$motivo; "; fi
        motivo="${motivo}nao consegui ler o certificado TLS"
      fi
      ;;
  esac

  if [ "$ok" -eq 1 ]; then
    resultado="OK"
  else
    resultado="FALHA"
    falhas=$((falhas + 1))
  fi
  linhas+=("${url}|${http}|${tempo_ms}ms|${cert}|${resultado}")
  motivos+=("$motivo")
done

echo
printf '%-52s %-5s %-9s %-7s %s\n' "ENDERECO" "HTTP" "TEMPO" "CERT" "RESULTADO"
for idx in "${!linhas[@]}"; do
  IFS='|' read -r c_url c_http c_tempo c_cert c_res <<<"${linhas[$idx]}"
  printf '%-52s %-5s %-9s %-7s %s\n' "$c_url" "$c_http" "$c_tempo" "$c_cert" "$c_res"
  if [ -n "${motivos[$idx]}" ]; then printf '    motivo: %s\n' "${motivos[$idx]}"; fi
done
echo

# Resumo na pagina da execucao (so existe dentro do GitHub Actions)
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "### Vigia de queda"
    echo
    echo "| Endereco | HTTP | Tempo | Certificado | Resultado |"
    echo "|---|---|---|---|---|"
    for idx in "${!linhas[@]}"; do
      IFS='|' read -r c_url c_http c_tempo c_cert c_res <<<"${linhas[$idx]}"
      echo "| ${c_url} | ${c_http} | ${c_tempo} | ${c_cert} | ${c_res} |"
      if [ -n "${motivos[$idx]}" ]; then echo "| | | | | motivo: ${motivos[$idx]} |"; fi
    done
  } >>"$GITHUB_STEP_SUMMARY"
fi

if [ "$falhas" -gt 0 ]; then
  echo "::error title=Vigia de queda::${falhas} endereco(s) com problema. Veja a tabela acima."
  exit 1
fi
echo "Tudo certo: ${#linhas[@]} endereco(s) no ar."
exit 0

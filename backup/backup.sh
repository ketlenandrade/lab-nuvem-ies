#!/bin/bash
# Backup automático + política de ciclo de vida (lifecycle) em 3 camadas.
#
# Na nuvem (OCI Object Storage) a política equivalente é:
#   Standard (quente)  0–30 dias   -> Infrequent Access (morna) 30–90 dias
#   -> Archive (fria) 90 dias–5 anos -> exclusão
# No laboratório o tempo é acelerado: 1 "dia" = 1 minuto (configurável).
set -uo pipefail

INTERVALO=${BACKUP_INTERVAL_SEC:-60}     # frequência dos backups
QUENTE=${HOT_MIN:-3}                      # minutos na camada quente
MORNA=${WARM_MIN:-6}                      # minutos até ir para a fria
RETENCAO=${RETENTION_MIN:-15}             # minutos até excluir
BASE=/backups
mkdir -p $BASE/1-quente $BASE/2-morna $BASE/3-arquivo

until mysqladmin ping -h "$DB_HOST" -ubackup -p"$DB_PASSWORD" --silent 2>/dev/null; do
  echo "aguardando $DB_HOST..."; sleep 5
done

while true; do
  ARQ="$BASE/1-quente/academico_$(date +%Y%m%d-%H%M%S).sql.gz"
  # backup feito na RÉPLICA: não pesa no banco de produção
  if mysqldump -h "$DB_HOST" -ubackup -p"$DB_PASSWORD" --single-transaction \
       --set-gtid-purged=OFF --no-tablespaces academico 2>/tmp/err | gzip > "$ARQ"; then
    sha256sum "$ARQ" > "$ARQ.sha256"
    echo "[backup] criado $(basename "$ARQ") ($(du -h "$ARQ" | cut -f1))"
  else
    echo "[backup] FALHOU: $(cat /tmp/err)"; rm -f "$ARQ"
  fi

  # --- lifecycle policy ---
  find $BASE/1-quente -type f -mmin +"$QUENTE" -exec mv {} $BASE/2-morna/ \; -exec echo "[lifecycle] quente -> morna: {}" \;
  find $BASE/2-morna  -type f -mmin +"$MORNA"  -exec mv {} $BASE/3-arquivo/ \; -exec echo "[lifecycle] morna -> arquivo: {}" \;
  find $BASE/3-arquivo -type f -mmin +"$RETENCAO" -print -delete | sed 's/^/[lifecycle] expirado e excluído: /'

  echo "[resumo] quente=$(ls $BASE/1-quente/*.gz 2>/dev/null | wc -l) morna=$(ls $BASE/2-morna/*.gz 2>/dev/null | wc -l) arquivo=$(ls $BASE/3-arquivo/*.gz 2>/dev/null | wc -l)"
  sleep "$INTERVALO"
done

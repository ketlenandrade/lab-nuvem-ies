#!/bin/bash
# Configura a réplica a partir do primário (executado uma vez pelo serviço replica-init).
set -euo pipefail

espera() {
  until mysqladmin ping -h "$1" -uroot -p"$MYSQL_ROOT_PASSWORD" --silent; do
    echo "aguardando $1..."; sleep 3
  done
}
espera mysql-primary
espera mysql-replica

ESTADO=$(mysql -h mysql-replica -uroot -p"$MYSQL_ROOT_PASSWORD" -N -e \
  "SELECT COUNT(*) FROM performance_schema.replication_connection_configuration" 2>/dev/null || echo 0)
if [ "$ESTADO" != "0" ]; then
  echo "réplica já configurada"; exit 0
fi

echo ">> copiando dados do primário para a réplica (snapshot consistente com GTID)"
mysql -h mysql-replica -uroot -p"$MYSQL_ROOT_PASSWORD" -e "RESET BINARY LOGS AND GTIDS;"
mysqldump -h mysql-primary -uroot -p"$MYSQL_ROOT_PASSWORD" \
  --single-transaction --set-gtid-purged=ON --triggers --routines --events \
  --databases academico \
  | mysql -h mysql-replica -uroot -p"$MYSQL_ROOT_PASSWORD"

echo ">> criando usuários locais da réplica e iniciando replicação"
mysql -h mysql-replica -uroot -p"$MYSQL_ROOT_PASSWORD" <<SQL
SET SQL_LOG_BIN=0;
CREATE USER IF NOT EXISTS 'app'@'%' IDENTIFIED BY 'app123';
GRANT SELECT ON academico.* TO 'app'@'%';
CREATE USER IF NOT EXISTS 'backup'@'%' IDENTIFIED BY 'backup123';
GRANT SELECT, SHOW VIEW, TRIGGER, LOCK TABLES, EVENT, PROCESS, RELOAD, REPLICATION CLIENT ON *.* TO 'backup'@'%';
CREATE USER IF NOT EXISTS 'exporter'@'%' IDENTIFIED BY 'exporter123' WITH MAX_USER_CONNECTIONS 3;
GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'exporter'@'%';
SET SQL_LOG_BIN=1;
CHANGE REPLICATION SOURCE TO
  SOURCE_HOST='mysql-primary',
  SOURCE_USER='repl',
  SOURCE_PASSWORD='repl123',
  SOURCE_AUTO_POSITION=1,
  GET_SOURCE_PUBLIC_KEY=1;
START REPLICA;
FLUSH PRIVILEGES;
SQL

sleep 2
mysql -h mysql-replica -uroot -p"$MYSQL_ROOT_PASSWORD" -e "SHOW REPLICA STATUS\G" \
  | grep -E "Replica_IO_Running|Replica_SQL_Running:|Seconds_Behind_Source"
echo ">> replicação ativa"

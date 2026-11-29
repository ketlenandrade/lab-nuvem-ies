#!/bin/bash
# Demonstração em nuvem REAL e GRATUITA (OCI Always Free inclui 20 GB de Object Storage).
# Cria o bucket de backups com versionamento + política de ciclo de vida,
# envia um backup do laboratório e lista o resultado.
#
# Pré-requisitos: conta OCI (Always Free) e OCI CLI configurado (`oci setup config`).
#   export COMPARTMENT_OCID=ocid1.compartment.oc1..xxxx   (ou o OCID da tenancy)
set -euo pipefail
: "${COMPARTMENT_OCID:?defina COMPARTMENT_OCID}"
REGIAO=${OCI_REGION:-sa-saopaulo-1}
BUCKET=${BUCKET:-ies-backups}
NS=$(oci os ns get --query data --raw-output)

echo ">> namespace: $NS | região: $REGIAO"

# 1) O serviço de Object Storage precisa de permissão para mover/excluir objetos
#    (faça uma vez, no compartimento raiz, como administrador):
#    Allow service objectstorage-$REGIAO to manage object-family in compartment id $COMPARTMENT_OCID
echo ">> lembrete de IAM: Allow service objectstorage-$REGIAO to manage object-family in compartment id $COMPARTMENT_OCID"

# 2) Bucket privado, com versionamento (protege contra exclusão/ransomware)
oci os bucket create --compartment-id "$COMPARTMENT_OCID" --name "$BUCKET" \
  --public-access-type NoPublicAccess --versioning Enabled --region "$REGIAO" >/dev/null \
  && echo ">> bucket $BUCKET criado" || echo ">> bucket já existe"

# 3) Política de ciclo de vida: Standard -> Infrequent Access (30d) -> Archive (90d) -> exclui (5 anos)
oci os object-lifecycle-policy put --bucket-name "$BUCKET" --namespace "$NS" --region "$REGIAO" \
  --items file://"$(dirname "$0")/politica-lifecycle-backup.json" --force >/dev/null
echo ">> política de ciclo de vida aplicada:"
oci os object-lifecycle-policy get --bucket-name "$BUCKET" --namespace "$NS" --region "$REGIAO" \
  --query 'data.items[].{regra:name,acao:action,dias:"time-amount"}' --output table

# 4) Envia o backup mais recente do laboratório
ULTIMO=$(ls -t "$(dirname "$0")"/../backups/*/academico_*.sql.gz 2>/dev/null | head -1 || true)
if [ -n "$ULTIMO" ]; then
  oci os object put --bucket-name "$BUCKET" --namespace "$NS" --region "$REGIAO" \
    --file "$ULTIMO" --name "mysql/$(basename "$ULTIMO")" --force >/dev/null
  echo ">> enviado: mysql/$(basename "$ULTIMO")"
fi
oci os object list --bucket-name "$BUCKET" --namespace "$NS" --region "$REGIAO" \
  --query 'data[].{objeto:name,tamanho:size,camada:"storage-tier"}' --output table

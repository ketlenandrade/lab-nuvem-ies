# Lab Nuvem IES: execução técnica (custo R$ 0)

Este laboratório é uma miniatura da arquitetura proposta para a IES na Oracle Cloud (OCI). Ele roda em qualquer notebook com Docker e usa só software livre e serviços gratuitos.

| Requisito do trabalho | Como aparece no lab | Equivalente em produção (OCI) |
|---|---|---|
| Load balancer | Nginx (`lb`) distribuindo para N réplicas | OCI Flexible Load Balancer |
| Contêineres + auto scaling | serviço `app` + `tools/autoscaler.py` | OKE + HPA (`k8s/ead-web.yaml`) |
| Cache | Redis (padrão *cache-aside*) | OCI Cache |
| Replicação | MySQL 8.4 primário → réplica (GTID) | MySQL HeatWave HA + réplica de leitura |
| Backup + lifecycle | `backup` (quente → morna → arquivo → exclui) | Object Storage + política de ciclo de vida (`oci/`) |
| Monitoramento/observabilidade | Prometheus + Grafana + alertas | OCI Monitoring/Logging + Grafana |
| CI/CD | GitHub Actions (`.github/workflows/ci-cd.yml`) | GitHub Actions → OCIR/GHCR → OKE |
| IoT (diferencial) | Sensores simulados → MQTT → Grafana | Broker Mosquitto no Always Free (ARM) |
| Infra como código | `terraform/rede.tf` (VCN e sub-redes) | Terraform / OCI Resource Manager |

## Pré-requisitos

- Docker Desktop (Windows/Mac) ou Docker Engine + Compose v2 (Linux)
- Uns 4 GB de RAM livres
- Python 3, só para `tools/autoscaler.py` e para rodar `tools/gerar_carga.py` fora do Docker

Na primeira execução o Docker baixa as imagens (cerca de 1,5 GB). **Faça isso antes da apresentação**, numa rede boa.

```bash
docker compose up -d --build --scale app=3
docker compose ps          # tudo "running"; replica-init deve aparecer "exited (0)"
```

| Endereço | O quê |
|---|---|
| http://localhost:8080 | aplicação via load balancer |
| http://localhost:3000 | Grafana (abre direto no painel; login admin/admin para editar) |
| http://localhost:9090/alerts | alertas do Prometheus |

## Roteiro da demonstração (cerca de 8 minutos)

**1. Balanceamento de carga.** Cada resposta mostra qual réplica atendeu.
```bash
for i in $(seq 6); do curl -s localhost:8080/; echo; done
```
No Windows (PowerShell): `1..6 | % { (iwr localhost:8080).Content }`

**2. Alta disponibilidade.** Derrube uma réplica e veja que o site continua no ar.
```bash
docker compose ps app                      # anote o nome de uma réplica
docker stop nuvem-ies-app-1
for i in $(seq 6); do curl -s -o /dev/null -w "%{http_code} " localhost:8080/; done   # só 200
docker start nuvem-ies-app-1
```
No Grafana, o painel "Réplicas ativas" cai e volta. Em http://localhost:9090/alerts aparece `ReplicaAppForaDoAr`.

**3. Cache.** A primeira consulta vai ao banco; as seguintes vêm do Redis por 30 s.
```bash
curl -s localhost:8080/cursos | head -c 120; echo    # "cache":"MISS", ~260 ms
curl -s localhost:8080/cursos | head -c 120; echo    # "cache":"HIT",  ~3 ms
```

**4. Replicação.** A escrita vai para o primário e a leitura é feita na réplica.
```bash
curl -s -X POST -H "Content-Type: application/json" -d '{"aluno":"Prof. Rafael"}' localhost:8080/matricula
curl -s localhost:8080/replicacao     # primario = replica -> "sincronizado": true
docker compose exec mysql-replica mysql -uroot -proot123 -e "SHOW REPLICA STATUS\G" | grep -E "Running|Behind"
```

**5. Auto scaling.** Use dois terminais.
```bash
python tools/autoscaler.py                          # terminal 1
docker compose run --rm carga 120 30                # terminal 2: 2 min de carga
```
O autoscaler sobe de 2–3 para até 6 réplicas (*scale out*). Depois que a carga para, ele volta ao mínimo (*scale in*). No Grafana dá para ver as novas réplicas recebendo tráfego. Em produção, quem faz isso é o HPA do Kubernetes (`k8s/ead-web.yaml`).

**6. Backup com política de ciclo de vida.** O tempo é acelerado: 1 minuto no lab equivale a 1 dia.
```bash
docker compose logs -f backup
ls -R backups/
```
Os backups saem da **réplica**, para não pesar na produção, e passam por `1-quente` (até 3 min), `2-morna` (até 6 min), `3-arquivo` e exclusão (15 min). Na OCI a regra equivalente está em `oci/politica-lifecycle-backup.json`: Standard → Infrequent Access em 30 dias → Archive em 90 dias → exclusão em 5 anos.

Para mostrar em nuvem real, também de graça (o Always Free inclui 20 GB de Object Storage):
```bash
export COMPARTMENT_OCID=ocid1.tenancy.oc1..xxxx
bash oci/criar-bucket-backup.sh
```

**7. IoT.** Os sensores do campus publicam via MQTT.
```bash
docker compose exec mosquitto mosquitto_sub -t 'campus/#' -v -C 8
```
No Grafana aparecem temperatura, ocupação e energia. A cada 3 minutos a sala de telecom "esquenta" e dispara `TemperaturaSalaTelecomAlta`.

**8. CI/CD.** Suba esta pasta para um repositório no GitHub (gratuito):
```bash
git init && git add . && git commit -m "lab nuvem IES" && git branch -M main
git remote add origin https://github.com/SEU-USUARIO/lab-nuvem-ies.git && git push -u origin main
```
Na aba **Actions** o pipeline roda os testes, sobe o ambiente completo com 3 réplicas, faz um teste de fumaça (balanceamento, cache e replicação) e publica a imagem no GitHub Container Registry. Para mostrar uma atualização contínua, mude `APP_VERSION` ou qualquer texto em `app/app.py`, faça o push e acompanhe.

## Encerrar

```bash
docker compose down        # mantém os dados
docker compose down -v     # apaga tudo (bancos inclusive)
```

## Observações de segurança (laboratório × produção)

As senhas estão em texto puro e o MQTT não tem autenticação **só porque é um laboratório**. Na produção:
- segredos ficam no OCI Vault (gratuito com chaves de software);
- o MQTT usa TLS 8883 com usuário por dispositivo e ACL, e os sensores falam com a nuvem pela VPN IPSec do campus;
- os bancos ficam em sub-rede privada, sem IP público;
- o acesso administrativo passa pelo OCI Bastion, também gratuito.

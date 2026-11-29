"""Auto scaling do laboratório (equivalente didático ao HPA do Kubernetes / OKE).

Lê a taxa de requisições no Prometheus e ajusta o número de réplicas do
serviço "app" entre MIN e MAX, mirando ALVO_RPS requisições/s por réplica.

Uso (no seu PC, na pasta do lab):  python tools/autoscaler.py
"""
import json
import math
import os
import subprocess
import time
import urllib.parse
import urllib.request

PROM = os.getenv("PROM", "http://localhost:9090")
MIN, MAX = int(os.getenv("MIN", "2")), int(os.getenv("MAX", "6"))
ALVO_RPS = float(os.getenv("ALVO_RPS", "15"))
ESPERA_REDUCAO = 60  # segundos de "calmaria" antes de reduzir (evita oscilação)


def consulta(expr):
    url = f"{PROM}/api/v1/query?" + urllib.parse.urlencode({"query": expr})
    with urllib.request.urlopen(url, timeout=5) as r:
        res = json.load(r)["data"]["result"]
    return float(res[0]["value"][1]) if res else 0.0


def escalar(n):
    print(f"   -> docker compose up -d --scale app={n}")
    subprocess.run(["docker", "compose", "up", "-d", "--no-recreate", "--scale", f"app={n}", "app"],
                   check=False)


atual = int(consulta('count(up{job="app"})') or MIN)
ultima_alta = time.time()
print(f"autoscaler: min={MIN} max={MAX} alvo={ALVO_RPS} req/s por réplica | atual={atual}")
while True:
    rps = consulta("sum(rate(app_requests_total[30s]))")
    desejado = max(MIN, min(MAX, math.ceil(rps / ALVO_RPS) if rps else MIN))
    print(f"[{time.strftime('%H:%M:%S')}] {rps:6.1f} req/s | réplicas={atual} | desejado={desejado}")
    if desejado > atual:
        print(" SCALE OUT")
        escalar(desejado)
        atual, ultima_alta = desejado, time.time()
    elif desejado < atual and time.time() - ultima_alta > ESPERA_REDUCAO:
        print(" SCALE IN")
        escalar(desejado)
        atual = desejado
    time.sleep(10)

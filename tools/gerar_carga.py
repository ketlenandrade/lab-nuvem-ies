"""Gera carga no load balancer e mostra como as requisições se distribuem.

Uso (dentro do lab):  docker compose run --rm carga [segundos] [threads]
Uso (no seu PC):      python tools/gerar_carga.py 60 20   (ALVO=http://localhost:8080)
"""
import collections
import os
import sys
import threading
import time
import urllib.request

ALVO = os.getenv("ALVO", "http://localhost:8080")
DURACAO = int(sys.argv[1]) if len(sys.argv) > 1 else 60
THREADS = int(sys.argv[2]) if len(sys.argv) > 2 else 20

por_instancia = collections.Counter()
erros = 0
trava = threading.Lock()
fim = time.time() + DURACAO


def trabalhador():
    global erros
    caminhos = ["/", "/cursos", "/cursos", "/cursos"]
    i = 0
    while time.time() < fim:
        try:
            with urllib.request.urlopen(ALVO + caminhos[i % 4], timeout=5) as r:
                inst = r.headers.get("X-Instancia", "?")
            with trava:
                por_instancia[inst] += 1
        except Exception:
            with trava:
                erros += 1
        i += 1


print(f"Gerando carga em {ALVO} por {DURACAO}s com {THREADS} threads...")
ts = [threading.Thread(target=trabalhador, daemon=True) for _ in range(THREADS)]
for t in ts:
    t.start()
while time.time() < fim:
    time.sleep(5)
    with trava:
        total = sum(por_instancia.values())
        print(f"  {total} reqs | erros {erros} | por réplica: {dict(por_instancia)}")
for t in ts:
    t.join()
total = sum(por_instancia.values())
print(f"\nTotal: {total} requisições ({total / DURACAO:.1f} req/s), {erros} erros")
for inst, n in por_instancia.most_common():
    print(f"  {inst}: {n} ({100 * n / max(total, 1):.0f}%)")

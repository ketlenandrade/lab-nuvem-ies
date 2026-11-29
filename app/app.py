"""Aplicação de demonstração da EaD da IES.

Mostra, na prática:
  * balanceamento de carga  -> cada resposta informa qual réplica atendeu
  * cache (Redis)           -> /cursos responde HIT/MISS e o tempo gasto
  * replicação MySQL        -> escrita no primário, leitura na réplica
  * observabilidade         -> /metrics no formato Prometheus
"""
import json
import os
import socket
import time

import pymysql
import redis
from flask import Flask, jsonify, request
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest

INSTANCIA = socket.gethostname()
VERSAO = os.getenv("APP_VERSION", "1.0.0")
CACHE_TTL = int(os.getenv("CACHE_TTL", "30"))

DB_CONF = {
    "user": os.getenv("DB_USER", "app"),
    "password": os.getenv("DB_PASSWORD", "app123"),
    "database": os.getenv("DB_NAME", "academico"),
    "connect_timeout": 3,
    "cursorclass": pymysql.cursors.DictCursor,
}
DB_PRIMARY = os.getenv("DB_PRIMARY_HOST", "mysql-primary")
DB_REPLICA = os.getenv("DB_REPLICA_HOST", "mysql-replica")
DB_PORTAS = {DB_PRIMARY: int(os.getenv("DB_PRIMARY_PORT", "3306")),
             DB_REPLICA: int(os.getenv("DB_REPLICA_PORT", "3306"))}

REQS = Counter("app_requests_total", "Requisições recebidas", ["endpoint", "status"])
LAT = Histogram("app_request_seconds", "Latência das requisições", ["endpoint"])
CACHE = Counter("app_cache_total", "Consultas ao cache", ["resultado"])

app = Flask(__name__)
_cache = None


def cache_client():
    global _cache
    if _cache is None:
        _cache = redis.Redis(host=os.getenv("REDIS_HOST", "redis"), port=6379,
                             socket_timeout=2, decode_responses=True)
    return _cache


def conectar(host):
    return pymysql.connect(host=host, port=DB_PORTAS.get(host, 3306), **DB_CONF)


def consultar_cursos_no_banco():
    """Consulta 'pesada' (SLEEP simula um relatório caro) feita na RÉPLICA."""
    con = conectar(DB_REPLICA)
    try:
        with con.cursor() as cur:
            cur.execute("SELECT SLEEP(0.25)")
            cur.execute("SELECT id, nome, modalidade, vagas FROM cursos ORDER BY id")
            return cur.fetchall()
    finally:
        con.close()


def obter_cursos(cache, buscar=consultar_cursos_no_banco, ttl=CACHE_TTL):
    """Padrão cache-aside: tenta o cache; se faltar, busca no banco e grava."""
    try:
        valor = cache.get("cursos")
    except Exception:  # cache fora do ar não derruba a aplicação
        valor = None
    if valor is not None:
        return json.loads(valor), "HIT"
    dados = buscar()
    try:
        cache.setex("cursos", ttl, json.dumps(dados))
    except Exception:
        pass
    return dados, "MISS"


@app.after_request
def contar(resp):
    REQS.labels(request.endpoint or "desconhecido", resp.status_code).inc()
    resp.headers["X-Instancia"] = INSTANCIA
    return resp


@app.get("/")
def raiz():
    return jsonify(servico="EaD IES - demo", instancia=INSTANCIA, versao=VERSAO)


@app.get("/cursos")
def cursos():
    inicio = time.perf_counter()
    with LAT.labels("cursos").time():
        dados, resultado = obter_cursos(cache_client())
    CACHE.labels(resultado.lower()).inc()
    return jsonify(instancia=INSTANCIA, cache=resultado,
                   tempo_ms=round((time.perf_counter() - inicio) * 1000, 1),
                   cursos=dados)


@app.post("/matricula")
def matricula():
    corpo = request.get_json(silent=True) or {}
    aluno = corpo.get("aluno", "aluno-demo")
    curso = int(corpo.get("curso_id", 1))
    with LAT.labels("matricula").time():
        con = conectar(DB_PRIMARY)  # toda escrita vai para o primário
        try:
            with con.cursor() as cur:
                cur.execute("INSERT INTO matriculas (aluno, curso_id) VALUES (%s, %s)",
                            (aluno, curso))
                novo_id = cur.lastrowid
            con.commit()
        finally:
            con.close()
    return jsonify(instancia=INSTANCIA, matricula_id=novo_id, gravado_em="primario"), 201


@app.get("/replicacao")
def replicacao():
    """Compara a contagem de matrículas no primário e na réplica."""
    contagem = {}
    for nome, host in (("primario", DB_PRIMARY), ("replica", DB_REPLICA)):
        try:
            con = conectar(host)
            with con.cursor() as cur:
                cur.execute("SELECT COUNT(*) AS n FROM matriculas")
                contagem[nome] = cur.fetchone()["n"]
            con.close()
        except Exception as erro:
            contagem[nome] = f"indisponivel: {erro.__class__.__name__}"
    return jsonify(instancia=INSTANCIA, matriculas=contagem,
                   sincronizado=contagem.get("primario") == contagem.get("replica"))


@app.get("/health")
def health():
    return jsonify(status="ok", instancia=INSTANCIA)


@app.get("/metrics")
def metrics():
    return generate_latest(), 200, {"Content-Type": CONTENT_TYPE_LATEST}


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)

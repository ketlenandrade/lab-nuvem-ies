import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import app as modulo  # noqa: E402


class CacheFalso:
    def __init__(self):
        self.dados = {}

    def get(self, chave):
        return self.dados.get(chave)

    def setex(self, chave, ttl, valor):
        self.dados[chave] = valor


class CacheQuebrado:
    def get(self, chave):
        raise ConnectionError("redis fora")

    def setex(self, *a):
        raise ConnectionError("redis fora")


def test_cache_aside_miss_depois_hit():
    chamadas = []

    def buscar():
        chamadas.append(1)
        return [{"id": 1, "nome": "Sistemas de Informação"}]

    cache = CacheFalso()
    dados1, r1 = modulo.obter_cursos(cache, buscar)
    dados2, r2 = modulo.obter_cursos(cache, buscar)
    assert (r1, r2) == ("MISS", "HIT")
    assert dados1 == dados2
    assert len(chamadas) == 1  # o banco só foi consultado uma vez


def test_cache_fora_do_ar_nao_derruba():
    dados, r = modulo.obter_cursos(CacheQuebrado(), lambda: [{"id": 9}])
    assert r == "MISS" and dados == [{"id": 9}]


def test_endpoints_basicos():
    cliente = modulo.app.test_client()
    resp = cliente.get("/")
    assert resp.status_code == 200
    assert resp.get_json()["instancia"] == modulo.INSTANCIA
    assert "X-Instancia" in resp.headers
    assert cliente.get("/health").get_json()["status"] == "ok"
    assert b"app_requests_total" in cliente.get("/metrics").data

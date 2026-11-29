"""Assina campus/# no broker MQTT e expõe as leituras como métricas Prometheus.
Assim os dados dos sensores aparecem no mesmo Grafana da infraestrutura
e podem gerar alertas (ex.: temperatura do rack acima de 27 °C)."""
import json
import os
import time

import paho.mqtt.client as mqtt
from prometheus_client import Gauge, start_http_server

LEITURA = Gauge("iot_leitura", "Última leitura dos sensores do campus", ["local", "grandeza"])
ULTIMA = Gauge("iot_ultima_mensagem_timestamp", "Horário da última mensagem recebida")


def ao_conectar(cli, userdata, flags, rc, props=None):
    print("conectado ao broker, assinando campus/#")
    cli.subscribe("campus/#", qos=1)


def ao_receber(cli, userdata, msg):
    try:
        _, local, grandeza = msg.topic.split("/", 2)
        valor = float(json.loads(msg.payload)["valor"])
    except (ValueError, KeyError, json.JSONDecodeError):
        return
    LEITURA.labels(local, grandeza).set(valor)
    ULTIMA.set(time.time())


start_http_server(9105)
cli = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="ponte-prometheus")
cli.on_connect = ao_conectar
cli.on_message = ao_receber
while True:
    try:
        cli.connect(os.getenv("MQTT_HOST", "mosquitto"), 1883, 30)
        break
    except OSError:
        time.sleep(3)
cli.loop_forever()

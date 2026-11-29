"""Simula sensores IoT (ESP32) instalados no campus, publicando via MQTT.

Tópicos:  campus/<local>/<grandeza>
  - campus/sala-telecom/temperatura   (rack que continua no campus: switches, VPN)
  - campus/sala-telecom/umidade
  - campus/lab-informatica-1/ocupacao  (pessoas na sala - sensor PIR/contador)
  - campus/bloco-a/energia_kw          (medidor de energia)
De tempos em tempos a temperatura do rack sobe para disparar o alerta.
"""
import json
import math
import os
import random
import time

import paho.mqtt.client as mqtt

BROKER = os.getenv("MQTT_HOST", "mosquitto")
PICO_A_CADA = int(os.getenv("SPIKE_EVERY_SEC", "180"))

cli = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="esp32-simulados")
while True:
    try:
        cli.connect(BROKER, 1883, 30)
        break
    except OSError:
        print("aguardando broker MQTT...")
        time.sleep(3)
cli.loop_start()

inicio = time.time()
while True:
    t = time.time() - inicio
    pico = (t % PICO_A_CADA) > PICO_A_CADA - 40  # 40 s de superaquecimento
    leituras = {
        "campus/sala-telecom/temperatura": round(22 + math.sin(t / 60) + random.uniform(-0.3, 0.3) + (9 if pico else 0), 2),
        "campus/sala-telecom/umidade": round(48 + random.uniform(-2, 2), 1),
        "campus/lab-informatica-1/ocupacao": max(0, int(20 + 15 * math.sin(t / 90) + random.randint(-3, 3))),
        "campus/bloco-a/energia_kw": round(35 + 10 * math.sin(t / 120) + random.uniform(-1, 1), 2),
    }
    for topico, valor in leituras.items():
        cli.publish(topico, json.dumps({"valor": valor, "ts": int(time.time())}), qos=1)
    print(("PICO! " if pico else "") + json.dumps(leituras, ensure_ascii=False))
    time.sleep(5)

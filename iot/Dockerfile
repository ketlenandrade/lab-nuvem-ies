FROM python:3.12-slim
WORKDIR /srv
RUN pip install --no-cache-dir paho-mqtt==2.1.0 prometheus-client==0.23.1
COPY *.py ./
ENV PYTHONUNBUFFERED=1

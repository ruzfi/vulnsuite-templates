FROM python:3.6.15-slim-bullseye@sha256:2cfebc27956e6a55f78606864d91fe527696f9e32a724e6f9702b5f9602d0474
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir --disable-pip-version-check --no-deps --require-hashes -r /tmp/requirements.txt \
 && rm /tmp/requirements.txt
COPY vsapp.py /opt/celery/vsapp.py
COPY start /usr/local/bin/start
COPY vs-broker-relay /usr/local/bin/vs-broker-relay
COPY vs-celery-probe /usr/local/bin/vs-celery-probe
RUN useradd --create-home --uid 1000 --shell /bin/bash celery \
 && mkdir -p /var/log/celery \
 && chown celery:celery /var/log/celery \
 && chmod 0644 /opt/celery/vsapp.py \
 && chmod 0755 /usr/local/bin/start /usr/local/bin/vs-broker-relay /usr/local/bin/vs-celery-probe
USER celery
WORKDIR /opt/celery
EXPOSE 6379
CMD ["/usr/local/bin/start"]

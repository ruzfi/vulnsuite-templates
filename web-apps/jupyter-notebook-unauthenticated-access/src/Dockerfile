FROM python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir --disable-pip-version-check --root-user-action=ignore --no-deps --require-hashes --only-binary :all: -r /tmp/requirements.txt \
 && rm /tmp/requirements.txt
RUN useradd --create-home --uid 1000 --shell /bin/bash notebook \
 && mkdir -p /srv/notebooks \
 && chown notebook:notebook /srv/notebooks
COPY vs-api-probe.py /usr/local/bin/vs-api-probe
RUN chmod 0755 /usr/local/bin/vs-api-probe
USER notebook
WORKDIR /srv/notebooks
EXPOSE 8888
CMD ["jupyter", "notebook", "--ip=0.0.0.0", "--port=8888", "--no-browser"]

FROM python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir --disable-pip-version-check --root-user-action=ignore --no-deps --require-hashes --only-binary :all: -r /tmp/requirements.txt \
 && rm /tmp/requirements.txt
COPY start /usr/local/bin/start
COPY vs-dask-probe /usr/local/bin/vs-dask-probe
RUN useradd --create-home --uid 1000 --shell /bin/bash dask \
 && mkdir -p /var/lib/dask \
 && chown dask:dask /var/lib/dask \
 && chmod 0755 /usr/local/bin/start /usr/local/bin/vs-dask-probe
USER dask
WORKDIR /var/lib/dask
EXPOSE 8786 8787
CMD ["/usr/local/bin/start"]

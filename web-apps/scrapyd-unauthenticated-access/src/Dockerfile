FROM python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir --disable-pip-version-check --root-user-action=ignore --no-deps --require-hashes --only-binary :all: -r /tmp/requirements.txt \
 && rm /tmp/requirements.txt
COPY scrapyd.conf /etc/scrapyd/scrapyd.conf
COPY vsprobe /opt/vsprobe
COPY vs-scrapyd-probe.py /usr/local/bin/vs-scrapyd-probe
RUN useradd --create-home --uid 1000 --shell /bin/bash scrapyd \
 && mkdir -p /var/lib/scrapyd \
 && chown scrapyd:scrapyd /var/lib/scrapyd \
 && chmod 0644 /etc/scrapyd/scrapyd.conf \
 && chmod 0755 /usr/local/bin/vs-scrapyd-probe
USER scrapyd
WORKDIR /var/lib/scrapyd
EXPOSE 6800
CMD ["scrapyd"]

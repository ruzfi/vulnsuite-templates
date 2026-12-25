FROM node:12.22.12-alpine3.15@sha256:d4b15b3d48f42059a15bd659be60afe21762aae9d6cbea6f124440895c27db68

WORKDIR /yapi
COPY package.json package-lock.json ./
RUN npm ci --production --no-audit --no-fund --ignore-scripts \
 && npm cache clean --force \
 && mv node_modules/yapi-vendor vendors \
 && mkdir log \
 && chown node:node /yapi log

COPY config.json /yapi/config.json
COPY entrypoint.sh /entrypoint.sh
COPY vs-yapi-lib.js vs-yapi-seed vs-yapi-probe /usr/local/bin/
RUN chmod 0755 /entrypoint.sh /usr/local/bin/vs-yapi-seed /usr/local/bin/vs-yapi-probe \
 && chmod 0644 /usr/local/bin/vs-yapi-lib.js /yapi/config.json

USER node
EXPOSE 3000
ENTRYPOINT ["/entrypoint.sh"]

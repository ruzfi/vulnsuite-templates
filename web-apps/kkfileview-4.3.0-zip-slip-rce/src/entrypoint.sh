#!/bin/sh
set -eu
. /opt/kkfileview-release
home="/opt/kkFileView-${KK_VERSION}"
export KKFILEVIEW_BIN_FOLDER="$home/bin"
cd "$home/bin"
exec java -Dfile.encoding=UTF-8 \
  "-Dspring.config.location=$home/config/application.properties" \
  -jar "$home/bin/kkFileView-${KK_VERSION}.jar"

#!/bin/bash
# Writes include/config.h (server address, device token, trusted roots). The file is secret: never commit it.
# Usage: ./gen_config.sh https://your-demo-host isrg-root-x1.pem isrg-root-x2.pem
# The two PEM files are the Let's Encrypt roots. Use your own roots if your host has another certificate.
set -e
cd "$(dirname "$0")"
BASE_URL="${1:?first argument: the https address of the demo server}"
TOKEN=$(python3 -c "import json;print(json.load(open('../../data/config.json'))['device_token'])")
mkdir -p include
{
  echo '#pragma once'
  echo "#define FACEPAY_BASE \"$BASE_URL\""
  echo "#define FACEPAY_TOKEN \"$TOKEN\""
  echo 'static const char FACEPAY_CA[] PROGMEM = R"PEM('
  cat "$2" "$3"
  echo ')PEM";'
} > include/config.h
chmod 600 include/config.h

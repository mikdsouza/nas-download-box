#!/usr/bin/env bash
# Pair a new device with Zigbee2MQTT.
#
#   ./scripts/zigbee-pair.sh [friendly-name] [seconds]
#
# Opens the join window, watches the bridge event stream until a device finishes
# interviewing, optionally renames it, then closes the window again.

set -euo pipefail

FRIENDLY="${1:-}"
JOIN_TIME="${2:-254}"
BROKER_CTR=mosquitto
BASE=zigbee2mqtt

pub() { docker exec "$BROKER_CTR" mosquitto_pub -h localhost -t "$BASE/bridge/request/$1" -m "$2"; }

if ! docker ps --format '{{.Names}}' | grep -qx "$BROKER_CTR"; then
  echo "error: container '$BROKER_CTR' is not running (run docker compose up -d from /home/topfish/.config/dlbox)" >&2
  exit 1
fi
if ! docker ps --format '{{.Names}}' | grep -qx zigbee2mqtt; then
  echo "error: container 'zigbee2mqtt' is not running" >&2
  exit 1
fi

close_join() {
  pub permit_join '{"value": false}' >/dev/null 2>&1 || true
  echo "Join window closed."
}
trap close_join EXIT INT TERM

echo "Opening join window for ${JOIN_TIME}s..."
pub permit_join "{\"value\": true, \"time\": ${JOIN_TIME}}"
echo "Put the device into pairing mode now (usually a long press / 4x quick press)."
echo "Waiting for a device to join... (Ctrl-C to abort)"

EVENTS=$(docker exec "$BROKER_CTR" \
  timeout "$JOIN_TIME" mosquitto_sub -h localhost -t "$BASE/bridge/event" -C 20 2>/dev/null || true)

JOINED=$(printf '%s\n' "$EVENTS" | grep '"interview_successful"\|"device_interview"' | tail -n1 || true)
[ -n "$JOINED" ] || JOINED=$(printf '%s\n' "$EVENTS" | grep '"device_joined"' | tail -n1 || true)

if [ -z "$JOINED" ]; then
  echo "No device joined within ${JOIN_TIME}s."
  echo "Check logs with: docker logs --tail 50 zigbee2mqtt"
  exit 1
fi

extract() { printf '%s' "$JOINED" | sed -n "s/.*\"$1\":\"\([^\"]*\)\".*/\1/p"; }
IEEE=$(extract ieee_address)
CURRENT=$(extract friendly_name)
VENDOR=$(printf '%s' "$JOINED" | sed -n 's/.*"vendor":"\([^"]*\)".*/\1/p')
MODEL=$(printf '%s' "$JOINED" | sed -n 's/.*"model":"\([^"]*\)".*/\1/p')

echo
echo "Device joined:"
echo "  IEEE address : ${IEEE:-unknown}"
echo "  Current name : ${CURRENT:-unknown}"
[ -n "$VENDOR$MODEL" ] && echo "  Model        : $VENDOR $MODEL"

if [ -n "$FRIENDLY" ] && [ -n "$CURRENT" ]; then
  echo
  echo "Renaming to '$FRIENDLY'..."
  pub device/rename "{\"from\": \"$CURRENT\", \"to\": \"$FRIENDLY\"}"
  sleep 2
  echo "Renamed. Zigbee2MQTT has written this to hass/zigbee2mqtt/configuration.yaml."
elif [ -z "$FRIENDLY" ]; then
  echo
  echo "Tip: pass a name to rename it automatically, e.g."
  echo "  ./scripts/zigbee-pair.sh kitchen-button"
fi

echo
echo "The device should now appear in Home Assistant via MQTT discovery."
echo "Remember to commit the configuration.yaml change."

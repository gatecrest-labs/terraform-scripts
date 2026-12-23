# Copies the credentials from the secret to a file only the app can read, then starts the app.
# The app refuses to serve when others can read that file, and its admin page writes to it, so the
# copy is replaced only when the secret changes.
# CREDS_SOURCE is the mounted secret, CREDENTIALS_FILE where the app looks.
set -eu
stamp="$CREDENTIALS_FILE.from-secret"
sum="$(cksum < "$CREDS_SOURCE")"
if [ ! -f "$CREDENTIALS_FILE" ] || [ "$sum" != "$(cat "$stamp" 2>/dev/null || true)" ]; then
  umask 077
  cp "$CREDS_SOURCE" "$CREDENTIALS_FILE.partial"
  mv "$CREDENTIALS_FILE.partial" "$CREDENTIALS_FILE"
  printf '%s' "$sum" > "$stamp"
fi
chmod 600 "$CREDENTIALS_FILE"
exec "$@"

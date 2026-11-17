cd "$(dirname "$0")"
export GOOGLE_APPLICATION_CREDENTIALS="C:/firebase-seguro/clave-admin.json"
export GMAIL_USER="puntoventa.notificaciones2026@gmail.com"
export GMAIL_PASS="vsfzbumttnczmjgt"
node functions/servidor_recuperacion.js &
SERVER_PID=$!
trap "kill $SERVER_PID 2>/dev/null" EXIT
sleep 2
flutter run "$@"
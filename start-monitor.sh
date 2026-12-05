#!/bin/sh
# Abre una terminal que corre "monitor.sh --on-save" (todos los repos de config.json).
# La terminal queda abierta; si el monitor se corta, muestra el error y espera Enter.
# Pensado para un boton de PhoneBox (Command: sh, Argument: <ruta>/start-monitor.sh).
# Si ya hay un monitor corriendo, no abre otro.

DIR=$(cd "$(dirname "$0")" && pwd)

if pgrep -f "monitor.sh --on-save" >/dev/null 2>&1; then
    exit 0
fi

# Si PhoneBox lo lanza sin entorno grafico, intenta con la pantalla principal
if [ -z "$DISPLAY" ] && [ -z "$WAYLAND_DISPLAY" ]; then
    export DISPLAY=:0
fi

# Se pasa por variable de entorno para no tener problemas de comillas con la ruta
export MONITOR_DIR="$DIR"
CMD='cd "$MONITOR_DIR" && sh monitor.sh --on-save; echo; echo "monitor detenido - Enter para cerrar"; read _'

# Lanza desacoplado de PhoneBox: el boton no queda esperando y la terminal sobrevive
launch() {
    if command -v setsid >/dev/null 2>&1; then
        setsid "$@" >/dev/null 2>&1 &
    else
        nohup "$@" >/dev/null 2>&1 &
    fi
}

if   command -v gnome-terminal     >/dev/null 2>&1; then launch gnome-terminal -- sh -c "$CMD"
elif command -v konsole            >/dev/null 2>&1; then launch konsole -e sh -c "$CMD"
elif command -v xfce4-terminal     >/dev/null 2>&1; then launch xfce4-terminal -x sh -c "$CMD"
elif command -v mate-terminal      >/dev/null 2>&1; then launch mate-terminal -x sh -c "$CMD"
elif command -v kitty              >/dev/null 2>&1; then launch kitty sh -c "$CMD"
elif command -v alacritty          >/dev/null 2>&1; then launch alacritty -e sh -c "$CMD"
elif command -v xterm              >/dev/null 2>&1; then launch xterm -e sh -c "$CMD"
elif command -v x-terminal-emulator >/dev/null 2>&1; then launch x-terminal-emulator -e sh -c "$CMD"
else
    echo "no encontre ninguna terminal conocida; edita la lista en $0" >&2
    exit 1
fi
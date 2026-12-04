# Git PhoneBox Monitor

Módulo portable para publicar el estado Git de cualquier repositorio en un widget **Pushed Value** de PhoneBox.

## Requisitos

- Ubuntu/Linux
- Git
- Python 3 (biblioteca estándar; no instala paquetes)
- curl
- PhoneBox Agent ejecutándose en el mismo equipo

## Instalación en un proyecto

Copiá la carpeta `.dev-monitor` dentro de la raíz de cualquier repositorio:

```text
mi-proyecto/
├── src/
└── .dev-monitor/
    ├── config.json
    ├── monitor.sh
    └── lib/
        ├── git.sh
        └── phonebox.sh
```

Desde la raíz del proyecto:

```bash
chmod +x .dev-monitor/monitor.sh .dev-monitor/lib/phonebox.sh .dev-monitor/lib/git.sh
.dev-monitor/monitor.sh
```

También podés ejecutar el script desde otro directorio: detecta el repositorio a partir de la ubicación del módulo.

## Key única por repositorio

Por defecto, la key se genera como:

```text
git-NOMBRE- HASH_DE_RUTA
```

Ejemplo ilustrativo:

```text
git-backend-a1b2c3d4
```

El hash estable de la ruta evita colisiones entre dos repositorios que tengan el mismo nombre. La key se mantiene mientras no cambie la ruta del repositorio.

Si querés fijar una key manualmente, editá `config.json`:

```json
{
  "phonebox_url": "http://127.0.0.1:8765",
  "key_prefix": "git",
  "key": "git-backend",
  "request_timeout": 5
}
```

La key manual debe ser única entre tus repositorios y contener únicamente letras, números, punto, guion o guion bajo (máximo 64 caracteres).

## Configuración del widget en PhoneBox

1. Abrí el editor de páginas de PhoneBox.
2. Agregá un widget **Pushed Value**.
3. En `Key`, colocá la key generada por el módulo.
4. Elegí el estilo de lista si está disponible.
5. Ejecutá `.dev-monitor/monitor.sh` para publicar el primer valor.

Para consultar la key generada, ejecutá:

```bash
python3 - <<'PY'
import hashlib, re, subprocess
from pathlib import Path
repo = Path(subprocess.check_output(
    ["git", "rev-parse", "--show-toplevel"], text=True
).strip()).resolve()
slug = re.sub(r"[^a-zA-Z0-9_-]+", "-", repo.name.lower()).strip("-_") or "project"
print(f"git-{slug[:35]}-{hashlib.sha256(str(repo).encode()).hexdigest()[:8]}")
PY
```

Si configuraste `key` manualmente, usá ese valor.

## Datos publicados

- Rama actual (o `DETACHED HEAD`)
- Estado general del working tree
- Cantidad de archivos staged, modificados y nuevos/no trackeados
- Conflictos de merge
- Upstream
- Commits ahead / behind
- Asunto, hash corto y antigüedad del último commit
- URL del remote `origin` (si existe)

El módulo no hace `fetch`, `pull`, `push`, checkout ni modifica archivos. Solo consulta Git y publica el resultado.

## Frecuencia de actualización

La versión inicial publica el estado cuando ejecutás `monitor.sh`. Para actualizarlo periódicamente, podés usar cron o un servicio systemd de usuario. La automatización periódica se deja fuera de esta primera versión para mantener el módulo simple.

## PhoneBox

En el mismo PC se usa `http://127.0.0.1:8765`. PhoneBox documenta `POST /api/push/<key>` y los campos `value`, `title`, `sub`, `level`, `icon` e `items`.

Si el módulo se ejecuta desde otra máquina, habrá que configurar la URL HTTPS de Wi-Fi/Tailscale y el webhook key de PhoneBox; esta primera versión está preparada para el agente local.

## Diagnóstico

- `Connection refused`: comprobá que PhoneBox Agent esté iniciado y escuchando en el puerto 8765.
- `not a git repository`: el módulo tiene que estar dentro de un repositorio Git.
- `Config JSON inválido`: validá `config.json`.
- Si dos módulos publican en la misma key, el último envío reemplaza al anterior. Usá keys únicas.

# EDITE — editor multiplataforma en Python 3

EDITE se distribuye en un único archivo `EDITE.py`. No requiere paquetes externos: utiliza únicamente la biblioteca estándar de Python.

## Sistemas contemplados

- Linux x86-64, x86, ARM y ARM64 (incluido Raspberry Pi OS).
- macOS.
- Windows 10/11 con consola compatible con ANSI/VT (Windows Terminal o consola moderna con soporte VT).
- Otros sistemas POSIX que implementen `termios`, `fcntl` y `select.poll`.

La arquitectura del procesador no se fija en el código Python. Se necesita una instalación de Python 3 correspondiente al sistema y arquitectura del equipo.

## Requisitos

- Python 3.8 o posterior recomendado.
- Una terminal interactiva real; no funciona como editor TUI dentro de una entrada/salida redirigida.
- En Windows, una consola que permita activar el procesamiento ANSI/VT.

## Ejecución

Linux, Raspberry Pi y macOS:

```bash
python3 EDITE.py archivo.txt
```

Windows:

```powershell
py -3 EDITE.py archivo.txt
```

También puede ejecutarse con `python EDITE.py archivo.txt` si `python` apunta a Python 3.

## Detección de plataforma

El programa detecta `os.name` y `sys.platform` al iniciar:

- En sistemas POSIX utiliza `termios`, `fcntl`, `select` y señales POSIX para el modo de terminal y lectura de teclas.
- En Windows utiliza `msvcrt` para la entrada de teclado y `ctypes`/WinAPI para activar ANSI/VT y configurar la consola.
- El tamaño de terminal se obtiene con `shutil.get_terminal_size`, que usa la implementación del sistema.

Los módulos específicos se importan condicionalmente para que un sistema no intente importar módulos que no existen en él.

## Limitaciones conocidas de esta primera adaptación

- La ruta Windows necesita validación práctica en Windows 10/11 real. No se ha ejecutado en este entorno Linux y, por tanto, no se afirma que esté certificada allí.
- La lectura de teclas Windows usa `msvcrt`; algunas combinaciones avanzadas de modificadores (por ejemplo Shift+flechas o Alt+flechas) pueden no reproducirse igual que en terminales POSIX.
- El pegado masivo mediante protocolo bracketed-paste está disponible en terminales POSIX que lo soporten; la consola Windows puede entregar el pegado de otra manera.
- No todos los terminales implementan los mismos códigos ANSI/VT, portapapeles OSC52 o teclas extendidas.
- “Multiplataforma” no significa que cualquier versión antigua de Python o cualquier terminal sin TTY vaya a funcionar.

## Licencia

GPL-3.0-or-later. Consulte el archivo `LICENSE` del proyecto.

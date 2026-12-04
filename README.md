# EDITE

**Editor de texto para terminal desarrollado en ensamblador NASM x86-64 para Linux.**

EDITE es un editor de texto ligero que funciona directamente en la terminal de Linux. Está desarrollado en ensamblador x86-64 utilizando NASM y ofrece una interfaz de texto interactiva (TUI) con herramientas de edición, navegación y gestión de texto.

El proyecto busca ofrecer una experiencia de edición práctica, rápida y sin depender de una interfaz gráfica.

## Características

- Interfaz de texto interactiva para terminal (TUI).
- Desarrollado en ensamblador x86-64 con NASM.
- Manejo de texto UTF-8.
- Abrir, editar y guardar archivos.
- Búsqueda de texto y búsqueda de coincidencias siguientes.
- Ir directamente a una línea determinada.
- Selección de texto, líneas o todo el documento.
- Copiar, cortar y pegar texto.
- Portapapeles mediante OSC 52 cuando el terminal lo permite.
- Deshacer y rehacer cambios (Undo / Redo).
- Duplicar la línea actual.
- Mover líneas hacia arriba o abajo.
- Autoindentación al crear nuevas líneas.
- Indentar y quitar sangría.
- Mostrar u ocultar números de línea.
- Navegación mediante teclado.

## Requisitos

- Linux de 64 bits (x86-64).
- NASM.
- GNU `ld`.
- Un terminal compatible con las funciones de entrada y visualización utilizadas por el editor.

## Descargas

Puedes descargar EDITE ya compilado o construirlo desde el código fuente.

### Linux x86-64

Consulta la sección [Releases](https://github.com/zidrave/edite/releases) para descargar la última versión disponible.


## Compilación

Clona el repositorio:

```bash
git clone https://github.com/USUARIO/edite.git
cd edite
```

Compila el código fuente:

```bash
nasm -f elf64 src/edite.asm -o edite.o
ld edite.o -o edite
```

## Uso

Para abrir un archivo:

```bash
./edite archivo.txt
```

También puedes iniciar el editor indicando el nombre de un archivo nuevo:

```bash
./edite nuevo.txt
```

## Compatibilidad

EDITE está desarrollado para Linux x86-64 y utiliza
llamadas directas al kernel, sin dependencias de
bibliotecas externas como glibc.

Compatible con distribuciones Linux de 64 bits,
incluyendo:

- Debian
- Ubuntu
- Arch Linux
- Manjaro
- Fedora
- Linux Mint

Se requiere un terminal compatible con secuencias ANSI.

## Atajos de teclado

| Tecla | Función |
|---|---|
| F1 / Ctrl + H | Mostrar u ocultar ayuda |
| Ctrl + S | Guardar |
| Ctrl + Q | Salir |
| Ctrl + F | Buscar |
| F3 | Buscar siguiente |
| Ctrl + G | Ir a una línea |
| Ctrl + A | Seleccionar todo |
| Alt + U | Deseleccionar |
| Alt + L | Seleccionar línea |
| Shift + Flechas | Seleccionar texto |
| Ctrl + C | Copiar |
| Ctrl + X | Cortar |
| Ctrl + V | Pegar |
| Ctrl + D | Duplicar línea |
| Ctrl + Z | Deshacer |
| Ctrl + Y | Rehacer |
| Ctrl + N | Mostrar u ocultar números de línea |
| Ctrl + J | Insertar nueva línea con autoindentación |
| Ctrl + K | Borrar línea actual |
| Ctrl + W | Borrar palabra |
| Alt + Arriba / Abajo | Mover línea actual |
| Tab / Shift + Tab | Indentar / quitar sangría |

La ayuda completa también está disponible dentro del editor.

## Límites actuales

- El búfer principal de edición tiene una capacidad de 4 MiB.
- El portapapeles interno tiene una capacidad de 1 MiB.
- La integración con el portapapeles del sistema mediante OSC 52 depende del soporte del terminal.

## Autor

**ZIDRAVE.NET**

Proyecto desarrollado en Perú.

## Licencia

EDITE está distribuido bajo GNU GPL-3.0-or-later.

Copyright (C) 2026 ZIDRAVE.NET

Consulta el archivo [LICENSE](LICENSE) para leer
el texto completo de la licencia.

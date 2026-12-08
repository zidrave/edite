# EDITE – Editor de texto para terminal Linux
<img width="754" height="577" alt="image" src="https://github.com/user-attachments/assets/adb693f4-bec9-40fa-9626-8fd673083fc5" />


**EDITE** es un editor de texto ligero para terminal Linux, desarrollado íntegramente en **ensamblador x86-64 utilizando NASM**.

Diseñado para ofrecer simplicidad, eficiencia y bajo consumo de recursos, EDITE proporciona una interfaz de texto interactiva (TUI) con herramientas prácticas de edición, navegación, búsqueda, selección de texto, operaciones de portapapeles y funciones para deshacer y rehacer cambios.

A diferencia de los editores tradicionales desarrollados en lenguajes de alto nivel, EDITE está implementado directamente en ensamblador y se comunica con el kernel de Linux mediante llamadas al sistema.

Es un proyecto independiente de código abierto desarrollado por **ZIDRAVE.NET en Perú**.

## Características

- Editor de texto ligero para terminal Linux.
- Desarrollado en ensamblador x86-64 utilizando NASM.
- Interfaz de texto interactiva (TUI).
- Compatibilidad con texto UTF-8.
- Abrir, editar y guardar archivos.
- Búsqueda de texto y búsqueda de coincidencias siguientes.
- Ir directamente a una línea determinada.
- Seleccionar texto, líneas individuales o todo el documento.
- Copiar, cortar y pegar texto.
- Integración con el portapapeles de terminal mediante OSC 52, cuando está disponible.
- Deshacer y rehacer cambios (Undo / Redo).
- Duplicar la línea actual.
- Mover líneas hacia arriba y abajo.
- Autoindentación al insertar nuevas líneas.
- Aplicar y quitar sangría.
- Mostrar u ocultar números de línea.
- Navegación mediante teclado.
- No requiere un entorno de escritorio gráfico.

## ¿Por qué EDITE?

EDITE propone una alternativa diferente para la edición de texto en terminal: un editor práctico implementado directamente en ensamblador x86-64.

Sus objetivos principales son:

- Mantener el editor ligero.
- Evitar dependencias de ejecución innecesarias.
- Utilizar llamadas directas al kernel de Linux.
- Ofrecer herramientas útiles de edición mediante una interfaz sencilla.
- Demostrar las posibilidades del ensamblador en el desarrollo de aplicaciones reales.

## EDITE frente a otros editores de terminal

En Linux existen excelentes editores de texto para terminal. EDITE tiene su propio enfoque de desarrollo y busca ofrecer una alternativa para usuarios interesados en herramientas ligeras y programación en ensamblador.

| Editor | Enfoque principal |
|---|---|
| **EDITE** | Editor de terminal desarrollado en ensamblador x86-64 con NASM |
| **GNU nano** | Editor de terminal sencillo y accesible |
| **Vim** | Editor modal con amplias posibilidades de personalización |
| **Micro** | Editor moderno de terminal con atajos familiares |

EDITE no pretende reemplazar a estos editores consolidados. Ofrece una implementación independiente enfocada en el desarrollo de software para Linux mediante ensamblador.

## Descargas

Puedes descargar EDITE ya compilado o construirlo tú mismo a partir del código fuente.

### Linux x86-64

Visita la sección [EDITE Releases](https://github.com/zidrave/edite/releases) para descargar la última versión disponible.

Los binarios publicados están destinados a sistemas Linux de 64 bits compatibles.

## Requisitos

### Para ejecutar EDITE

- Linux de 64 bits (x86-64).
- Un emulador de terminal compatible con secuencias ANSI y las funciones de entrada utilizadas por el editor.

### Para compilar desde el código fuente

- Ensamblador NASM.
- Enlazador GNU (`ld`).
- Entorno de desarrollo Linux x86-64.

## Compilación desde el código fuente

Clona el repositorio:

```bash
git clone https://github.com/zidrave/edite.git
cd edite
```

Ensamblar el código fuente:

```bash
nasm -f elf64 src/edite.asm -o edite.o
```

Generar el ejecutable:

```bash
ld edite.o -o edite
```

## Uso

Para abrir un archivo existente:

```bash
./edite archivo.txt
```

Para crear o editar un archivo nuevo:

```bash
./edite nuevo.txt
```

## Atajos de teclado

| Atajo | Función |
|---|---|
| F1 / Ctrl + H | Mostrar u ocultar ayuda |
| Ctrl + S | Guardar archivo |
| Ctrl + Q | Salir |
| Ctrl + F | Buscar texto |
| F3 | Buscar siguiente |
| Ctrl + G | Ir a una línea |
| Ctrl + A | Seleccionar todo |
| Alt + U | Deseleccionar |
| Alt + L | Seleccionar línea actual |
| Shift + Flechas | Seleccionar texto |
| Ctrl + C | Copiar |
| Ctrl + X | Cortar |
| Ctrl + V | Pegar |
| Ctrl + D | Duplicar línea actual |
| Ctrl + Z | Deshacer |
| Ctrl + Y | Rehacer |
| Ctrl + N | Mostrar u ocultar números de línea |
| Ctrl + J | Insertar nueva línea con autoindentación |
| Ctrl + K | Borrar línea actual |
| Ctrl + W | Borrar palabra |
| Alt + Arriba / Abajo | Mover línea actual |
| Tab / Shift + Tab | Indentar / quitar sangría |

La lista completa de atajos de teclado también está disponible dentro del propio editor.

## Compatibilidad

EDITE está desarrollado para **Linux x86-64** y utiliza llamadas directas al kernel de Linux, sin depender de bibliotecas externas como glibc.

Está diseñado para funcionar en distribuciones Linux de 64 bits, incluyendo:

- Debian
- Ubuntu
- Arch Linux
- Manjaro
- Fedora
- Linux Mint

La compatibilidad puede depender del kernel de Linux, del emulador de terminal y de las funciones que este admita.

## Limitaciones actuales

- Capacidad del búfer principal de edición: 4 MiB.
- Capacidad del portapapeles interno: 1 MiB.
- La integración con el portapapeles del sistema mediante OSC 52 depende de la compatibilidad del terminal.

## Estructura del proyecto

```text
edite/
├── README.md
├── LICENSE
├── .gitignore
├── src/
│   └── edite.asm
└── docs/
    └── screenshots/
```

## Autor

**ZIDRAVE.NET**

Proyecto desarrollado en Perú.

Sitio web: https://zidrave.net

## Licencia

EDITE es software libre y se distribuye bajo los términos de la **Licencia Pública General de GNU, versión 3 o cualquier versión posterior (GPL-3.0-or-later)**.

Copyright (C) 2026 ZIDRAVE.NET

Consulta el archivo [LICENSE](LICENSE) para leer los términos completos de la licencia.

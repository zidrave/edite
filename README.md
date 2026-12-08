# EDITE – Editor de texto para terminal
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


## Nueva versión Python 3 multiplataforma (en desarrollo)

Además de la versión original escrita en ensamblador NASM para Linux x86-64, el proyecto está incorporando una **implementación alternativa de EDITE en Python 3**.

El objetivo de esta versión es conservar la experiencia de edición en terminal de EDITE y ampliar su alcance a diferentes sistemas operativos y arquitecturas mediante un único archivo Python que detecte la plataforma en la que se está ejecutando y utilice el mecanismo de entrada y control de terminal correspondiente.

Plataformas objetivo:

- Linux (incluyendo Debian, Ubuntu, Arch Linux, Fedora y otras distribuciones).
- Raspberry Pi OS y otros sistemas Linux sobre ARM y ARM64.
- macOS.
- Windows 10/11, en terminales compatibles.
- Otros sistemas que dispongan de Python 3 y de una terminal interactiva compatible, sujeto a adaptación y pruebas.

La implementación utiliza la biblioteca estándar de Python; no requiere paquetes externos para su ejecución como código fuente.

**Estado:** versión en desarrollo y validación. La compatibilidad con cada sistema operativo, arquitectura y emulador de terminal debe comprobarse mediante pruebas reales. La disponibilidad de Python 3 para una arquitectura también es un requisito.

Esta implementación Python es una alternativa al programa original en ensamblador: no reemplaza ni modifica la versión NASM. Ambas comparten el objetivo y las funciones principales de EDITE, aunque pueden existir diferencias de comportamiento mientras continúa el trabajo de equivalencia.

### Ejecutar la versión Python 3

Con Python 3 instalado:

```bash
python3 EDITE.py archivo.txt
```

En Windows:

```powershell
py EDITE.py archivo.txt
```

También se está evaluando la generación de ejecutables independientes que incluyan el intérprete de Python, para que el usuario no tenga que instalar Python. Estos binarios se distribuirán por separado para cada sistema operativo y arquitectura compatible; no existe un único ejecutable que funcione directamente en todas las plataformas.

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

### Versión original NASM — Linux x86-64

Visita la sección [EDITE Releases](https://github.com/zidrave/edite/releases) para descargar la última versión disponible de la edición original.

Los binarios NASM publicados están destinados a sistemas Linux de 64 bits compatibles.

### Versión Python 3 — multiplataforma en desarrollo

El código fuente Python se publicará junto con el proyecto cuando esté preparado para su distribución. Los ejecutables empaquetados, si se publican, estarán separados por sistema operativo y arquitectura.

## Requisitos

### Para ejecutar EDITE — versión NASM

- Linux de 64 bits (x86-64).
- Un emulador de terminal compatible con secuencias ANSI y las funciones de entrada utilizadas por el editor.

### Para ejecutar EDITE — versión Python 3

- Python 3 compatible con la versión del código.
- Una terminal interactiva compatible con las funciones de entrada y las secuencias de control utilizadas por EDITE.
- En Windows, una consola compatible con el modo de terminal utilizado por la implementación.

### Para compilar la versión NASM desde el código fuente

- Ensamblador NASM.
- Enlazador GNU (`ld`).
- Entorno de desarrollo Linux x86-64.

La versión Python no necesita compilación para ejecutarse como código fuente. Para empaquetarla como ejecutable independiente se utilizará un proceso de construcción específico para cada plataforma y arquitectura.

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

La compatibilidad depende de la implementación de EDITE que se utilice:

### Edición original en ensamblador NASM

Está desarrollada para **Linux x86-64** y utiliza llamadas directas al kernel de Linux, sin depender de bibliotecas externas como glibc.

Está diseñada para funcionar en distribuciones Linux de 64 bits, incluyendo Debian, Ubuntu, Arch Linux, Manjaro, Fedora y Linux Mint.

### Implementación alternativa en Python 3

Está siendo adaptada para funcionar en Linux, Raspberry Pi (ARM/ARM64), macOS y Windows, además de otros sistemas compatibles con Python 3.

La compatibilidad final depende del intérprete disponible, la arquitectura, las capacidades de la terminal y las pruebas realizadas en cada plataforma. La versión multiplataforma continúa en desarrollo y no debe considerarse todavía una garantía de funcionamiento en todos los sistemas.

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
│   ├── edite.asm
│   └── EDITE.py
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

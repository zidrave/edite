# EDITE – Editor de texto para terminal

<img width="754" height="577" alt="image" src="https://github.com/user-attachments/assets/adb693f4-bec9-40fa-9626-8fd673083fc5" />

**EDITE** es un editor de texto ligero para terminal, desarrollado originalmente en **ensamblador x86-64 utilizando NASM para Linux**.

El proyecto cuenta con distintas implementaciones que buscan conservar la experiencia y las principales funciones del editor original:

- **NASM:** implementación original para Linux x86-64.
- **Python 3:** implementación alternativa multiplataforma.
- **Rust:** implementación alternativa compilada como ejecutable nativo.

Diseñado para ofrecer simplicidad, eficiencia y bajo consumo de recursos, EDITE proporciona una interfaz de texto interactiva (TUI) con herramientas prácticas de edición, navegación, búsqueda, selección de texto, operaciones de portapapeles y funciones para deshacer y rehacer cambios.

Es un proyecto independiente de código abierto desarrollado por **ZIDRAVE.NET en Perú**.

## Características

- Editor de texto ligero para terminal.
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

## Implementaciones disponibles

### 1. Versión original NASM — Linux x86-64

La primera implementación de EDITE fue desarrollada íntegramente en ensamblador x86-64 utilizando NASM.

Se comunica directamente con el kernel de Linux mediante llamadas al sistema y está diseñada para funcionar sin depender de bibliotecas externas como glibc.

Esta versión representa la implementación original del proyecto.

### 2. Implementación Python 3 — multiplataforma (en desarrollo)

Además de la versión original escrita en ensamblador NASM para Linux, el proyecto incorpora una **implementación alternativa de EDITE en Python 3**.

El objetivo de esta versión es conservar la experiencia de edición en terminal de EDITE y ampliar su alcance a diferentes sistemas operativos y arquitecturas mediante un único archivo Python que detecte la plataforma en la que se está ejecutando y utilice el mecanismo de entrada y control de terminal correspondiente.

**Plataformas objetivo:**

- Linux (incluyendo Debian, Ubuntu, Arch Linux, Fedora y otras distribuciones).
- Raspberry Pi OS y otros sistemas Linux sobre ARM y ARM64.
- macOS.
- Windows 10/11, en terminales compatibles.
- Otros sistemas que dispongan de Python 3 y de una terminal interactiva compatible, sujeto a adaptación y pruebas.

La implementación utiliza la biblioteca estándar de Python; no requiere paquetes externos para su ejecución como código fuente.

**Estado:** versión en desarrollo y validación. La compatibilidad con cada sistema operativo, arquitectura y emulador de terminal debe comprobarse mediante pruebas reales.

Esta implementación Python es una alternativa al programa original en ensamblador: no reemplaza ni modifica la versión NASM.

#### Ejecutar la versión Python 3

Con Python 3 instalado:

```bash
python3 src/EDITE.py archivo.txt
```

En Windows:

```powershell
py src/EDITE.py archivo.txt
```

También se está evaluando la generación de ejecutables independientes que incluyan el intérprete de Python. Estos binarios se distribuirán por separado para cada sistema operativo y arquitectura compatible; no existe un único ejecutable que funcione directamente en todas las plataformas.

### 3. Implementación Rust — ejecutable nativo

EDITE también cuenta con una **implementación alternativa desarrollada en Rust**, ubicada en la carpeta:

```text
src/rust/
```

Esta versión permite compilar EDITE como un ejecutable nativo utilizando el sistema de construcción Cargo.

El objetivo es conservar las principales características y el funcionamiento del editor, ofreciendo una alternativa a las implementaciones NASM y Python.

**Tecnologías utilizadas:**

- Lenguaje Rust.
- Cargo para gestionar la compilación y las dependencias.
- Crossterm para las funciones de terminal.
- libc para determinadas funciones específicas de sistemas Unix.

**Estado:** implementación compilable y ejecutable en Linux, probada por el desarrollador. La compatibilidad con otros sistemas operativos y arquitecturas debe verificarse mediante pruebas específicas.

#### Requisitos

- Rust instalado.
- Cargo.
- Conexión a Internet durante la primera compilación, si es necesario descargar las dependencias.

#### Compilar la versión Rust

Desde la raíz del repositorio:

```bash
cd src/rust
cargo build --release
```

El ejecutable compilado se encontrará en:

```text
target/release/edite
```

Para ejecutarlo:

```bash
./target/release/edite archivo.txt
```

Para compilar nuevamente después de modificar el código:

```bash
cargo build --release
```

El proyecto utiliza el perfil de compilación optimizado para generar un ejecutable de distribución.

La implementación Rust es independiente de las versiones NASM y Python, aunque comparte con ellas el objetivo de ofrecer las funciones principales de EDITE.

## ¿Por qué EDITE?

EDITE propone una alternativa diferente para la edición de texto en terminal: un editor práctico que explora distintas tecnologías de desarrollo, desde el ensamblador de bajo nivel hasta lenguajes modernos como Python y Rust.

Sus objetivos principales son:

- Mantener el editor ligero.
- Evitar dependencias de ejecución innecesarias cuando sea posible.
- Aprovechar las capacidades de cada lenguaje de implementación.
- Ofrecer herramientas útiles de edición mediante una interfaz sencilla.
- Demostrar las posibilidades del ensamblador y de los lenguajes modernos en el desarrollo de aplicaciones de terminal.

## EDITE frente a otros editores de terminal

En Linux existen excelentes editores de texto para terminal. EDITE tiene su propio enfoque de desarrollo y busca ofrecer una alternativa independiente.

| Editor | Enfoque principal |
|---|---|
| **EDITE** | Editor de terminal con implementaciones en NASM, Python y Rust |
| **GNU nano** | Editor de terminal sencillo y accesible |
| **Vim** | Editor modal con amplias posibilidades de personalización |
| **Micro** | Editor moderno de terminal con atajos familiares |

EDITE no pretende reemplazar a estos editores consolidados. Ofrece un proyecto independiente enfocado en la edición de texto en terminal y en el desarrollo de software mediante diferentes lenguajes.

## Descargas

Puedes descargar EDITE ya compilado o construirlo tú mismo a partir del código fuente.

### Versión original NASM — Linux x86-64

Visita la sección [EDITE Releases](https://github.com/zidrave/edite/releases) para descargar la última versión disponible de la edición original.

Los binarios NASM publicados están destinados a sistemas Linux de 64 bits compatibles.

### Versión Python 3 — multiplataforma en desarrollo

El código fuente Python se encuentra en el repositorio. Los ejecutables empaquetados, si se publican, estarán separados por sistema operativo y arquitectura.

### Versión Rust — compilación nativa

El código fuente Rust se encuentra en:

```text
src/rust/
```

Puedes compilarlo directamente siguiendo las instrucciones de esta documentación. El ejecutable se genera dentro de `target/release/`.

## Requisitos

### Para ejecutar EDITE — versión NASM

- Linux de 64 bits (x86-64).
- Un emulador de terminal compatible con secuencias ANSI y las funciones de entrada utilizadas por el editor.

### Para ejecutar EDITE — versión Python 3

- Python 3 compatible con la versión del código.
- Una terminal interactiva compatible con las funciones de entrada y las secuencias de control utilizadas por EDITE.
- En Windows, una consola compatible con el modo de terminal utilizado por la implementación.

### Para ejecutar EDITE — versión Rust

- Un sistema compatible con el binario generado.
- Un emulador de terminal compatible con las funciones de entrada y las secuencias de control utilizadas por EDITE.

### Para compilar la versión NASM

- Ensamblador NASM.
- Enlazador GNU (`ld`).
- Entorno de desarrollo Linux x86-64.

### Para compilar la versión Rust

- Compilador Rust (`rustc`).
- Gestor de paquetes y compilación Cargo.
- Acceso a las dependencias del proyecto.

La versión Python no necesita compilación para ejecutarse como código fuente.

## Compilación desde el código fuente

Clona el repositorio:

```bash
git clone https://github.com/zidrave/edite.git
cd edite
```

### Compilar la versión NASM

Ensamblar el código fuente:

```bash
nasm -f elf64 src/edite.asm -o edite.o
```

Generar el ejecutable:

```bash
ld edite.o -o edite
```

### Compilar la versión Rust

Entrar en la carpeta correspondiente:

```bash
cd src/rust
```

Compilar en modo release:

```bash
cargo build --release
```

El ejecutable generado estará disponible en:

```text
target/release/edite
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

Si utilizas la versión Rust desde su carpeta de compilación:

```bash
./target/release/edite archivo.txt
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

La compatibilidad depende de la implementación de EDITE que se utilice.

### Edición original en ensamblador NASM

Está desarrollada para **Linux x86-64** y utiliza llamadas directas al kernel de Linux, sin depender de bibliotecas externas como glibc.

Está diseñada para funcionar en distribuciones Linux de 64 bits, incluyendo Debian, Ubuntu, Arch Linux, Manjaro, Fedora y Linux Mint.

### Implementación alternativa en Python 3

Está siendo adaptada para funcionar en Linux, Raspberry Pi (ARM/ARM64), macOS y Windows, además de otros sistemas compatibles con Python 3.

La compatibilidad final depende del intérprete disponible, la arquitectura, las capacidades de la terminal y las pruebas realizadas en cada plataforma.

### Implementación alternativa en Rust

La versión Rust se compila mediante Cargo y genera un ejecutable nativo para la plataforma de compilación.

Su funcionamiento ha sido comprobado por el desarrollador en Linux. La compatibilidad con otros sistemas operativos y arquitecturas requiere compilación y pruebas específicas.

## Limitaciones actuales

- Capacidad del búfer principal de edición: 4 MiB.
- Capacidad del portapapeles interno: 1 MiB.
- La integración con el portapapeles del sistema mediante OSC 52 depende de la compatibilidad del terminal.
- Algunas características y comportamientos pueden presentar diferencias entre las distintas implementaciones.

## Estructura del proyecto

```text
edite/
├── README.md
├── LICENSE
├── .gitignore
├── src/
│   ├── edite.asm
│   ├── python3/
│   │   └── edite.py
│   └── rust/
│       ├── edite.rs
│       └── Cargo.toml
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

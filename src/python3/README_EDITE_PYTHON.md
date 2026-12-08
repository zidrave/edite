# EDITE — versión Python 3

Reimplementación de EDITE basada en `EDITE_especificacion_y_prompt_maestro.md` y contrastada con la fuente `edite(1).asm`.

## Requisitos

- Linux con Python 3.8 o posterior.
- Terminal interactiva compatible con secuencias ANSI/xterm.
- No requiere paquetes externos.

## Ejecutar

```bash
chmod +x edite.py
./edite.py archivo.txt
```

O:

```bash
python3 edite.py archivo.txt
```

Si se omite el archivo, muestra `Uso: edite <archivo>`. Si el archivo no existe, abre un documento nuevo. `Ctrl+S` guarda y `Ctrl+Q` sale; con cambios pendientes, hay que pulsar `Ctrl+Q` dos veces.

## Funciones incluidas

- Buffer principal `bytearray`, posiciones de cursor por byte y conservación de bytes originales al abrir/guardar.
- Límite de 4.194.303 bytes y protección de archivos truncados o con error de lectura.
- Pantalla alternativa, modo de terminal sin eco/canonical, cabecera roja, números de línea, estado inferior y modal de ayuda.
- Movimiento por caracteres UTF-8, Home/End, Ctrl+Home/End, movimiento vertical con columna objetivo, Page Up/Down y movimiento por palabras.
- Selección con Shift, Ctrl+A, Alt+A, Alt+U, Alt+L y Esc.
- Escritura, Enter con autoindent, Ctrl+J, Backspace, Delete, Ctrl+W, Ctrl+K, Ctrl+D, Tab y Shift+Tab.
- Alt+Arriba/Abajo para mover líneas.
- Copiar/cortar/pegar interno, bracketed paste, normalización CRLF/CR al pegar y OSC 52 (excepto `TERM=linux`).
- Búsqueda ASCII case-insensitive, F3 y salto a línea.
- Undo/redo por operaciones de inserción/borrado con límites de historial.
- Restauración del modo de terminal al salir normalmente.

## Atajos

| Tecla | Acción |
|---|---|
| Flechas | Mover cursor; con Shift seleccionan |
| Ctrl+Izq/Der | Saltar palabras |
| Home / End | Inicio inteligente / fin de línea |
| Ctrl+Home / Ctrl+End | Inicio / fin del documento |
| Page Up / Page Down | Mover una página |
| Ctrl+A | Seleccionar todo |
| Alt+A | Activar/desactivar marca |
| Alt+U / Alt+L | Deseleccionar / seleccionar línea |
| Ctrl+C / Ctrl+X / Ctrl+V | Copiar / cortar / pegar |
| Ctrl+D | Duplicar línea |
| Ctrl+Z / Ctrl+Y | Deshacer / rehacer |
| Ctrl+S / Ctrl+Q | Guardar / salir |
| Ctrl+F / F3 | Buscar / siguiente coincidencia |
| Ctrl+G | Ir a línea |
| Ctrl+N | Mostrar/ocultar números |
| F1 / Ctrl+H | Ayuda |
| Enter / Ctrl+J | Nueva línea / nueva línea debajo |
| Ctrl+K / Ctrl+W | Borrar línea / palabra anterior |
| Backspace / Delete | Borrar carácter |
| Tab / Shift+Tab | Indentar / quitar sangría |
| Alt+Arriba / Alt+Abajo | Mover línea |
| Esc | Cancelar selección |

## Estado de equivalencia

Esta es una **primera versión funcional para pruebas**, no una certificación de equivalencia 100 % con el ensamblador. En particular, el agrupamiento temporal de undo/redo y algunos detalles de selección/indentación y renderizado pueden diferir del ASM. La interfaz y el conjunto principal de comandos están implementados, pero hace falta comparar ambas versiones con las mismas secuencias de teclado y `cmp` sobre los archivos guardados para declarar paridad.

La versión Python no tendrá el mismo tamaño de ejecutable ni el mismo consumo de memoria que el ELF estático NASM. Se ejecuta mediante el intérprete Python 3.

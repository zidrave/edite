# EDITE — Especificación de equivalencia y prompt maestro de reimplementación

**Documento preparado a partir de:** `edite(1).asm`  
**Versión declarada en el código:** `edite.asm v2`  
**Tamaño de la fuente analizada:** 4.113 líneas / 76.045 bytes  
**Autoría que muestra el programa:** ZIDRAVE.NET  
**Objetivo:** recrear EDITE en otro lenguaje conservando su comportamiento observable, interfaz, atajos y límites.

---

# PARTE I — INSTRUCCIONES PARA LA IA QUE HARÁ LA REIMPLEMENTACIÓN

## 1. Prompt maestro (copiar y entregar junto con `edite(1).asm`)

Actúa como un ingeniero senior especializado en editores de terminal, programación de sistemas, TUI, POSIX, UTF-8 y compatibilidad de software.

Te entrego el código fuente original `edite(1).asm`. Es la implementación de referencia y la autoridad principal para determinar el comportamiento. Debes estudiar el archivo completo antes de escribir código. No te bases solamente en este documento ni en una descripción superficial.

Tu tarea es crear una reimplementación de **EDITE**, conservando el comportamiento observable de la versión ASM. El nuevo programa puede escribirse preferentemente en **C para Linux x86-64**, o en Python si existe una razón concreta. No hagas una versión inspirada, simplificada o modernizada: debe ser una recreación funcional fiel.

### Reglas obligatorias

1. **No elimines funciones.** Implementa todas las operaciones, combinaciones de teclas, estados, mensajes, colores, desplazamientos, selección, portapapeles y reglas de edición descritas aquí y presentes en el ASM.
2. **No inventes atajos ni cambies los existentes.** Las teclas deben producir las mismas acciones que en el original.
3. **No cambies el aspecto de la interfaz.** Conserva la barra superior roja, barra inferior verde/amarilla/cian, margen de números, selección invertida, modal azul, cursor, textos y distribución.
4. **No cambies las reglas de movimiento.** En particular: Home inteligente, End, Ctrl+Home/End, columnas verticales objetivo, tabuladores y movimiento por palabras.
5. **No cambies el modelo de selección.** Debe ser una selección por rango de bytes UTF-8, con ancla y cursor, selección por Shift y modo de marca Alt+A.
6. **No sustituyas el algoritmo de undo/redo por una implementación que agrupe de otra manera.** Conserva el concepto de operaciones por rangos, grupos de edición, deshacer inverso y rehacer hacia delante.
7. **No conviertas el archivo a texto Unicode normalizado.** El contenido debe conservar los bytes originales. No normalices NFC/NFD, no conviertas CRLF globalmente y no cambies la codificación del archivo.
8. **No uses una abstracción de interfaz que altere los colores o el comportamiento.** Se permite usar bibliotecas si se demuestra que reproducen la interfaz y los eventos exactamente. La opción preferida es C con POSIX `termios`, `poll`, `read`/`write` y secuencias ANSI/VT100 explícitas.
9. **No declares compatibilidad completa antes de probarla.** Debes compilar, ejecutar y probar el programa en una terminal Linux real o proporcionar instrucciones reproducibles para hacerlo.
10. **No entregues pseudocódigo ni funciones vacías.** Entrega el proyecto completo y compilable.
11. **No reemplaces funciones complejas por aproximaciones.** Si una conducta del ASM es peculiar, consérvala. No la “corrijas” silenciosamente.
12. Si el código ASM y este documento parecen diferir, inspecciona el bloque correspondiente del ASM y documenta qué comportamiento has seguido. El ASM prevalece.
13. Antes de programar, crea una tabla de trazabilidad: función ASM → función nueva → pruebas de equivalencia.
14. Después de programar, realiza una auditoría de cada atajo y una prueba de regresión de edición, guardado, UTF-8, selección, undo/redo y redimensionamiento.

### Lenguaje y arquitectura recomendados

Preferencia: **C11 o C17 para Linux/POSIX**.

- Mantén el modelo de datos como un búfer de bytes (`uint8_t *`), no como una cadena C terminada en NUL.
- Mantén `text_len` independiente del contenido; el archivo puede contener bytes NUL.
- Usa `termios` para modo de entrada sin canonical/echo/signal, `ioctl(TIOCGWINSZ)` para tamaño, `poll()` para detectar entrada, `read()` y `write()` para E/S.
- Emite las secuencias ANSI directamente, en lugar de depender de ncurses, salvo que puedas demostrar equivalencia visual y de entrada.
- Usa `sigaction(SIGWINCH, ...)` para detectar cambios de tamaño y forzar redibujado.
- Separa el código en módulos: `main`, `terminal`, `input`, `buffer`, `selection`, `undo`, `clipboard`, `commands`, `render`, `fileio`.
- No introduzcas dependencias externas innecesarias.

Si implementas en Python:
- El contenido del archivo debe seguir siendo `bytes`/`bytearray`, nunca `str` como almacenamiento principal.
- Usa `os.read`, `os.write`, `termios`, `fcntl.ioctl`, `select.poll` o `select`, y secuencias ANSI explícitas.
- Trata UTF-8 como bytes para las posiciones, búsquedas y operaciones de edición.
- No permitas que los índices de caracteres de Python cambien la semántica de los índices de bytes del ASM.
- Documenta el coste de memoria y la forma de distribuirlo. No afirmes que tendrá el mismo tamaño binario que el ASM.

### Entregables obligatorios

1. Código fuente completo.
2. Estructura de carpetas clara.
3. Instrucciones exactas de compilación/ejecución.
4. Tabla de todos los atajos.
5. Documento breve de arquitectura y estructuras de datos.
6. Pruebas automatizadas o un script de pruebas manuales reproducibles.
7. Tabla de equivalencia con cada función principal del ASM.
8. Lista explícita de cualquier diferencia inevitable o no resuelta. No ocultes diferencias.

### Criterio de aceptación

La reimplementación solo se considera fiel cuando:
- Los mismos archivos muestran el mismo contenido y distribución.
- Las mismas teclas hacen lo mismo.
- La posición del cursor y el rango seleccionado coinciden.
- Las operaciones de edición producen los mismos bytes.
- Undo y redo restauran los mismos bytes y el cursor correspondiente.
- Las mismas situaciones producen los mismos mensajes.
- Los límites de archivo, portapapeles, pegado y undo se respetan.
- La pantalla se comporta igual al cambiar de tamaño.
- El terminal vuelve a su estado original al salir normalmente.
- Se prueba en una terminal compatible, incluyendo `TERM=linux` y una terminal con soporte OSC 52.

No añadas características nuevas hasta haber alcanzado esta equivalencia.

---

# PARTE II — ESPECIFICACIÓN FUNCIONAL DE EDITE

## 2. Identidad y propósito

EDITE es un editor de texto de terminal para Linux x86-64, originalmente escrito en ensamblador NASM puro. Se ejecuta con un archivo como argumento:

```bash
edite <archivo>
```

Si no se proporciona un archivo, imprime:

```text
Uso: edite <archivo>
```

y termina con código de error. Si el archivo no existe porque `openat` devuelve `ENOENT`, comienza un documento nuevo y muestra:

```text
[Archivo nuevo]
```

Requiere una terminal interactiva. Si no puede obtener/activar los atributos TTY, muestra:

```text
Error: se requiere una terminal interactiva (TTY).
```

El editor no es una interfaz gráfica. Toda la interacción se hace con teclado y pantalla de terminal.

## 3. Modelo de datos y límites exactos

El original usa un búfer de texto lineal y posiciones expresadas en **bytes**.

| Elemento | Límite/configuración |
|---|---:|
| Búfer de texto | 4.194.304 bytes reservados |
| Máximo de contenido cargado/insertado | 4.194.303 bytes |
| Portapapeles interno | 1.048.576 bytes |
| Búfer de pegado del terminal | 1.048.576 bytes |
| Entradas máximas de undo | 131.072 |
| Tamaño lógico de cada entrada undo | 48 bytes |
| Arena de datos undo | 16.777.216 bytes |
| Búfer temporal | 262.144 bytes |
| Límite de datos enviados por OSC 52 | 49.152 bytes |
| Ancho interior máximo del modal de ayuda | 60 columnas |
| Longitud máxima del prompt | 100 bytes |
| Longitud máxima de status visible/copiadо | hasta 120 bytes |

El límite de texto no es 4 MiB completos: el código deja un byte de margen y permite como máximo `BUF_CAP - 1`, es decir, **4.194.303 bytes**.

`text_len` es la longitud real en bytes. El búfer no debe depender de NUL como terminador: los datos del archivo se manejan por longitud.

### 3.1 Archivo demasiado grande o lectura incompleta

Al cargar:
- Lee hasta 4.194.303 bytes.
- Si alcanza ese límite, hace una lectura adicional de prueba de un byte.
- Si la lectura de prueba encuentra EOF, el archivo tenía exactamente el tamaño admitido y no se considera truncado.
- Si la lectura de prueba obtiene un byte, marca el archivo como truncado y muestra `[Archivo truncado: excede 4 MiB]`.
- Si ocurre un error de lectura, marca el archivo como no seguro para guardar y muestra `[Error al leer archivo]`.
- Si la apertura falla por una razón distinta de `ENOENT`, muestra el error de lectura y protege el original.

**Protección crítica:** si la carga fue incompleta o el archivo excedió el límite, Ctrl+S no debe sobrescribir el archivo original. Muestra:

```text
[No guardado: carga incompleta o archivo >4 MiB]
```

No elimines esta protección.

### 3.2 Guardado

Ctrl+S:
- Abre el archivo con escritura, creación y truncado (`O_WRONLY | O_CREAT | O_TRUNC`).
- Permisos de creación: `0644` sujetos a umask.
- Escribe todo el contenido, contemplando escrituras parciales.
- Reintenta `EINTR`.
- Comprueba errores de escritura y cierre.
- Si tiene éxito, pone `dirty = false`, desarma la confirmación de salida y muestra `[Guardado]`.
- Si falla, muestra `[Error al guardar]`.
- No cambies silenciosamente el mecanismo por guardado temporal/renombrado si el objetivo es equivalencia exacta. Si se propone una mejora de seguridad, debe ser una opción separada y no cambiar el modo compatible.

## 4. Terminal, pantalla y ciclo principal

### 4.1 Inicio de terminal

El programa:
- Obtiene el tamaño con `TIOCGWINSZ`.
- Si las filas son menores de 4, usa 24.
- Si las columnas son menores de 20, usa 80.
- Obtiene los atributos originales con `TCGETS`.
- Desactiva `ICRNL` y `IXON`.
- Mantiene `OPOST | ONLCR`.
- Desactiva `ECHO`, `ICANON` e `ISIG`.
- Configura `VMIN = 1`, `VTIME = 0`.
- Activa el modo raw equivalente del original.
- Si no puede activar el modo, informa que necesita TTY.
- Instala manejo de `SIGWINCH`.

Al entrar envía:
- `ESC[?1049h`: pantalla alternativa.
- `ESC[?2004h`: habilitar bracketed paste.
- `ESC[2J`: limpiar.
- `ESC[H`: cursor arriba a la izquierda.

Durante el dibujo:
- Oculta el cursor (`ESC[?25l`).
- Desactiva autowrap (`ESC[?7l`).
- Restablece estilo (`ESC[0m`).
- Limpia el final de línea con `ESC[K`.
- Vuelve a mostrar el cursor cuando corresponde.

Al salir normalmente:
- Restaura los atributos originales del terminal.
- Restablece estilos.
- Muestra el cursor.
- Reactiva autowrap.
- Deshabilita bracketed paste.
- Sale de pantalla alternativa (`ESC[?1049l`).

El nuevo programa debe restaurar el terminal también ante las rutas de salida por error y señales manejables, sin dejar el terminal en modo raw.

### 4.2 Ciclo de renderizado

El ciclo es:
1. Comprobar con `poll()` si hay más bytes de entrada esperando.
2. Si hay bytes pendientes, evitar redibujar entre ellos; esto hace que el pegado rápido no provoque un redibujado por cada byte.
3. Si no hay entrada pendiente, redibujar.
4. Leer y decodificar una tecla.
5. Ejecutar la acción.
6. Repetir.

La reimplementación debe conservar el comportamiento de pegado rápido y evitar parpadeos.

### 4.3 Redimensionamiento

Consultar tamaño de terminal en cada renderizado. Al cambiar el tamaño, recalcular:
- filas visibles;
- ancho del margen;
- ancho de texto;
- scroll vertical y horizontal;
- posición del cursor;
- tamaño y centrado del modal.

No fijar el editor a 80×24.

## 5. Apariencia exacta de la interfaz

La pantalla tiene tres áreas:

1. **Fila superior:** cabecera roja, texto blanco brillante en negrita.
2. **Área central:** contenido del archivo, margen opcional de números de línea y filas vacías con `~`.
3. **Última fila:** barra de estado/atajos o prompt.

### 5.1 Cabecera

Color ANSI: `ESC[41;97;1m` (fondo rojo, primer plano blanco brillante, negrita).

Contenido:

```text
 EDITE | <nombre/ruta del archivo> [Modificado]  |  Linea <actual>/<total>  |  Col <columna>
```

`[Modificado]` aparece cuando `dirty` está activo. La línea y columna mostradas son de base 1. El contador de líneas se calcula contando LF y sumando uno.

La cabecera se recorta o rellena para ocupar exactamente el ancho de terminal.

### 5.2 Margen de números de línea

Está activado por defecto. Ctrl+N alterna mostrar/ocultar.

- Color gris ANSI 256: `ESC[38;5;244m`.
- Números alineados a la derecha.
- Mínimo 3 dígitos reservados.
- Si hay más líneas, el margen crece según el número de dígitos.
- Ancho total del margen = cantidad de dígitos + 3.
- Formato visual: espacios de relleno, número, espacio, `|`, espacio.

### 5.3 Cuerpo

- La fila 1 es la cabecera.
- El cuerpo empieza en la fila 2.
- La última fila queda para estado/prompt.
- `rows_vis = altura_terminal - 2`, con mínimo 1.
- Las líneas posteriores al final del archivo se muestran con `~`.
- Cada fila de texto termina limpiando el resto de la línea con `ESC[K`.
- No hay ajuste de línea automático: las líneas largas se desplazan horizontalmente.
- La selección se muestra con texto negro sobre fondo blanco (`ESC[30;107m`).
- El estilo se restablece al salir de la selección.

### 5.4 Representación de caracteres

- LF (`0x0A`) termina una línea y no se muestra como carácter.
- TAB (`0x09`) se expande a espacios hasta el siguiente múltiplo de 4 columnas visuales.
- Los bytes de continuación UTF-8 no incrementan la columna lógica.
- Un carácter UTF-8 se trata como una unidad de movimiento de 1 a 4 bytes.
- Para el render, un carácter UTF-8 no ASCII ocupa **una columna visual** en el algoritmo original.
- Los controles ASCII menores que espacio y DEL (`0x7F`) se dibujan como punto `.`.
- Los demás bytes se emiten desde el archivo.
- No hay cálculo completo de ancho Unicode `wcwidth`: caracteres de ancho doble, combinantes y emojis pueden no alinearse como en terminales modernas. Para equivalencia, reproduce el modelo del ASM (un punto de código no ASCII = una columna), no una mejora Unicode distinta.
- El contenido del archivo se conserva en bytes. No convertir CR a LF al abrir.

### 5.5 Barra inferior

Cuando no hay prompt:
- Fondo verde (`ESC[42;30m`) si no hay cambios sin guardar.
- Fondo amarillo (`ESC[43;30m`) si hay cambios.
- Si existe mensaje de estado, este reemplaza el texto de atajos.
- Si no hay mensaje, muestra:

```text
 F1/^H Ayuda | ^S Guardar | ^Q Salir | ^F Buscar | ^G Ir | ^N Num | ^C/^X/^V | ^D Dup | ^Z/^Y Undo/Redo
```

Cuando hay prompt:
- Fondo cian (`ESC[46;30m`).
- Prompt de búsqueda: ` Buscar: `
- Prompt de ir a línea: ` Ir a linea: `
- Se muestra el texto introducido y el cursor se posiciona después de él.

Los mensajes de estado se limpian al procesar la siguiente tecla normal.

### 5.6 Modal de ayuda

F1 o Ctrl+H abre/cierra la ayuda. La ventana:
- se centra horizontal y verticalmente;
- usa fondo azul y texto blanco/negrita (`ESC[44;97;1m`);
- usa marco ASCII `+`, `-`, `|`;
- ancho exterior máximo 64 columnas (60 interiores + 4);
- altura exterior basada en 19 líneas de ayuda + 2 bordes;
- se adapta a terminales más pequeñas;
- oculta el cursor;
- cualquier tecla cierra la ayuda y se consume; no debe ejecutar además la acción normal de esa tecla.

Texto de ayuda:

```text
    COMANDOS DE EDITE (cualquier tecla cierra)
  F1 / Ctrl+H    : Abrir / cerrar esta ayuda
  Ctrl+S         : Guardar    Ctrl+Q : Salir (doble ^Q)
  Ctrl+F Buscar | F3 Siguiente | Ctrl+G Ir a linea N
  Ctrl+A Todo | Alt+U Deseleccionar | Alt+L Linea
  Alt + A        : Activar / desactivar marca + mover
  Shift+Flechas/Home/End/PgUp/PgDn : Seleccionar
  Ctrl+Izq/Der   : Saltar palabras (+Shift selecciona)
  Alt+Arriba/Abajo : Mover linea actual
  Ctrl + J       : Nueva linea abajo (autoindenta)
  Ctrl + K       : Borrar linea actual completa (Undo)
  Ctrl + C / X / V : Copiar / Cortar / Pegar (linea/sel)
  Ctrl + D       : Duplicar linea
  Ctrl + Z / Y   : Deshacer / Rehacer
  Ctrl + N       : Mostrar / ocultar numeros de linea
  Tab / Shift+Tab: Indentar / quitar sangria (con sel.)
  Ctrl+W Borra palabra | Retroceso/Supr Borra car./sel.
  Ctrl+Home/End  : Inicio / fin del archivo | PgUp/PgDn
  * Codigo hecho en Peru por ZIDRAVE.NET * (x86_64 NASM)
```

## 6. Cursor, columnas, líneas y desplazamiento

### 6.1 Posiciones

- `cursor_pos` es un índice de byte entre 0 y `text_len`.
- Las posiciones deben ajustarse a inicios/finales de caracteres UTF-8 en los movimientos de carácter.
- `cur_line` es base 0 internamente; se presenta base 1.
- `cur_col` es base 0 internamente; se presenta base 1.
- Los tabuladores avanzan a la siguiente columna múltiplo de 4.
- Cada carácter UTF-8 no ASCII cuenta como una columna en el algoritmo original.
- LF reinicia columna a 0 e incrementa línea.

### 6.2 Movimiento horizontal

- Flecha izquierda: retrocede al inicio del carácter UTF-8 anterior.
- Flecha derecha: avanza la longitud UTF-8 del carácter actual.
- Ctrl+Izquierda: movimiento por palabras hacia la izquierda.
- Ctrl+Derecha: movimiento por palabras hacia la derecha.
- La clasificación de byte para palabras es:
  - clase 0: espacio, tab, LF, CR;
  - clase 1: `_`, bytes >= `0x80`, dígitos, letras ASCII A-Z/a-z;
  - clase 2: otros símbolos ASCII.
- El algoritmo opera sobre bytes; no es segmentación lingüística Unicode completa.

### 6.3 Home y End

Home inteligente:
- Busca el inicio de la línea actual.
- Encuentra el primer carácter que no sea espacio ni tab.
- Si el cursor no está ya en ese primer carácter, salta allí.
- Si ya está en el primer carácter no blanco, salta al inicio real de línea.

End:
- Va al final del contenido de la línea actual, antes del LF si lo hay.

Ctrl+Home:
- Va al byte 0 del documento.

Ctrl+End:
- Va al final del documento (`text_len`).

### 6.4 Movimiento vertical

- Flecha arriba/abajo conserva una `goal_col` visual.
- Al iniciar movimiento vertical, si no existe una columna objetivo, se calcula a partir de la posición actual.
- En la línea destino, se intenta llegar a esa columna visual; si la línea es más corta, se queda al final.
- La columna objetivo se conserva al subir/bajar repetidamente.
- Se invalida cuando se realiza un movimiento que no sea arriba/abajo/PgUp/PgDn.
- Page Up/Page Down realizan `rows_vis - 1` movimientos verticales individuales, manteniendo la columna objetivo.

### 6.5 Scroll

- Scroll vertical sigue al cursor para mantenerlo dentro del área visible.
- Si el cursor sube por encima, `row_scroll` se ajusta hacia arriba.
- Si baja por debajo, se ajusta para mostrarlo en la última fila visible.
- Scroll horizontal sigue `cur_col` y el ancho disponible después del margen.
- No envolver líneas.

## 7. UTF-8 y edición de bytes

La implementación original:
- Detecta longitud de carácter por el byte inicial y bytes de continuación.
- Admite secuencias de 1 a 4 bytes.
- Retrocede sobre bytes de continuación para encontrar el inicio del carácter anterior.
- No valida exhaustivamente todas las reglas Unicode ni reemplaza secuencias inválidas.
- Guarda bytes sin conversión.
- La entrada de texto normal llega byte a byte y se inserta byte a byte.
- El pegado del terminal se acumula y se inserta como un único bloque.

La reimplementación debe preservar exactamente los bytes del archivo. No debe:
- normalizar Unicode;
- reemplazar caracteres inválidos;
- convertir el archivo a UTF-16;
- transformar automáticamente CRLF en LF al abrir;
- calcular posiciones con índices de caracteres Python o wchar_t si eso cambia el índice de byte.

## 8. Selección

La selección se representa con:
- `sel_anchor`: posición de byte donde comienza el ancla;
- `cursor_pos`: extremo móvil;
- `sel_active`: selección activa;
- `mark_mode`: modo de marca persistente.

El rango visual/lógico es semiabierto: `[min(anchor,cursor), max(anchor,cursor))`.

Acciones:
- Ctrl+A: seleccionar todo el documento.
- Alt+L: seleccionar línea actual.
- Alt+A: activar marca en la posición actual; después, mover el cursor extiende selección. Alt+A otra vez cancela.
- Shift + flechas/Home/End/PgUp/PgDn: extender selección.
- Alt+U: deseleccionar.
- Esc: deseleccionar.
- Si Shift no está presionado y se mueve a izquierda/derecha con selección activa (salvo movimiento Ctrl), colapsar la selección al extremo correspondiente y limpiar selección.
- Un movimiento normal que no sea ese colapso limpia la selección, salvo que `mark_mode` esté activo.
- Si el cursor vuelve al ancla con selección por Shift y no está en modo marca, la selección se desactiva.
- Seleccionar línea incluye el LF cuando la línea tiene uno.
- Seleccionar todo va de byte 0 a `text_len`.

La selección se elimina cuando se escribe o se pega; el texto nuevo ocupa el rango seleccionado.

## 9. Edición

### 9.1 Escritura normal

Cualquier byte de entrada imprimible (`>= 32`, excluyendo controles especiales) se inserta en `cursor_pos`.
- Si hay selección, primero se borra.
- Se inserta el byte recibido.
- El cursor avanza un byte.
- El grupo de undo depende del tipo de edición anterior y de si se fuerza grupo nuevo.
- Los espacios fuerzan un nuevo grupo de escritura.
- La escritura normal se procesa byte a byte, incluso si el carácter UTF-8 llega en varios bytes.

### 9.2 Enter y autoindentación

Enter:
- Si hay selección, la elimina primero.
- Encuentra el comienzo de la línea actual.
- Copia la sangría inicial formada solo por espacios y tabuladores que hay antes del cursor.
- Inserta LF y esa sangría en la posición del cursor.
- El límite de sangría copiada es 199 bytes (más LF dentro del búfer temporal).
- El cursor avanza por LF + sangría.

No implementes autoindent inteligente por llaves, Python, C, etc. Solo copia los espacios y tabs iniciales de la línea actual.

### 9.3 Ctrl+J — nueva línea debajo

- Si hay selección, la elimina primero.
- Obtiene la sangría inicial de la línea actual (mismo método que Enter).
- Mueve el cursor al final de la línea actual.
- Inserta LF + esa sangría.
- El cursor queda después de la sangría recién insertada.
- No es lo mismo que Enter en la posición actual.

### 9.4 Retroceso / Backspace

- Si hay selección, elimina todo el rango.
- Si no hay selección, borra el carácter UTF-8 inmediatamente anterior.
- El cursor queda al inicio del carácter borrado.
- En el inicio del documento no hace nada.

### 9.5 Supr / Delete

- Si hay selección, elimina el rango.
- Si no hay selección, elimina el carácter UTF-8 bajo el cursor.
- En EOF no hace nada.

### 9.6 Ctrl+W — borrar palabra anterior

- Si hay selección, elimina el rango.
- Si no hay selección, aplica el movimiento por palabras hacia la izquierda y borra el rango entre la posición original y la nueva.
- Conserva las clases de caracteres descritas en movimiento por palabras.

### 9.7 Ctrl+K — borrar línea actual

Borra la línea completa actual, incluyendo LF cuando corresponda, como una sola operación agrupada para undo. En la última línea sin LF, el algoritmo puede incluir el LF anterior para eliminar correctamente el límite de línea. Una línea vacía sin rango no produce borrado.

### 9.8 Ctrl+D — duplicar línea

Duplica la línea actual:
- Si la línea ya termina en LF, inserta la copia en el límite final de la línea.
- Si la línea no termina en LF (última línea), construye LF + contenido de la línea y lo inserta al final.
- Usa el búfer temporal; si el tamaño excede el límite temporal, no duplica.
- Limpia selección al terminar.

No debe duplicar una selección arbitraria: duplica la línea del cursor.

### 9.9 Alt+Arriba / Alt+Abajo — mover línea

Intercambia la línea actual con la anterior o siguiente:
- Alt+Arriba: subir una línea.
- Alt+Abajo: bajar una línea.
- En los extremos del documento no hace nada.
- Conserva el desplazamiento del cursor dentro del contenido de la línea, limitado al largo de contenido.
- La operación se registra para undo/redo como una operación de borrado e inserción en un grupo.
- Limpia selección al finalizar.
- No asumas que mueve un bloque de líneas seleccionado: el ASM opera sobre la línea actual.

### 9.10 Tab — indentar

Sin selección:
- Inserta espacios, no un carácter TAB.
- Inserta entre 1 y 4 espacios hasta llegar al siguiente múltiplo de 4 columnas visuales.
- Si ya está exactamente en un múltiplo de 4, inserta 4 espacios.

Con selección:
- Inserta cuatro espacios al comienzo de cada línea cubierta por la selección.
- Ajusta ancla y cursor para que la selección siga abarcando el texto seleccionado.
- Toda la operación se agrupa en undo.

### 9.11 Shift+Tab — quitar sangría

Sin selección:
- Opera en la línea actual.
- Elimina un TAB inicial, o hasta cuatro espacios iniciales.
- Si hay menos de cuatro espacios, elimina los existentes según el algoritmo.
- No elimina espacios interiores.

Con selección:
- Recorre las líneas afectadas.
- En cada línea elimina un TAB inicial o hasta cuatro espacios iniciales.
- Ajusta los extremos de selección y el cursor tras cada borrado.
- Toda la operación se agrupa en undo.

## 10. Copiar, cortar y pegar

### 10.1 Ctrl+C — copiar

- Si hay selección, copia exactamente el rango.
- Si no hay selección, copia la línea actual completa, incluyendo LF cuando exista.
- Copia como máximo 1 MiB al portapapeles interno.
- Muestra `[Copiado]`.
- Si OSC 52 está habilitado, también envía el contenido al portapapeles del terminal.

Ctrl+C es copiar; no debe enviar SIGINT ni cerrar el programa, porque `ISIG` está desactivado.

### 10.2 Ctrl+X — cortar

- Si hay selección, copia el rango y después lo elimina.
- Si no hay selección, copia y elimina la línea actual.
- Muestra `[Cortado]`.
- La copia puede también enviarse por OSC 52.

### 10.3 Ctrl+V — pegar portapapeles interno

- Pega el contenido del portapapeles interno de EDITE.
- Si hay selección, la reemplaza.
- La operación se agrupa en undo.
- Muestra `[Pegado]`.
- No es una petición al portapapeles del sistema: usa el búfer interno.

### 10.4 OSC 52

Al copiar:
- Emite `ESC ] 52 ; c ; <base64> BEL`.
- Codifica Base64.
- Envía como máximo 49.152 bytes del portapapeles.
- Solo intenta OSC 52 si `TERM` no es exactamente `linux`.
- En `TERM=linux`, desactiva OSC 52.

No presupongas que todos los emuladores aceptan OSC 52; el portapapeles interno debe funcionar siempre.

### 10.5 Pegado enviado por el terminal (bracketed paste)

El programa habilita bracketed paste al iniciar. Detecta:
- inicio: `ESC[200~`
- fin: `ESC[201~`

Durante el pegado:
- acumula hasta 1 MiB;
- no inserta byte a byte;
- al recibir fin, reemplaza la selección si existe e inserta todo como una sola operación;
- normaliza CRLF a LF;
- convierte CR aislado a LF;
- evita duplicar LF cuando recibe CR seguido de LF;
- conserva TAB;
- descarta controles ASCII menores de 32 excepto TAB, CR y LF;
- descarta DEL;
- conserva bytes >= 32, incluidos bytes UTF-8;
- muestra `[Pegado]`.

La entrada acumulada se inserta como una operación agrupada. No confundir con Ctrl+V, que pega el portapapeles interno.

## 11. Undo / Redo

El original no guarda una copia completa del documento por cada cambio. Registra operaciones de inserción y borrado por rangos.

### 11.1 Entrada lógica

Cada registro incluye:
- tipo: inserción o borrado;
- posición de byte;
- identificador de grupo;
- longitud;
- offset de los bytes originales dentro de la arena;
- posición del cursor antes de la edición.

Capacidades:
- hasta 131.072 entradas;
- arena de datos de 16 MiB.

### 11.2 Agrupación

Las ediciones se agrupan según tipo y continuidad:
- escritura normal usa un grupo de escritura;
- espacios fuerzan nuevo grupo;
- retroceso y Supr tienen tipos de edición distintos;
- las operaciones estructurales crean grupos nuevos;
- operaciones como pegar, indentar, mover línea y borrar línea deben quedar como una unidad lógica cuando así lo hace el ASM.
- `active_group_id`, `typing_gid`, `edit_kind` y `prev_kind` coordinan la agrupación.

No sustituyas esto por “un evento de teclado = una entrada undo” si cambia el resultado visible.

### 11.3 Undo

Ctrl+Z:
- toma el último grupo;
- recorre sus registros en orden inverso;
- una inserción se deshace borrando esos bytes;
- un borrado se deshace insertando los bytes guardados;
- restaura la posición de cursor almacenada por cada operación;
- limpia selección;
- muestra `[Deshecho]`.
- Si no hay historial, muestra `[Nada que deshacer]`.

### 11.4 Redo

Ctrl+Y:
- aplica el siguiente grupo en orden original;
- una inserción se rehace insertando los bytes guardados;
- un borrado se rehace eliminando el rango;
- actualiza cursor;
- limpia selección;
- muestra `[Rehecho]`.
- Si no hay redo, muestra `[Nada que rehacer]`.

### 11.5 Descarte de historial

- Una edición nueva descarta la rama redo.
- Si se excede el número de entradas o el espacio de la arena, el ASM reinicia el historial completo.
- Mantén límites finitos; no permitas crecimiento ilimitado de memoria.

## 12. Búsqueda

Ctrl+F abre el prompt de búsqueda:
- Muestra ` Buscar: ` en la barra inferior cian.
- Si ya existe una búsqueda anterior, la precarga para editarla.
- Máximo 100 bytes de prompt.
- Acepta bytes imprimibles.
- Backspace borra un carácter UTF-8 completo hacia atrás.
- Ctrl+U limpia el prompt.
- Esc cancela.
- Enter o F3 ejecuta la búsqueda.

Búsqueda:
- Empieza en `cursor_pos`.
- Busca hacia delante.
- Si llega al final sin coincidencia, vuelve al inicio y busca una sola vez.
- Comparación insensible a mayúsculas/minúsculas únicamente para ASCII A-Z.
- Los bytes no ASCII se comparan exactamente.
- Si encuentra:
  - `sel_anchor` = inicio;
  - `cursor_pos` = final;
  - activa selección;
  - desactiva mark mode;
  - muestra `[Encontrado]` o `[Encontrado (vuelta al inicio)]`.
- Si no encuentra, muestra `[No encontrado]`.

F3 fuera del prompt repite la búsqueda anterior. Si no hay búsqueda guardada, abre el prompt.

No sustituyas por regex ni por búsqueda Unicode case-folding.

## 13. Ir a línea

Ctrl+G abre el prompt:
- Barra inferior cian: ` Ir a linea: `
- Solo acepta dígitos 0-9.
- Máximo 100 bytes.
- Backspace, Ctrl+U, Esc y Enter se comportan como en búsqueda.
- Al confirmar, convierte el número y busca desde la línea 1.
- La numeración solicitada es base 1.
- Si el número supera las líneas existentes, el cursor termina en EOF.
- Limpia selección.
- El código limita el acumulado numérico al entorno de 100.000.000.

## 14. Tabla de atajos obligatoria

| Tecla | Acción |
|---|---|
| Flecha izquierda | Carácter UTF-8 anterior |
| Flecha derecha | Carácter UTF-8 siguiente |
| Flecha arriba/abajo | Línea anterior/siguiente conservando columna objetivo |
| Home | Primer no blanco; si ya está allí, inicio de línea |
| End | Fin de línea |
| Ctrl+Home | Inicio del documento |
| Ctrl+End | Fin del documento |
| Page Up / Page Down | Desplazamiento de una página menos una fila |
| Ctrl+Izquierda | Palabra anterior |
| Ctrl+Derecha | Palabra siguiente |
| Shift + movimiento | Extender selección |
| Ctrl+A | Seleccionar todo |
| Alt+A | Activar/desactivar modo marca |
| Alt+U | Deseleccionar |
| Alt+L | Seleccionar línea actual |
| Ctrl+C | Copiar selección o línea |
| Ctrl+X | Cortar selección o línea |
| Ctrl+V | Pegar portapapeles interno |
| Ctrl+D | Duplicar línea actual |
| Ctrl+Z | Undo |
| Ctrl+Y | Redo |
| Ctrl+S | Guardar |
| Ctrl+Q | Salir; si hay cambios, requiere dos pulsaciones |
| Ctrl+F | Abrir búsqueda |
| F3 | Buscar siguiente |
| Ctrl+G | Ir a línea |
| Ctrl+N | Mostrar/ocultar números |
| F1 / Ctrl+H | Ayuda |
| Esc | Cancelar selección |
| Enter | Nueva línea con autoindent |
| Ctrl+J | Insertar nueva línea debajo |
| Ctrl+K | Borrar línea actual |
| Backspace | Borrar carácter anterior o selección |
| Delete | Borrar carácter actual o selección |
| Ctrl+W | Borrar palabra anterior |
| Tab | Indentar |
| Shift+Tab | Quitar sangría |
| Alt+Arriba | Mover línea actual arriba |
| Alt+Abajo | Mover línea actual abajo |

### Confirmación de salida

Ctrl+Q:
- Si `dirty` está apagado, sale inmediatamente.
- Si hay cambios y no se ha armado confirmación, muestra `[Cambios sin guardar: ^Q otra vez para salir]`.
- Una segunda pulsación consecutiva de Ctrl+Q sale.
- Guardar limpia `dirty` y desarma confirmación.
- Las acciones de edición relevantes desarman confirmación.
- No debe salir al primer Ctrl+Q cuando existen cambios sin guardar.

## 15. Decodificación de teclado

El ASM lee bytes y reconoce:
- ESC aislado;
- secuencias CSI `ESC [ ...`;
- secuencias SS3 `ESC O ...`;
- modificadores Shift, Alt y Ctrl de secuencias xterm;
- flechas, Home, End, Page Up, Page Down, Delete, Insert;
- F1 y F3;
- Shift+Tab;
- bracketed paste begin/end;
- Alt + tecla imprimible;
- EOF de stdin.

Representación lógica interna:
- `KEY_UP`, `KEY_DOWN`, `KEY_RIGHT`, `KEY_LEFT`;
- `KEY_HOME`, `KEY_END`;
- `KEY_PGUP`, `KEY_PGDN`;
- `KEY_DEL`, `KEY_F1`, `KEY_F3`, `KEY_INS`;
- `KEY_PASTE_BEGIN`, `KEY_PASTE_END`;
- `KEY_EOF`, `KEY_NONE`;
- modificadores Shift, Alt, Ctrl.

La reimplementación debe admitir las secuencias de teclado comunes de terminal Linux/xterm y mapearlas a las acciones de la tabla. Debe distinguir ESC aislado de prefijo de secuencia mediante un timeout corto, como el original (40 ms al esperar los bytes de secuencia).

## 16. Mensajes de estado exactos

Conserva las cadenas visibles (acentos y ortografía tal como aparecen en el código original):

```text
[Guardado]
[Error al guardar]
[Error al leer archivo]
[No guardado: carga incompleta o archivo >4 MiB]
[Copiado]
[Cortado]
[Pegado]
[Todo seleccionado]
[Deseleccionado]
[Linea seleccionada]
[Linea borrada]
[Marca activa: mueve el cursor | Alt+A cancela]
[Marca desactivada]
[Numeracion activada]
[Numeracion oculta]
[Ayuda abierta: cualquier tecla cierra]
[Deshecho]
[Nada que deshacer]
[Rehecho]
[Nada que rehacer]
[Cambios sin guardar: ^Q otra vez para salir]
[Encontrado]
[Encontrado (vuelta al inicio)]
[No encontrado]
[Archivo nuevo]
[Archivo truncado: excede 4 MiB]
[Buffer lleno]
```

El código fuente limita el mensaje de estado a 120 bytes antes de terminarlo en NUL.

---

# PARTE III — DISEÑO TÉCNICO SUGERIDO PARA LA NUEVA IMPLEMENTACIÓN

## 17. Estructuras de datos equivalentes

Una implementación en C puede utilizar estructuras conceptualmente equivalentes:

```c
typedef struct {
    uint8_t *data;
    size_t len;
    size_t capacity;
} TextBuffer;

typedef struct {
    bool active;
    bool mark_mode;
    size_t anchor;       /* byte offset */
    size_t cursor;       /* byte offset */
} Selection;

typedef struct {
    uint8_t type;        /* INSERT o DELETE */
    size_t pos;
    uint64_t group_id;
    size_t len;
    size_t data_offset;
    size_t cursor_before;
} UndoEntry;

typedef struct {
    uint8_t *bytes;
    size_t len;
    size_t capacity;
} Clipboard;
```

El diseño final puede diferir internamente, pero el resultado debe mantener las mismas reglas. Las posiciones que se comparan con el ASM son offsets de bytes.

## 18. Módulos sugeridos

```text
edite/
├── README.md
├── LICENSE
├── Makefile
├── src/
│   ├── main.c
│   ├── editor.h
│   ├── editor.c
│   ├── terminal.c
│   ├── terminal.h
│   ├── input.c
│   ├── input.h
│   ├── buffer.c
│   ├── buffer.h
│   ├── selection.c
│   ├── undo.c
│   ├── clipboard.c
│   ├── commands.c
│   ├── render.c
│   └── fileio.c
└── tests/
    ├── test_buffer.c
    ├── test_undo.c
    ├── test_utf8.c
    └── regression.sh
```

No es obligatorio utilizar exactamente esta estructura, pero el código debe estar separado por responsabilidades y ser mantenible.

## 19. Funciones ASM que deben tener correspondencia

La IA debe revisar el archivo fuente y crear una correspondencia al menos para estas funciones:

| Función ASM | Responsabilidad que debe conservar |
|---|---|
| `_start` | Argumentos, inicialización y ciclo principal |
| `load_file` | Carga limitada, detección de truncamiento y errores |
| `save_file` | Guardado, escrituras parciales y protección del original |
| `get_winsize` | Tamaño de terminal |
| `enable_raw_mode` | Modo raw equivalente |
| `restore_termios` | Restauración |
| `install_sigwinch` | Redimensionamiento |
| `input_pending` | Detección de bytes pendientes |
| `read_byte` / `read_key` | Entrada y secuencias de teclado |
| `char_len_at` | Longitud de carácter UTF-8 |
| `prev_char_start` | Inicio del carácter anterior |
| `char_class` | Clasificación de palabras |
| `vis_col_at` | Columna visual y tabuladores |
| `pos_at_vcol` | Posición por columna visual |
| `get_current_line_bounds` | Límites de línea |
| `build_newline_indent` | Autoindentación |
| `clear_selection` / `has_selection` | Estado de selección |
| `get_sel_range` | Normalización de rango |
| `do_select_line` / `do_select_all` | Selección de línea/todo |
| `toggle_mark_mode` | Modo marca |
| `move_home_vscode` / `move_end_vscode` | Home/End |
| `move_cursor_up` / `move_cursor_down` | Movimiento vertical |
| `page_move` | Page Up/Down |
| `word_left_impl` / `word_right_impl` | Movimiento por palabras |
| `choose_group` / `record_edit` | Agrupación e historial |
| `insert_bytes` / `delete_bytes` / `delete_range` | Primitivas de edición |
| `do_undo` / `do_redo` | Historial |
| `do_delete_current_line` | Ctrl+K |
| `do_copy` / `do_cut` / `do_paste` | Portapapeles |
| `send_osc52` | Portapapeles del terminal |
| `paste_begin` / `paste_add` / `paste_end` | Bracketed paste |
| `do_duplicate_line` | Ctrl+D |
| `swap_lines_block` | Alt+Arriba/Abajo |
| `do_tab` | Tab y Shift+Tab |
| `open_search_prompt` / `do_find_next` | Búsqueda |
| `do_goto_line` | Ir a línea |
| `compute_metrics` | Métricas de línea/columna/selección |
| `update_scrolls` | Scroll |
| `render_help_modal` | Modal |
| `render_screen` | Renderizado completo |
| `handle_key` | Despacho de comandos y estado |

La IA debe inspeccionar también cualquier rutina auxiliar o etiqueta local no listada aquí. La tabla no sustituye la lectura del código.

---

# PARTE IV — PRUEBAS DE EQUIVALENCIA OBLIGATORIAS

## 20. Casos de prueba de archivo

1. Abrir un archivo vacío.
2. Abrir un archivo inexistente.
3. Abrir un archivo de pocos bytes.
4. Abrir un archivo con LF.
5. Abrir un archivo con CRLF y comprobar que los bytes CR se conservan.
6. Abrir un archivo con tabuladores.
7. Abrir un archivo con caracteres UTF-8 de 2, 3 y 4 bytes.
8. Abrir un archivo con bytes NUL, si el entorno de prueba lo permite.
9. Abrir un archivo exactamente de 4.194.303 bytes.
10. Abrir un archivo de 4.194.304 bytes o mayor: debe detectarse truncamiento y no permitir sobrescribirlo.
11. Simular error de lectura y comprobar protección del archivo.
12. Guardar archivo nuevo y archivo existente.
13. Simular error de escritura.

## 21. Casos de cursor y selección

1. Mover a izquierda/derecha sobre ASCII.
2. Mover a izquierda/derecha sobre caracteres UTF-8 multibyte.
3. Mover arriba/abajo entre líneas de distinta longitud.
4. Verificar que la columna objetivo se conserva.
5. Verificar Home inteligente en línea indentada.
6. Verificar End y Ctrl+End.
7. Verificar Ctrl+Home.
8. Verificar Ctrl+Izquierda/Derecha sobre palabras, espacios y símbolos.
9. Seleccionar con Shift+flechas.
10. Seleccionar con Alt+A y mover.
11. Cancelar con Alt+A, Alt+U y Esc.
12. Seleccionar línea y todo.
13. Colapsar selección con flecha izquierda/derecha.
14. Escribir sobre selección y verificar reemplazo exacto.

## 22. Casos de edición e historial

1. Insertar caracteres consecutivos y deshacer/rehacer.
2. Insertar espacios y verificar agrupación.
3. Retroceso consecutivo.
4. Supr consecutivo.
5. Enter con sangría de espacios.
6. Enter con sangría de tabs.
7. Ctrl+J en mitad de una línea.
8. Ctrl+K en primera, intermedia y última línea.
9. Ctrl+D en línea con LF y sin LF.
10. Alt+Arriba/Abajo en medio y extremos.
11. Tab sin selección en columnas 0, 1, 2 y 3.
12. Tab con selección multilínea.
13. Shift+Tab con espacios y tabulador.
14. Pegar y deshacer como una sola operación.
15. Editar después de undo y verificar que redo se descarta.
16. Forzar límites de historial y verificar el reinicio seguro.

## 23. Casos de portapapeles

1. Ctrl+C con selección.
2. Ctrl+C sin selección: copia línea.
3. Ctrl+X con selección.
4. Ctrl+X sin selección.
5. Ctrl+V interno.
6. Bracketed paste con LF.
7. Bracketed paste con CRLF.
8. Bracketed paste con CR aislado.
9. Bracketed paste con tabuladores.
10. Bracketed paste con controles que deben filtrarse.
11. Pegado de más de 1 MiB.
12. OSC 52 en terminal compatible.
13. `TERM=linux`: no emitir OSC 52.
14. Verificar que Ctrl+C nunca termina el programa.

## 24. Casos de interfaz

1. Terminal 80×24.
2. Terminal estrecha.
3. Terminal alta.
4. Terminal muy pequeña.
5. Archivo largo: scroll vertical.
6. Línea larga: scroll horizontal.
7. Ocultar/mostrar números.
8. Barra superior con nombre largo.
9. Barra inferior con status largo.
10. Modal de ayuda centrado.
11. Redimensionar con SIGWINCH.
12. Comprobar cursor visible/oculto correctamente.
13. Salir y comprobar que el terminal recupera echo, canonical y cursor.

## 25. Comparación automatizada recomendada

La mejor forma de demostrar equivalencia es probar el ASM original y la nueva versión con el mismo archivo inicial y la misma secuencia de entrada.

Para cada caso:
1. Crear un archivo inicial de bytes conocidos.
2. Ejecutar el original en un emulador de terminal.
3. Enviar secuencia de teclas.
4. Guardar y comparar bytes del archivo resultante.
5. Repetir con la nueva implementación.
6. Comparar los archivos byte por byte (`cmp`).
7. Comparar posición del cursor, selección y mensajes cuando sea posible.
8. Guardar las diferencias en un informe.

No basta con que “se vea parecido” o que compile.

---

# PARTE V — NOTAS Y LIMITACIONES QUE NO DEBEN OCULTARSE

## 26. Qué significa “idéntico”

Una reimplementación en otro lenguaje puede reproducir el comportamiento observable, pero no tendrá necesariamente:
- el mismo ejecutable;
- el mismo tamaño binario;
- la misma distribución de memoria;
- el mismo consumo de CPU;
- el mismo rendimiento interno;
- los mismos syscalls o estructura de código.

El objetivo de este proyecto es **equivalencia funcional y visual**, no identidad binaria.

## 27. Detalles peculiares del ASM que deben conservarse o documentarse

1. El editor usa bytes UTF-8 y cuenta cada carácter no ASCII como una columna visual; no calcula anchuras Unicode reales.
2. La búsqueda ignora mayúsculas/minúsculas solo para ASCII.
3. El guardado usa truncado directo del archivo y no una escritura atómica temporal.
4. El portapapeles del sistema depende de OSC 52 y puede estar bloqueado por el emulador.
5. `TERM=linux` desactiva OSC 52.
6. El archivo tiene límite real de 4.194.303 bytes.
7. El portapapeles interno y el pegado externo tienen límites de 1 MiB.
8. El historial tiene capacidad finita; si se excede, el ASM reinicia el historial.
9. El pegado externo filtra controles y normaliza saltos de línea; la apertura normal de archivos no hace esa conversión.
10. El programa está diseñado para terminal Linux y no debe presentarse como una aplicación multiplataforma sin una adaptación independiente.

## 28. Instrucción final a la IA

Antes de dar el trabajo por terminado, responde con:
- lista de funciones implementadas;
- lista de atajos probados;
- lista de pruebas de archivos y UTF-8;
- resultados de comparación byte a byte;
- prueba de undo/redo;
- prueba de resize;
- prueba de restauración del terminal;
- diferencias encontradas frente al ASM.

Si alguna característica no se pudo implementar o probar, indícalo claramente. No afirmes “100 % idéntico” sin pruebas.

**La fuente ASM adjunta sigue siendo la referencia definitiva. Este documento es una guía de especificación para acelerar la reimplementación, no una autorización para ignorar el código original.**

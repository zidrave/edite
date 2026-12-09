# EDITE Rust — auditoría de trabajo

**Estado de esta revisión: implementación parcial; no es una release validada.**

## Base utilizada

- `edite(1).asm`: autoridad del comportamiento.
- `EDITE_especificacion_y_prompt_maestro.md`: requisitos, límites y casos de prueba.
- `EDITE(1).py`: referencia secundaria de organización y comportamiento.
- `EDITE.rs`: prototipo Rust existente, corregido en esta revisión.

La fuente del programa sigue siendo un único archivo: `EDITE.rs`. `Cargo.toml` solo declara el paquete y Crossterm.

## Correcciones aplicadas en esta revisión

1. **Modo de marca Alt+A:** los movimientos normales ahora conservan el ancla mientras `mark` está activo; Shift continúa extendiendo selección y la selección normal se desactiva al volver al ancla.
2. **Colapso de selección:** izquierda/derecha sin Shift ni Ctrl colapsa al extremo correspondiente, como el despacho del ASM.
3. **Enter y Ctrl+J:** LF y sangría se insertan en una sola operación. Si había selección, su borrado queda en el mismo grupo de Undo.
4. **Grupos de Undo:** se añadió identificador de grupo y soporte para agrupar varias operaciones. Escritura consecutiva, Backspace, Delete y operaciones estructurales tienen reglas iniciales de agrupación; Tab/Shift+Tab multilínea usan un grupo común. Se mantiene el almacenamiento por bytes y posiciones de cursor.
5. **Límite del historial:** la poda se cambió para reiniciar el historial al exceder las capacidades, en lugar de eliminar silenciosamente entradas antiguas una a una.
6. **Duplicar línea:** conserva LF en líneas terminadas, añade LF antes de duplicar una última línea sin terminador y contempla la línea vacía. Se ajustó el límite del búfer temporal según la comparación con `TMP_CAP`.
7. **Tab/Shift+Tab:** con selección, incluye la línea donde comienza el ancla aunque la selección empiece a mitad de línea, respeta el extremo semiabierto y conserva el modo de marca. Sin selección, Shift+Tab ajusta la posición del cursor respecto a la sangría eliminada.
8. **Pegado externo:** normalización CRLF/CR, filtrado de controles y límite de 1 MiB se centralizaron en `filter_paste`. Se agrupa como una operación lógica.
9. **UTF-8 y render:** `utf_len`, columnas visuales y posición por columna se ajustaron al algoritmo byte a byte real del ASM, incluso para secuencias no canónicas. El render conserva bytes, omite bytes de continuación como celdas independientes, recorta tabs según el scroll horizontal y resalta LF seleccionado.
10. **Movimiento de línea:** Alt+Arriba/Abajo ahora respeta el LF final, la inserción de separador cuando la última línea no termina en LF, el desplazamiento del cursor y el límite temporal.
11. **Terminal:** se desactiva autowrap durante la sesión y un guard RAII restaura colores, cursor, bracketed paste, autowrap y raw mode al salir o durante unwinding por panic; se drenan eventos pendientes y se aceptan repeticiones de tecla.
12. **Guardado:** en Unix se solicita modo de creación `0644` sujeto a umask; se comprueban `write_all`, `flush` y `close` en Unix.
13. **Prompts:** Enter vacío cierra sin ejecutar; búsqueda informa cuando vuelve al inicio y Ctrl+G limita el acumulado a la escala de 100.000.000 descrita.
14. Se añadieron 24 pruebas unitarias para marca, selección, Enter, reemplazo, agrupación Undo, duplicación, borrado de línea, movimiento de línea, UTF-8 no canónico y filtrado de pegado.

## Trazabilidad ASM → Rust

| Rutina / área ASM | Estado actual en Rust | Observación |
|---|---|---|
| `_start` | Parcial | Argumento obligatorio y ciclo principal; no reproduce todos los detalles de inicialización. |
| `load_file` | Parcial | Límite y detección de truncamiento; falta prueba de fallos reales y lectura exacta byte a byte. |
| `save_file` | Parcial | Truncado directo, `write_all`, `flush` y comprobación explícita de cierre en Unix; falta prueba real de fallo de escritura/cierre. |
| `get_winsize` | Parcial | Tamaño consultado en cada render mediante Crossterm. |
| `enable_raw_mode` / `restore_termios` | Parcial | Crossterm gestiona raw mode; no se ha verificado equivalencia exacta de flags POSIX ni señales. |
| `install_sigwinch` | Parcial | El render vuelve a consultar el tamaño; no existe manejador explícito SIGWINCH. |
| `input_pending` / `read_byte` / `read_key` | Parcial | Crossterm decodifica eventos; no reproduce el decodificador byte a byte ni timeout ESC de 40 ms. |
| `char_len_at` / `prev_char_start` | Implementado inicialmente | Reproduce el escaneo del ASM: bytes iniciales >= `0xC0`, continuaciones consecutivas hasta cuatro; no valida Unicode. |
| `char_class` | Implementado inicialmente | Clases ASCII/bytes no ASCII. |
| `vis_col_at` | Implementado inicialmente | Recorre bytes, omite continuaciones UTF-8 y expande TAB al siguiente múltiplo de 4. |
| `pos_at_vcol` | Implementado inicialmente | Helper equivalente usado por movimiento vertical; faltan pruebas comparativas completas. |
| `get_current_line_bounds` | Implementado inicialmente | Límites de contenido y posición posterior a LF. |
| `build_newline_indent` | Parcial | Copia sangría inicial hasta 199 bytes; falta comparar casos límite con ASM. |
| `clear_selection` / `has_selection` / `get_sel_range` | Parcial | Rango semiabierto; el estado vacío de marca requiere pruebas adicionales. |
| `do_select_line` / `do_select_all` | Implementado inicialmente | Incluye LF; selección vacía desactivada. |
| `toggle_mark_mode` | Parcial | Corregido el movimiento normal con marca; falta prueba interactiva. |
| `toggle_line_nums` | Implementado inicialmente | Ctrl+N. |
| `toggle_help_modal` / `render_help_modal` | Parcial | Modal y texto base; no se comparó visualmente el centrado en terminales pequeñas. |
| `move_home_vscode` / `move_end_vscode` | Implementado inicialmente | Home inteligente y End. |
| `move_cursor_up` / `move_cursor_down` / `page_move` | Parcial | Columna objetivo; faltan pruebas de extremos y tabuladores. |
| `word_left_impl` / `word_right_impl` | Parcial | Clases similares; faltan pruebas comparativas con símbolos y UTF-8 inválido. |
| `choose_group` / `record_edit` | Parcial | Grupos por operaciones implementados, pero aún no reproduce por completo la arena circular ni todos los tipos de edición del ASM. |
| `insert_bytes` / `delete_bytes` / `delete_range` | Parcial | Sustitución por rangos con límite de buffer; falta modelar cada tipo de edición y su agrupación exacta. |
| `do_undo` / `do_redo` | Parcial | Undo inverso/redo directo por grupo; falta comparación completa de cursor y descarte de arena. |
| `do_delete_current_line` | Implementado inicialmente | Ctrl+K incluye LF y maneja la última línea vacía. |
| `do_copy` / `do_cut` / `do_paste` | Parcial | Portapapeles interno y OSC52; falta comparar los casos de selección vacía y límites. |
| `send_osc52` | Parcial | Base64 y límite; no probado con emuladores reales. |
| `paste_begin` / `paste_add` / `paste_end` | Parcial | Evento Paste de Crossterm; no usa el decodificador ASM de marcadores byte a byte. |
| `do_duplicate_line` | Corregido parcialmente | Se corrigieron los terminadores LF y línea vacía; falta prueba de TMP_CAP exacta. |
| `swap_lines_block` | Parcial | Se ajustó el intercambio para LF final/no final, límite temporal y offset del cursor; falta prueba byte a byte contra ASM. |
| `do_tab` | Parcial | Indentación multilínea agrupada; falta comparación completa de ajustes de ancla/cursor. |
| `open_search_prompt` / `do_find_next` | Parcial | Búsqueda ASCII-insensitive; falta mensaje de vuelta al inicio y pruebas de límites. |
| `do_goto_line` | Parcial | Base 1 y EOF si excede; falta límite numérico de 100.000.000. |
| `compute_metrics` / `update_scrolls` | Parcial | Métricas y scroll iniciales; no se ha comparado la pantalla con el ASM. |
| `render_screen` | Parcial | Colores, gutter, scroll, celdas de TAB/UTF-8 y LF seleccionado; aún falta comparación de capturas y cursor en terminal real. |
| `handle_key` | Parcial | Atajos principales; faltan casos de teclado y modificadores específicos del terminal. |

## Pruebas añadidas (todavía no ejecutadas)

- UTF-8 con índices en bytes.
- Columnas de TAB.
- Base64 OSC52.
- Clases de byte.
- Persistencia de Alt+A al mover cursor.
- Desactivación de selección al volver al ancla.
- Enter con sangría como una sola edición.
- Reemplazo de selección con Undo/Redo byte-exacto.
- Agrupación de varias operaciones en un Undo.
- Duplicación con LF, sin LF y línea vacía.
- Filtrado de controles y normalización de CRLF/CR en pegado.

## Pendiente antes de llamarlo completo

- Reproducir exactamente `choose_group` / `record_edit`, incluidos todos los detalles de `typing_gid`, `prev_kind`, tipos de escritura/retroceso/Supr y arena circular de 16 MiB. La agrupación actual es una aproximación estructural con `Vec`, no una reproducción literal de la arena circular.
- Corregir y validar todos los estados de selección, incluida selección por Shift combinada con movimiento vertical y marca; hay pruebas de base, pero falta una batería exhaustiva.
- Comparar `swap_lines_block` byte a byte con el ASM, especialmente las combinaciones de líneas vacías, CRLF y límites TMP_CAP.
- Replicar con precisión `paste_begin/add/end` y la entrada ESC/CSI/SS3, incluidos modificadores y timeout. Crossterm puede normalizar Ctrl+H/Ctrl+J como Backspace/Enter y no siempre permite distinguirlos del byte original.
- Implementar y verificar todos los mensajes de estado exactos, incluida búsqueda con vuelta al inicio.
- Verificar límite de prompt, límite numérico de goto, límite temporal de duplicación y límite de clipboard.
- Ajustar render, colores, celdas seleccionadas, scroll, cursor y modal mediante capturas de terminal comparadas. La lógica de celdas ya fue corregida, pero aún no se ha hecho la comparación visual.
- Añadir restauración ante señales manejables (el guard RAII ya cubre salida normal, errores de la sesión y unwinding por panic).
- Probar errores de lectura/escritura/cierre y archivos de tamaño exacto 4.194.303/4.194.304 bytes.
- Ejecutar `cargo fmt --check`, `cargo check`, `cargo test`, `cargo build --release` y pruebas interactivas en terminal Linux.
- Probar por separado Windows, macOS y ARM si se decide mantener esa meta. El ASM de referencia es Linux x86-64; la especificación no autoriza afirmar portabilidad sin estas pruebas.

## Verificación del entorno de esta sesión

En este entorno no están instalados `rustc`, `cargo` ni `rustfmt`. Por tanto **no se ha podido compilar ni ejecutar ninguna prueba Rust**. Las pruebas del archivo son casos escritos, no resultados de ejecución. No declarar esta revisión compilada o validada.

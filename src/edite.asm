; SPDX-License-Identifier: GPL-3.0-or-later
; EDITE - Terminal Text Editor
; Copyright (C) 2026 ZIDRAVE.NET
;
; This program is free software: you can redistribute it and/or modify
; it under the terms of the GNU General Public License as published by
; the Free Software Foundation, either version 3 of the License, or
; (at your option) any later version.
;
; This program is distributed in the hope that it will be useful,
; but WITHOUT ANY WARRANTY; without even the implied warranty of
; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
; See the GNU General Public License for more details.
;
; You should have received a copy of the GNU General Public License
; along with this program. If not, see:
; https://www.gnu.org/licenses/
;
; edite.asm v2 - Editor de terminal en puro x86_64 Linux (NASM)
; Ensamblar y enlazar:
;   nasm -f elf64 edite.asm -o edite.o && ld edite.o -o edite
;
; Codigo hecho en Peru por ZIDRAVE.NET  (revision v2: UTF-8, undo/redo por
; rangos, busqueda, ir a linea, pegado rapido, autoindent, portapapeles OSC52)

BITS 64
default rel

%define SYS_READ        0
%define SYS_WRITE       1
%define SYS_CLOSE       3
%define SYS_POLL        7
%define SYS_MMAP        9
%define SYS_RT_SIGACTION 13
%define SYS_IOCTL       16
%define SYS_EXIT        60
%define SYS_OPENAT      257

%define AT_FDCWD        -100
%define O_RDONLY        0
%define O_WRONLY        1
%define O_CREAT         64
%define O_TRUNC         512

%define PROT_READ       1
%define PROT_WRITE      2
%define MAP_PRIVATE     2
%define MAP_ANONYMOUS   32

%define TCGETS          0x5401
%define TCSETS          0x5402
%define TIOCGWINSZ      0x5413

%define ICRNL           256
%define IXON            1024
%define OPOST           1
%define ONLCR           4
%define ISIG            1
%define ICANON          2
%define ECHO            8
%define VTIME           5
%define VMIN            6

%define SA_RESTORER     0x04000000

%define BUF_CAP         4194304     ; 4 MiB buffer de texto
%define CLIP_CAP        1048576     ; 1 MiB portapapeles interno
%define PASTE_CAP       1048576     ; 1 MiB para pegado del terminal
%define UNDO_MAX        131072      ; entradas de undo (por rango, no por byte)
%define UNDO_ENTRY_SZ   48          ; type,pos,group,len,data_off,cursor_before
%define UNDO_DATA_CAP   16777216    ; 16 MiB de datos de undo/redo
%define TMP_CAP         262144
%define OSC52_MAX       49152
%define HELP_INNER_W    60

; teclas especiales (>= 0x100)
%define KEY_UP          0x101
%define KEY_DOWN        0x102
%define KEY_RIGHT       0x103
%define KEY_LEFT        0x104
%define KEY_HOME        0x105
%define KEY_END         0x106
%define KEY_PGUP        0x107
%define KEY_PGDN        0x108
%define KEY_DEL         0x109
%define KEY_F1          0x10A
%define KEY_F3          0x10B
%define KEY_INS         0x10C
%define KEY_PASTE_BEGIN 0x10D
%define KEY_PASTE_END   0x10E
%define KEY_EOF         0x1FE
%define KEY_NONE        0x1FF

%define MOD_SHIFT       1
%define MOD_ALT         2
%define MOD_CTRL        4

%macro EMIT 2
    lea rsi, [%1]
    mov ecx, %2
    rep movsb
%endmacro

%macro SETSTATUS 1
    lea rsi, [%1]
    mov edx, %1 %+ _l
    call set_status
%endmacro

%macro STR 2
%1  db %2
%1_l equ $ - %1
%endmacro

section .bss
    orig_termios    resb 64
    raw_termios     resb 64
    winsize         resw 4
    filename        resq 1
    file_truncated  resq 1
    raw_active      resq 1

    text_buf        resq 1
    text_len        resq 1
    cursor_pos      resq 1
    sel_active      resq 1
    sel_anchor      resq 1
    mark_mode       resq 1
    sel_lo          resq 1
    sel_hi          resq 1
    show_line_nums  resq 1
    help_open       resq 1

    clip_buf        resq 1
    clip_len        resq 1
    paste_buf       resq 1
    paste_len       resq 1
    paste_cr        resq 1
    in_paste        resq 1

    undo_buf        resq 1
    undo_data       resq 1
    undo_top        resq 1
    undo_end        resq 1
    undo_dtop       resq 1
    undo_group_seq  resq 1
    active_group_id resq 1
    typing_gid      resq 1
    edit_kind       resq 1
    prev_kind       resq 1

    row_scroll      resq 1
    col_scroll      resq 1
    dirty           resq 1
    quit_armed      resq 1
    goal_col        resq 1
    goal_valid      resq 1

    cur_line        resq 1
    cur_col         resq 1
    line_count      resq 1
    gutter_w        resq 1
    gutter_digits   resq 1
    rows_vis        resq 1
    text_w          resq 1
    chlen           resq 1

    prompt_mode     resq 1
    prompt_len      resq 1
    prompt_col      resq 1
    search_len      resq 1
    osc52_on        resq 1
    key_mods        resq 1
    key_byte        resq 1
    tmp_q1          resq 1
    tmp_q2          resq 1

    pollfd          resb 8
    sigact          resb 32
    prompt_buf      resb 128
    search_buf      resb 128
    status_msg      resb 128
    tmp_buf         resb TMP_CAP
    out_buf         resb 1048576

section .rodata
    msg_usage       db "Uso: edite <archivo>", 10
    msg_usage_len   equ $ - msg_usage

    ansi_enter      db 27, "[?1049h", 27, "[?2004h", 27, "[2J", 27, "[H"
    ansi_enter_l    equ $ - ansi_enter

    ansi_exit       db 27, "[0m", 27, "[?25h", 27, "[?7h", 27, "[?2004l", 27, "[?1049l"
    ansi_exit_l     equ $ - ansi_exit

    ansi_pre        db 27, "[?25l", 27, "[?7l", 27, "[0m"
    ansi_pre_l      equ $ - ansi_pre

    ansi_clr_eol    db 27, "[K"
    ansi_clr_eol_l  equ $ - ansi_clr_eol

    ansi_show_cur   db 27, "[?25h"
    ansi_show_l     equ $ - ansi_show_cur

    ansi_top_bar    db 27, "[41;97;1m"
    ansi_top_bar_l  equ $ - ansi_top_bar

    ansi_help_box   db 27, "[44;97;1m"
    ansi_help_box_l equ $ - ansi_help_box

    ansi_sel        db 27, "[30;107m"
    ansi_sel_l      equ $ - ansi_sel

    ansi_lnum_dim   db 27, "[38;5;244m"
    ansi_lnum_dim_l equ $ - ansi_lnum_dim

    ansi_ftr_green  db 27, "[42;30m"
    ansi_ftr_grn_l  equ $ - ansi_ftr_green

    ansi_ftr_yellow db 27, "[43;30m"
    ansi_ftr_yel_l  equ $ - ansi_ftr_yellow

    ansi_ftr_cyan   db 27, "[46;30m"
    ansi_ftr_cyan_l equ $ - ansi_ftr_cyan

    ansi_reset      db 27, "[0m"
    ansi_reset_l    equ $ - ansi_reset

    osc52_pre       db 27, "]52;c;"
    osc52_pre_l     equ $ - osc52_pre
    osc52_post      db 7
    osc52_post_l    equ $ - osc52_post

    b64_tab         db "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    spaces4         db "    "

    STR hdr_prefix,  " EDITE | "
    STR hdr_dirty,   " [Modificado]"
    STR hdr_ln_lbl,  "  |  Linea "
    STR hdr_col_lbl, ", Col "
    STR prm_search,  " Buscar: "
    STR prm_goto,    " Ir a linea: "

    STR ftr_base, " F1/^H Ayuda | ^S Guardar | ^Q Salir | ^F Buscar | ^G Ir | ^N Num | ^C/^X/^V | ^D Dup | ^Z/^Y Undo/Redo "

    STR help_title, "    COMANDOS DE EDITE (cualquier tecla cierra)"
    STR help_l01, "  F1 / Ctrl+H    : Abrir / cerrar esta ayuda"
    STR help_l02, "  Ctrl+S         : Guardar    Ctrl+Q : Salir (doble ^Q)"
    STR help_l03, "  Ctrl+F Buscar | F3 Siguiente | Ctrl+G Ir a linea N"
    STR help_l04, "  Ctrl+A Todo | Alt+U Deseleccionar | Alt+L Linea"
    STR help_l05, "  Alt + A        : Activar / desactivar marca + mover"
    STR help_l06, "  Shift+Flechas/Home/End/PgUp/PgDn : Seleccionar"
    STR help_l07, "  Ctrl+Izq/Der   : Saltar palabras (+Shift selecciona)"
    STR help_l08, "  Alt+Arriba/Abajo : Mover linea actual"
    STR help_l09, "  Ctrl + J       : Nueva linea abajo (autoindenta)"
    STR help_l10, "  Ctrl + K       : Borrar linea actual completa (Undo)"
    STR help_l11, "  Ctrl + C / X / V : Copiar / Cortar / Pegar (linea/sel)"
    STR help_l12, "  Ctrl + D       : Duplicar linea"
    STR help_l13, "  Ctrl + Z / Y   : Deshacer / Rehacer"
    STR help_l14, "  Ctrl + N       : Mostrar / ocultar numeros de linea"
    STR help_l15, "  Tab / Shift+Tab: Indentar / quitar sangria (con sel.)"
    STR help_l16, "  Ctrl+W Borra palabra | Retroceso/Supr Borra car./sel."
    STR help_l17, "  Ctrl+Home/End  : Inicio / fin del archivo | PgUp/PgDn"
    STR help_footer, "  * Codigo hecho en Peru por ZIDRAVE.NET * (x86_64 NASM)"

    STR msg_saved,     " [Guardado]"
    STR msg_save_err,  " [Error al guardar]"
    STR msg_read_err,  " [Error al leer archivo]"
    STR msg_no_save_trunc, " [No guardado: carga incompleta o archivo >4 MiB]"
    msg_tty_err       db "Error: se requiere una terminal interactiva (TTY).", 10
    msg_tty_err_l     equ $ - msg_tty_err
    STR msg_copied,    " [Copiado]"
    STR msg_cut,       " [Cortado]"
    STR msg_pasted,    " [Pegado]"
    STR msg_sel_all,   " [Todo seleccionado]"
    STR msg_sel_none,  " [Deseleccionado]"
    STR msg_sel_line,  " [Linea seleccionada]"
    STR msg_line_del,  " [Linea borrada]"
    STR msg_mark_on,   " [Marca activa: mueve el cursor | Alt+A cancela]"
    STR msg_mark_off,  " [Marca desactivada]"
    STR msg_lnum_on,   " [Numeracion activada]"
    STR msg_lnum_off,  " [Numeracion oculta]"
    STR msg_help_on,   " [Ayuda abierta: cualquier tecla cierra]"
    STR msg_undo_ok,   " [Deshecho]"
    STR msg_undo_empty," [Nada que deshacer]"
    STR msg_redo_ok,   " [Rehecho]"
    STR msg_redo_empty," [Nada que rehacer]"
    STR msg_unsaved,   " [Cambios sin guardar: ^Q otra vez para salir]"
    STR msg_found,     " [Encontrado]"
    STR msg_wrapped,   " [Encontrado (vuelta al inicio)]"
    STR msg_notfound,  " [No encontrado]"
    STR msg_newfile,   " [Archivo nuevo]"
    STR msg_trunc,     " [Archivo truncado: excede 4 MiB]"
    STR msg_full,      " [Buffer lleno]"

    help_lines_ptr  dq help_title, help_l01, help_l02, help_l03, help_l04, help_l05
                    dq help_l06, help_l07, help_l08, help_l09, help_l10, help_l11
                    dq help_l12, help_l13, help_l14, help_l15, help_l16, help_l17
                    dq help_footer

    help_lines_len  dq help_title_l, help_l01_l, help_l02_l, help_l03_l, help_l04_l, help_l05_l
                    dq help_l06_l, help_l07_l, help_l08_l, help_l09_l, help_l10_l, help_l11_l
                    dq help_l12_l, help_l13_l, help_l14_l, help_l15_l, help_l16_l, help_l17_l
                    dq help_footer_l

%define HELP_LINE_CNT 19

section .text
global _start

; ============================================================ inicio
_start:
    mov rdi, [rsp]
    cmp rdi, 2
    jl .bad_usage

    mov rax, [rsp + 16]
    mov [filename], rax

    ; el portapapeles OSC52 se desactiva en la consola Linux pura (TERM=linux)
    mov qword [osc52_on], 1
    lea rsi, [rsp + rdi*8 + 16]
.env_loop:
    mov rax, [rsi]
    test rax, rax
    jz .env_done
    cmp byte [rax], 'T'
    jne .env_next
    cmp byte [rax + 1], 'E'
    jne .env_next
    cmp byte [rax + 2], 'R'
    jne .env_next
    cmp byte [rax + 3], 'M'
    jne .env_next
    cmp byte [rax + 4], '='
    jne .env_next
    cmp byte [rax + 5], 'l'
    jne .env_next
    cmp byte [rax + 6], 'i'
    jne .env_next
    cmp byte [rax + 7], 'n'
    jne .env_next
    cmp byte [rax + 8], 'u'
    jne .env_next
    cmp byte [rax + 9], 'x'
    jne .env_next
    mov qword [osc52_on], 0
.env_next:
    add rsi, 8
    jmp .env_loop
.env_done:

    mov rsi, BUF_CAP
    call alloc_anon
    mov [text_buf], rax
    mov rsi, CLIP_CAP
    call alloc_anon
    mov [clip_buf], rax
    mov rsi, PASTE_CAP
    call alloc_anon
    mov [paste_buf], rax
    mov rsi, UNDO_MAX * UNDO_ENTRY_SZ
    call alloc_anon
    mov [undo_buf], rax
    mov rsi, UNDO_DATA_CAP
    call alloc_anon
    mov [undo_data], rax

    mov qword [show_line_nums], 1
    mov qword [undo_group_seq], 1
    mov qword [gutter_w], 6
    mov qword [gutter_digits], 3
    mov qword [rows_vis], 20
    mov byte [status_msg], 0

    call load_file
    call get_winsize
    call enable_raw_mode
    test rax, rax
    js .tty_error
    call install_sigwinch

    mov rax, SYS_WRITE
    mov rdi, 1
    lea rsi, [ansi_enter]
    mov rdx, ansi_enter_l
    syscall

.main_loop:
    call input_pending
    test eax, eax
    jnz .skip_render            ; hay mas teclas en cola (pegado): no redibujar
    call render_screen
.skip_render:
    call read_key
    call handle_key
    jmp .main_loop

.tty_error:
    mov rax, SYS_WRITE
    mov rdi, 2
    lea rsi, [msg_tty_err]
    mov rdx, msg_tty_err_l
    syscall
    mov rax, SYS_EXIT
    mov rdi, 1
    syscall

.bad_usage:
    mov rax, SYS_WRITE
    mov rdi, 2
    lea rsi, [msg_usage]
    mov rdx, msg_usage_len
    syscall
    mov rax, SYS_EXIT
    mov rdi, 1
    syscall

quit_now:
    call restore_termios
    mov rax, SYS_WRITE
    mov rdi, 1
    lea rsi, [ansi_exit]
    mov rdx, ansi_exit_l
    syscall
    mov rax, SYS_EXIT
    xor rdi, rdi
    syscall

alloc_anon:
    mov rax, SYS_MMAP
    xor rdi, rdi
    mov rdx, PROT_READ | PROT_WRITE
    mov r10, MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1
    xor r9, r9
    syscall
    test rax, rax
    js .mmap_fail
    ret
.mmap_fail:
    mov rax, SYS_EXIT
    mov rdi, 1
    syscall

; ============================================================ archivo
load_file:
    push rbx
    push r12
    mov qword [file_truncated], 0
    mov rax, SYS_OPENAT
    mov rdi, AT_FDCWD
    mov rsi, [filename]
    mov rdx, O_RDONLY
    xor r10, r10
    syscall
    test rax, rax
    js .newfile

    mov rbx, rax
    xor r12d, r12d
.rd:
    ; Reservamos un byte de margen. Si se llena el buffer, comprobamos
    ; con una lectura de prueba si realmente quedan datos.
    mov rdx, BUF_CAP - 1
    sub rdx, r12
    jz .probe_eof
    mov rsi, [text_buf]
    add rsi, r12
    mov rdi, rbx
    mov rax, SYS_READ
    syscall
    cmp rax, -4                 ; EINTR: reintentar read()
    je .rd
    test rax, rax
    jz .rd_done
    js .read_fail
    add r12, rax
    jmp .rd

.probe_eof:
    lea rsi, [tmp_buf]
    mov rdx, 1
    mov rdi, rbx
    mov rax, SYS_READ
    syscall
    cmp rax, -4
    je .probe_eof
    test rax, rax
    jz .rd_done                 ; tamaño exacto: no hubo truncamiento
    js .read_fail
    mov qword [file_truncated], 1
    SETSTATUS msg_trunc
    jmp .rd_done

.read_fail:
    mov qword [file_truncated], 1
    SETSTATUS msg_read_err
.rd_done:
    mov [text_len], r12
    mov rax, SYS_CLOSE
    mov rdi, rbx
    syscall
    jmp .out
.newfile:
    ; ENOENT (-2) significa archivo nuevo; otros errores se informan.
    cmp rax, -2
    je .newfile_status
    mov qword [file_truncated], 1
    SETSTATUS msg_read_err
    jmp .out
.newfile_status:
    SETSTATUS msg_newfile
.out:
    pop r12
    pop rbx
    ret

save_file:
    push rbx
    push r12
    ; Nunca sobrescribir el original si solo se cargó una parte.
    cmp qword [file_truncated], 0
    jne .save_truncated

    mov rax, SYS_OPENAT
    mov rdi, AT_FDCWD
    mov rsi, [filename]
    mov rdx, O_WRONLY | O_CREAT | O_TRUNC
    mov r10, 0644o
    syscall
    test rax, rax
    js .save_err

    mov rbx, rax
    xor r12d, r12d
.wr:
    mov rdx, [text_len]
    sub rdx, r12
    jz .wr_done
    mov rsi, [text_buf]
    add rsi, r12
    mov rdi, rbx
    mov rax, SYS_WRITE
    syscall
    cmp rax, -4                 ; EINTR: reintentar write()
    je .wr
    test rax, rax
    jle .wr_fail
    add r12, rax
    jmp .wr
.wr_fail:
    mov rax, SYS_CLOSE
    mov rdi, rbx
    syscall
    jmp .save_err
.wr_done:
    mov rax, SYS_CLOSE
    mov rdi, rbx
    syscall
    test rax, rax
    js .save_err
    mov qword [dirty], 0
    mov qword [quit_armed], 0
    SETSTATUS msg_saved
    pop r12
    pop rbx
    ret
.save_truncated:
    SETSTATUS msg_no_save_trunc
    pop r12
    pop rbx
    ret
.save_err:
    SETSTATUS msg_save_err
    pop r12
    pop rbx
    ret

set_status:
    push rcx
    push rdi
    mov rcx, rdx
    cmp rcx, 120
    jbe .len_ok
    mov rcx, 120
.len_ok:
    lea rdi, [status_msg]
    rep movsb
    mov byte [rdi], 0
    pop rdi
    pop rcx
    ret

; ============================================================ terminal
get_winsize:
    mov rax, SYS_IOCTL
    mov rdi, 0
    mov rsi, TIOCGWINSZ
    lea rdx, [winsize]
    syscall
    cmp word [winsize], 4
    jae .r_ok
    mov word [winsize], 24
.r_ok:
    cmp word [winsize + 2], 20
    jae .c_ok
    mov word [winsize + 2], 80
.c_ok:
    ret

get_gutter_width:
    cmp qword [show_line_nums], 0
    je .zero_g
    mov rax, [gutter_w]
    ret
.zero_g:
    xor eax, eax
    ret

enable_raw_mode:
    mov rax, SYS_IOCTL
    mov rdi, 0
    mov rsi, TCGETS
    lea rdx, [orig_termios]
    syscall
    test rax, rax
    js .raw_fail

    lea rsi, [orig_termios]
    lea rdi, [raw_termios]
    mov rcx, 60
    rep movsb

    mov eax, [raw_termios + 0]
    and eax, ~(ICRNL | IXON)
    mov [raw_termios + 0], eax

    mov eax, [raw_termios + 4]
    or eax, (OPOST | ONLCR)
    mov [raw_termios + 4], eax

    mov eax, [raw_termios + 12]
    and eax, ~(ECHO | ICANON | ISIG)
    mov [raw_termios + 12], eax

    mov byte [raw_termios + 17 + VMIN], 1
    mov byte [raw_termios + 17 + VTIME], 0

    mov rax, SYS_IOCTL
    mov rdi, 0
    mov rsi, TCSETS
    lea rdx, [raw_termios]
    syscall
    test rax, rax
    js .raw_fail
    mov qword [raw_active], 1
    xor eax, eax
    ret
.raw_fail:
    ret

restore_termios:
    cmp qword [raw_active], 0
    je .restore_done
    mov rax, SYS_IOCTL
    mov rdi, 0
    mov rsi, TCSETS
    lea rdx, [orig_termios]
    syscall
    mov qword [raw_active], 0
.restore_done:
    ret

; SIGWINCH: el handler solo interrumpe read() para redibujar al instante
install_sigwinch:
    lea rax, [sigwinch_handler]
    mov [sigact], rax
    mov qword [sigact + 8], SA_RESTORER
    lea rax, [sig_restorer]
    mov [sigact + 16], rax
    mov qword [sigact + 24], 0
    mov eax, SYS_RT_SIGACTION
    mov edi, 28
    lea rsi, [sigact]
    xor edx, edx
    mov r10d, 8
    syscall
    ret

sigwinch_handler:
    ret

sig_restorer:
    mov eax, 15
    syscall

; ============================================================ entrada
; input_pending: eax = 1 si hay bytes esperando en stdin
input_pending:
    push rdi
    push rsi
    push rdx
    push rcx
    push r11
    mov dword [pollfd], 0
    mov word [pollfd + 4], 1
    mov word [pollfd + 6], 0
    mov eax, SYS_POLL
    lea rdi, [pollfd]
    mov esi, 1
    xor edx, edx
    syscall
    test rax, rax
    jle .no
    mov eax, 1
    jmp .out
.no:
    xor eax, eax
.out:
    pop r11
    pop rcx
    pop rdx
    pop rsi
    pop rdi
    ret

; read_byte: edi = timeout ms (-1 = bloquear). rax = byte, -1 = nada/EINTR, -2 = EOF
read_byte:
    push rsi
    push rdx
    push rdi
    push rcx
    push r11
    test edi, edi
    js .rb_read
    mov edx, edi
    mov dword [pollfd], 0
    mov word [pollfd + 4], 1
    mov word [pollfd + 6], 0
    mov eax, SYS_POLL
    lea rdi, [pollfd]
    mov esi, 1
    syscall
    test rax, rax
    jle .rb_none
.rb_read:
    sub rsp, 16
    xor eax, eax
    xor edi, edi
    mov rsi, rsp
    mov edx, 1
    syscall
    cmp rax, 1
    jne .rb_bad
    movzx eax, byte [rsp]
    add rsp, 16
    jmp .rb_out
.rb_bad:
    add rsp, 16
    test rax, rax
    jnz .rb_none
    mov rax, -2
    jmp .rb_out
.rb_none:
    mov rax, -1
.rb_out:
    pop r11
    pop rcx
    pop rdi
    pop rdx
    pop rsi
    ret

; read_key: eax = tecla, [key_mods] = modificadores
read_key:
    push rbx
    push r12
    push r13
    push r14
    mov qword [key_mods], 0
    mov edi, -1
    call read_byte
    cmp rax, -1
    je .rk_none
    cmp rax, -2
    je .rk_eof
    cmp eax, 27
    jne .rk_ret

.rk_esc:
    mov edi, 40
    call read_byte
    test rax, rax
    js .rk_lone
    cmp eax, '['
    je .rk_csi
    cmp eax, 'O'
    je .rk_ss3
    cmp eax, 27
    jne .rk_alt
    or qword [key_mods], MOD_ALT
    jmp .rk_esc
.rk_alt:
    or qword [key_mods], MOD_ALT
    jmp .rk_ret
.rk_lone:
    mov eax, 27
    jmp .rk_ret

.rk_csi:
    xor r12d, r12d
    xor r13d, r13d
    xor r14d, r14d
.csi_loop:
    mov edi, 40
    call read_byte
    test rax, rax
    js .rk_none
    cmp eax, '['
    jne .csi_1
    mov edi, 40                 ; consola Linux: ESC [ [ A = F1
    call read_byte
    cmp eax, 'A'
    jne .rk_none
    mov eax, KEY_F1
    jmp .rk_ret
.csi_1:
    cmp eax, '0'
    jb .csi_nd
    cmp eax, '9'
    ja .csi_nd
    sub eax, '0'
    test r14d, r14d
    jnz .csi_p2
    imul r12d, r12d, 10
    add r12d, eax
    jmp .csi_loop
.csi_p2:
    imul r13d, r13d, 10
    add r13d, eax
    jmp .csi_loop
.csi_nd:
    cmp eax, ';'
    jne .csi_fin
    inc r14d
    jmp .csi_loop
.csi_fin:
    cmp eax, 0x40
    jb .csi_loop
    cmp eax, 0x7E
    ja .rk_none
    ; modificadores
    xor ecx, ecx
    cmp eax, '~'
    je .mod_tilde
    test r14d, r14d
    jnz .mod_p2
    cmp r12d, 2
    jb .mod_done
    lea ecx, [r12 - 1]
    jmp .mod_done
.mod_p2:
    test r13d, r13d
    jz .mod_done
    lea ecx, [r13 - 1]
    jmp .mod_done
.mod_tilde:
    cmp r14d, 1
    jb .mod_done
    test r13d, r13d
    jz .mod_done
    lea ecx, [r13 - 1]
.mod_done:
    and ecx, 7
    or [key_mods], rcx
    cmp eax, '~'
    jne .map_letter
    ; ESC [ n ~
    cmp r12d, 1
    je .t_home
    cmp r12d, 7
    je .t_home
    cmp r12d, 2
    je .t_ins
    cmp r12d, 3
    je .t_del
    cmp r12d, 4
    je .t_end
    cmp r12d, 8
    je .t_end
    cmp r12d, 5
    je .t_pgup
    cmp r12d, 6
    je .t_pgdn
    cmp r12d, 11
    je .t_f1
    cmp r12d, 13
    je .t_f3
    cmp r12d, 200
    je .t_pb
    cmp r12d, 201
    je .t_pe
    jmp .rk_none
.t_home: mov eax, KEY_HOME
    jmp .rk_ret
.t_ins: mov eax, KEY_INS
    jmp .rk_ret
.t_del: mov eax, KEY_DEL
    jmp .rk_ret
.t_end: mov eax, KEY_END
    jmp .rk_ret
.t_pgup: mov eax, KEY_PGUP
    jmp .rk_ret
.t_pgdn: mov eax, KEY_PGDN
    jmp .rk_ret
.t_f1: mov eax, KEY_F1
    jmp .rk_ret
.t_f3: mov eax, KEY_F3
    jmp .rk_ret
.t_pb: mov eax, KEY_PASTE_BEGIN
    jmp .rk_ret
.t_pe: mov eax, KEY_PASTE_END
    jmp .rk_ret

.rk_ss3:
    xor r13d, r13d
.ss3_loop:
    mov edi, 40
    call read_byte
    test rax, rax
    js .rk_none
    cmp eax, '0'
    jb .ss3_fin
    cmp eax, '9'
    ja .ss3_fin
    sub eax, '0'
    imul r13d, r13d, 10
    add r13d, eax
    jmp .ss3_loop
.ss3_fin:
    cmp r13d, 2
    jb .map_letter
    lea ecx, [r13 - 1]
    and ecx, 7
    or [key_mods], rcx

.map_letter:
    cmp eax, 'A'
    je .l_up
    cmp eax, 'B'
    je .l_dn
    cmp eax, 'C'
    je .l_rt
    cmp eax, 'D'
    je .l_lt
    cmp eax, 'H'
    je .t_home
    cmp eax, 'F'
    je .t_end
    cmp eax, 'P'
    je .t_f1
    cmp eax, 'R'
    je .t_f3
    cmp eax, 'Z'
    je .l_shtab
    jmp .rk_none
.l_up: mov eax, KEY_UP
    jmp .rk_ret
.l_dn: mov eax, KEY_DOWN
    jmp .rk_ret
.l_rt: mov eax, KEY_RIGHT
    jmp .rk_ret
.l_lt: mov eax, KEY_LEFT
    jmp .rk_ret
.l_shtab:
    or qword [key_mods], MOD_SHIFT
    mov eax, 9
    jmp .rk_ret

.rk_eof:
    mov eax, KEY_EOF
    jmp .rk_ret
.rk_none:
    mov eax, KEY_NONE
.rk_ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================ utilidades de texto
; char_len_at: rsi = indice -> eax = bytes de ese caracter UTF-8 (1..4)
char_len_at:
    push rcx
    push rdx
    push rdi
    mov rdi, [text_buf]
    mov rdx, [text_len]
    mov eax, 1
    movzx ecx, byte [rdi + rsi]
    cmp ecx, 0xC0
    jb .done
.l:
    lea rcx, [rsi + rax]
    cmp rcx, rdx
    jae .done
    movzx ecx, byte [rdi + rcx]
    and ecx, 0xC0
    cmp ecx, 0x80
    jne .done
    inc eax
    cmp eax, 4
    jb .l
.done:
    pop rdi
    pop rdx
    pop rcx
    ret

; prev_char_start: rax = pos (>0) -> rax = inicio del caracter anterior
prev_char_start:
    push rcx
    push rdx
    mov rdx, [text_buf]
    dec rax
.l:
    test rax, rax
    jz .d
    mov cl, [rdx + rax]
    and cl, 0xC0
    cmp cl, 0x80
    jne .d
    dec rax
    jmp .l
.d:
    pop rdx
    pop rcx
    ret

; char_class: al -> eax (0 espacio, 1 palabra, 2 simbolo)
char_class:
    cmp al, ' '
    je .sp
    cmp al, 9
    je .sp
    cmp al, 10
    je .sp
    cmp al, 13
    je .sp
    cmp al, '_'
    je .w
    cmp al, 0x80
    jae .w
    cmp al, '0'
    jb .p
    cmp al, '9'
    jbe .w
    cmp al, 'A'
    jb .p
    cmp al, 'Z'
    jbe .w
    cmp al, 'a'
    jb .p
    cmp al, 'z'
    jbe .w
.p:
    mov eax, 2
    ret
.w:
    mov eax, 1
    ret
.sp:
    xor eax, eax
    ret

; vis_col_at: rax = pos -> rax = columna visual (tabs a multiplos de 4)
vis_col_at:
    push rbx
    push rcx
    push rdx
    push rsi
    push r8
    push r9
    mov r8, [text_buf]
    mov rbx, rax
.b:
    test rbx, rbx
    jz .b_ok
    cmp byte [r8 + rbx - 1], 10
    je .b_ok
    dec rbx
    jmp .b
.b_ok:
    mov r9, rax
    xor ecx, ecx
.w:
    cmp rbx, r9
    jae .done
    movzx edx, byte [r8 + rbx]
    inc rbx
    cmp edx, 9
    je .tab
    and edx, 0xC0
    cmp edx, 0x80
    je .w
    inc ecx
    jmp .w
.tab:
    or ecx, 3
    inc ecx
    jmp .w
.done:
    mov rax, rcx
    pop r9
    pop r8
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; pos_at_vcol: rax = inicio de linea, rdx = columna objetivo -> rax = posicion
pos_at_vcol:
    push rbx
    push rcx
    push rsi
    push r8
    push r9
    mov r8, [text_buf]
    mov r9, [text_len]
    mov rbx, rax
    xor ecx, ecx
.l:
    cmp rbx, r9
    jae .d
    movzx eax, byte [r8 + rbx]
    cmp eax, 10
    je .d
    cmp rcx, rdx
    jae .d
    cmp eax, 9
    jne .nt
    or ecx, 3
    inc ecx
    jmp .adv
.nt:
    and eax, 0xC0
    cmp eax, 0x80
    je .adv
    inc ecx
.adv:
    mov rsi, rbx
    call char_len_at
    add rbx, rax
    jmp .l
.d:
    mov rax, rbx
    pop r9
    pop r8
    pop rsi
    pop rcx
    pop rbx
    ret

get_current_line_bounds:
    push rbx
    push rcx
    mov rbx, [text_buf]
    mov rcx, [text_len]
    mov rax, [cursor_pos]
.b_start:
    test rax, rax
    jz .start_ok
    dec rax
    cmp byte [rbx + rax], 10
    jne .b_start
    inc rax
.start_ok:
    mov rdx, [cursor_pos]
.b_end:
    cmp rdx, rcx
    jae .end_ok
    cmp byte [rbx + rdx], 10
    je .inc_end
    inc rdx
    jmp .b_end
.inc_end:
    inc rdx
.end_ok:
    pop rcx
    pop rbx
    ret

; build_newline_indent: rdx = limite -> tmp_buf = "\n"+sangria de la linea; rax = longitud
build_newline_indent:
    push rbx
    push rcx
    push rsi
    push r8
    push r9
    mov r8, [text_buf]
    mov rbx, [cursor_pos]
.bs:
    test rbx, rbx
    jz .bs_ok
    cmp byte [r8 + rbx - 1], 10
    je .bs_ok
    dec rbx
    jmp .bs
.bs_ok:
    lea rsi, [tmp_buf]
    mov byte [rsi], 10
    mov ecx, 1
.ind:
    cmp rbx, rdx
    jae .done
    cmp rbx, [text_len]
    jae .done
    movzx r9d, byte [r8 + rbx]
    cmp r9d, ' '
    je .cp
    cmp r9d, 9
    jne .done
.cp:
    cmp ecx, 200
    jae .done
    mov [rsi + rcx], r9b
    inc ecx
    inc rbx
    jmp .ind
.done:
    mov eax, ecx
    pop r9
    pop r8
    pop rsi
    pop rcx
    pop rbx
    ret

; ============================================================ seleccion
clear_selection:
    mov qword [sel_active], 0
    mov qword [mark_mode], 0
    ret

has_selection:
    cmp qword [sel_active], 0
    je .no
    mov rax, [sel_anchor]
    cmp rax, [cursor_pos]
    je .no
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

get_sel_range:
    mov rax, [sel_anchor]
    mov rdx, [cursor_pos]
    cmp rax, rdx
    jbe .ordered
    xchg rax, rdx
.ordered:
    ret

normalize_selection:
    cmp qword [sel_active], 0
    je .d
    cmp qword [mark_mode], 0
    jne .d
    mov rax, [cursor_pos]
    cmp rax, [sel_anchor]
    jne .d
    mov qword [sel_active], 0
.d:
    ret

do_deselect:
    call clear_selection
    SETSTATUS msg_sel_none
    ret

do_select_line:
    call get_current_line_bounds
    cmp rax, rdx
    jb .non_empty_line
    call clear_selection
    mov [cursor_pos], rax
    jmp .msg
.non_empty_line:
    mov [sel_anchor], rax
    mov [cursor_pos], rdx
    mov qword [sel_active], 1
    mov qword [mark_mode], 0
.msg:
    SETSTATUS msg_sel_line
    ret

do_select_all:
    mov qword [sel_anchor], 0
    mov rax, [text_len]
    mov [cursor_pos], rax
    mov qword [mark_mode], 0
    test rax, rax
    jz .empty_sel
    mov qword [sel_active], 1
    jmp .msg_sel
.empty_sel:
    mov qword [sel_active], 0
.msg_sel:
    SETSTATUS msg_sel_all
    ret

toggle_mark_mode:
    cmp qword [sel_active], 0
    jne .mark_off
    mov rax, [cursor_pos]
    mov [sel_anchor], rax
    mov qword [sel_active], 1
    mov qword [mark_mode], 1
    SETSTATUS msg_mark_on
    ret
.mark_off:
    call clear_selection
    SETSTATUS msg_mark_off
    ret

toggle_line_nums:
    cmp qword [show_line_nums], 0
    je .turn_on
    mov qword [show_line_nums], 0
    SETSTATUS msg_lnum_off
    ret
.turn_on:
    mov qword [show_line_nums], 1
    SETSTATUS msg_lnum_on
    ret

toggle_help_modal:
    cmp qword [help_open], 0
    jne .close_h
    mov qword [help_open], 1
    SETSTATUS msg_help_on
    ret
.close_h:
    mov qword [help_open], 0
    ret

; ============================================================ movimiento
move_home_vscode:           ; Home inteligente: primer no-blanco <-> inicio de linea
    push rbx
    push rcx
    push rdx
    mov rbx, [text_buf]
    mov rcx, [text_len]
    mov rax, [cursor_pos]
.bol:
    test rax, rax
    jz .bol_ok
    cmp byte [rbx + rax - 1], 10
    je .bol_ok
    dec rax
    jmp .bol
.bol_ok:
    mov rdx, rax
.fb:
    cmp rdx, rcx
    jae .fb_ok
    cmp byte [rbx + rdx], ' '
    je .fb_inc
    cmp byte [rbx + rdx], 9
    jne .fb_ok
.fb_inc:
    inc rdx
    jmp .fb
.fb_ok:
    cmp [cursor_pos], rdx
    je .to_bol
    mov [cursor_pos], rdx
    jmp .done
.to_bol:
    mov [cursor_pos], rax
.done:
    pop rdx
    pop rcx
    pop rbx
    ret

move_end_vscode:
    push rbx
    push rcx
    mov rbx, [text_buf]
    mov rcx, [text_len]
    mov rax, [cursor_pos]
.me_loop:
    cmp rax, rcx
    jae .me_done
    cmp byte [rbx + rax], 10
    je .me_done
    inc rax
    jmp .me_loop
.me_done:
    mov [cursor_pos], rax
    pop rcx
    pop rbx
    ret

move_char_left:
    mov rax, [cursor_pos]
    test rax, rax
    jz .d
    call prev_char_start
    mov [cursor_pos], rax
.d:
    ret

move_char_right:
    push rsi
    mov rsi, [cursor_pos]
    cmp rsi, [text_len]
    jae .d
    call char_len_at
    add [cursor_pos], rax
.d:
    pop rsi
    ret

ensure_goal:
    cmp qword [goal_valid], 0
    jne .d
    mov rax, [cursor_pos]
    call vis_col_at
    mov [goal_col], rax
    mov qword [goal_valid], 1
.d:
    ret

move_cursor_up:
    push rbx
    push rcx
    push rdx
    push r8
    call ensure_goal
    mov r8, [text_buf]
    mov rbx, [cursor_pos]
.f_bol:
    test rbx, rbx
    jz .d
    cmp byte [r8 + rbx - 1], 10
    je .bol_ok
    dec rbx
    jmp .f_bol
.bol_ok:
    mov rcx, rbx
    dec rcx
.f_pbol:
    test rcx, rcx
    jz .pbol_ok
    cmp byte [r8 + rcx - 1], 10
    je .pbol_ok
    dec rcx
    jmp .f_pbol
.pbol_ok:
    mov rax, rcx
    mov rdx, [goal_col]
    call pos_at_vcol
    mov [cursor_pos], rax
.d:
    pop r8
    pop rdx
    pop rcx
    pop rbx
    ret

move_cursor_down:
    push rbx
    push rcx
    push rdx
    push r8
    call ensure_goal
    mov r8, [text_buf]
    mov rbx, [cursor_pos]
    mov rcx, [text_len]
.f_nl:
    cmp rbx, rcx
    jae .d
    cmp byte [r8 + rbx], 10
    je .nl
    inc rbx
    jmp .f_nl
.nl:
    inc rbx
    mov rax, rbx
    mov rdx, [goal_col]
    call pos_at_vcol
    mov [cursor_pos], rax
.d:
    pop r8
    pop rdx
    pop rcx
    pop rbx
    ret

page_move:                  ; rdi = 0 abajo, 1 arriba
    push rcx
    mov rcx, [rows_vis]
    dec rcx
    jnz .l
    mov ecx, 1
.l:
    push rcx
    test rdi, rdi
    jnz .up
    call move_cursor_down
    jmp .n
.up:
    call move_cursor_up
.n:
    pop rcx
    dec rcx
    jnz .l
    pop rcx
    ret

word_right_impl:
    push rbx
    push rcx
    push rdx
    push r8
    mov rbx, [text_buf]
    mov rcx, [text_len]
    mov r8, [cursor_pos]
.skip_sp:
    cmp r8, rcx
    jae .done
    movzx eax, byte [rbx + r8]
    call char_class
    test eax, eax
    jnz .run
    inc r8
    jmp .skip_sp
.run:
    mov edx, eax
.run_l:
    inc r8
    cmp r8, rcx
    jae .done
    movzx eax, byte [rbx + r8]
    call char_class
    cmp eax, edx
    je .run_l
.done:
    mov [cursor_pos], r8
    pop r8
    pop rdx
    pop rcx
    pop rbx
    ret

word_left_impl:
    push rbx
    push rdx
    push r8
    mov rbx, [text_buf]
    mov r8, [cursor_pos]
.skip_sp:
    test r8, r8
    jz .done
    movzx eax, byte [rbx + r8 - 1]
    call char_class
    test eax, eax
    jnz .run
    dec r8
    jmp .skip_sp
.run:
    mov edx, eax
.run_l:
    dec r8
    test r8, r8
    jz .done
    movzx eax, byte [rbx + r8 - 1]
    call char_class
    cmp eax, edx
    je .run_l
.done:
    mov [cursor_pos], r8
    pop r8
    pop rdx
    pop rbx
    ret

; do_cursor_move: r12d = tecla, r13 = modificadores
do_cursor_move:
    cmp r12d, KEY_LEFT
    jne .n1
    test r13d, MOD_CTRL
    jz move_char_left
    jmp word_left_impl
.n1:
    cmp r12d, KEY_RIGHT
    jne .n2
    test r13d, MOD_CTRL
    jz move_char_right
    jmp word_right_impl
.n2:
    cmp r12d, KEY_UP
    je move_cursor_up
    cmp r12d, KEY_DOWN
    je move_cursor_down
    cmp r12d, KEY_HOME
    jne .n3
    test r13d, MOD_CTRL
    jz move_home_vscode
    mov qword [cursor_pos], 0
    ret
.n3:
    cmp r12d, KEY_END
    jne .n4
    test r13d, MOD_CTRL
    jz move_end_vscode
    mov rax, [text_len]
    mov [cursor_pos], rax
    ret
.n4:
    cmp r12d, KEY_PGUP
    jne .n5
    mov edi, 1
    jmp page_move
.n5:
    cmp r12d, KEY_PGDN
    jne .n6
    xor edi, edi
    jmp page_move
.n6:
    ret

; ============================================================ primitivas de edicion + undo
begin_undo_group:
    mov rax, [undo_group_seq]
    inc qword [undo_group_seq]
    mov [active_group_id], rax
    ret

; choose_group: edi = tipo (1 escribir, 2 retroceso, 3 supr, 4 otro), esi = forzar grupo nuevo
choose_group:
    cmp [prev_kind], rdi
    jne .new
    test esi, esi
    jnz .new
    mov rax, [typing_gid]
    jmp .set
.new:
    call begin_undo_group
    mov [typing_gid], rax
.set:
    mov [active_group_id], rax
    mov [edit_kind], rdi
    ret

; record_edit: rdi=tipo(1 ins,2 del) rsi=pos rdx=len r8=origen -> rax = copia en arena
record_edit:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    mov rax, [undo_top]
    cmp rax, [undo_end]
    jae .no_trunc
    mov [undo_end], rax                 ; nueva edicion: descarta el redo
    test rax, rax
    jnz .dt1
    mov qword [undo_dtop], 0
    jmp .no_trunc
.dt1:
    lea r9, [rax - 1]
    imul r9, r9, UNDO_ENTRY_SZ
    add r9, [undo_buf]
    mov r10, [r9 + 32]
    add r10, [r9 + 24]
    mov [undo_dtop], r10
.no_trunc:
    mov rax, [undo_top]
    cmp rax, UNDO_MAX
    jae .reset
    mov rax, [undo_dtop]
    add rax, rdx
    cmp rax, UNDO_DATA_CAP
    ja .reset
    jmp .ok
.reset:
    xor eax, eax
    mov [undo_top], rax
    mov [undo_end], rax
    mov [undo_dtop], rax
.ok:
    mov r9, [active_group_id]
    test r9, r9
    jnz .have_g
    mov r9, [undo_group_seq]
    inc qword [undo_group_seq]
.have_g:
    mov r10, [undo_top]
    imul r11, r10, UNDO_ENTRY_SZ
    add r11, [undo_buf]
    mov [r11], rdi
    mov [r11 + 8], rsi
    mov [r11 + 16], r9
    mov [r11 + 24], rdx
    mov rax, [undo_dtop]
    mov [r11 + 32], rax
    mov rbx, [cursor_pos]
    mov [r11 + 40], rbx
    mov rcx, rdx
    mov rsi, r8
    mov rdi, [undo_data]
    add rdi, rax
    mov rbx, rdi
    rep movsb
    add [undo_dtop], rdx
    inc qword [undo_top]
    mov rax, [undo_top]
    mov [undo_end], rax
    mov rax, rbx
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; insert_bytes: rdi=pos rsi=origen rdx=len r8=registrar(1/0) -> rax=1 ok, 0 fallo
insert_bytes:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    test rdx, rdx
    jz .okzero
    mov r9, [text_len]
    mov rax, BUF_CAP - 1
    sub rax, r9
    cmp rdx, rax
    ja .full
    cmp rdi, r9
    jbe .pos_ok
    mov rdi, r9
.pos_ok:
    mov rbx, rdi
    mov r10, rsi
    test r8, r8
    jz .go
    mov rdi, 1
    mov rsi, rbx
    mov r8, r10
    call record_edit
    mov r10, rax
.go:
    mov r9, [text_len]
    mov rcx, r9
    sub rcx, rbx
    jz .noshift
    mov rax, [text_buf]
    lea rsi, [rax + r9 - 1]
    lea rdi, [rax + r9]
    add rdi, rdx
    dec rdi
    std
    rep movsb
    cld
.noshift:
    mov rax, [text_buf]
    lea rdi, [rax + rbx]
    mov rsi, r10
    mov rcx, rdx
    rep movsb
    add [text_len], rdx
    mov qword [dirty], 1
.okzero:
    mov eax, 1
    jmp .out
.full:
    SETSTATUS msg_full
    xor eax, eax
.out:
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; delete_bytes: rdi=pos rdx=len r8=registrar(1/0)
delete_bytes:
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    mov r9, [text_len]
    cmp rdi, r9
    jae .out
    mov rax, r9
    sub rax, rdi
    cmp rdx, rax
    jbe .l1
    mov rdx, rax
.l1:
    test rdx, rdx
    jz .out
    mov rbx, rdi
    mov r10, [text_buf]
    test r8, r8
    jz .norec
    mov rsi, rbx
    mov rdi, 2
    lea r8, [r10 + rbx]
    call record_edit
.norec:
    lea rdi, [r10 + rbx]
    lea rsi, [r10 + rbx]
    add rsi, rdx
    mov rcx, r9
    sub rcx, rbx
    sub rcx, rdx
    rep movsb
    sub [text_len], rdx
    mov qword [dirty], 1
    mov rax, [text_len]
    cmp [cursor_pos], rax
    jbe .c1
    mov [cursor_pos], rax
.c1:
    cmp [sel_anchor], rax
    jbe .out
    mov [sel_anchor], rax
.out:
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; delete_range: rax = inicio, rdx = fin. Borra, cursor al inicio, quita seleccion
delete_range:
    push rdi
    push rdx
    push r8
    cmp rax, rdx
    jae .d
    push rax
    mov rdi, rax
    sub rdx, rax
    mov r8d, 1
    call delete_bytes
    pop rax
    mov [cursor_pos], rax
    call clear_selection
.d:
    pop r8
    pop rdx
    pop rdi
    ret

do_undo:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    cmp qword [undo_top], 0
    je .nothing
    mov r9, [undo_buf]
    mov rcx, [undo_top]
    lea rax, [rcx - 1]
    imul rax, rax, UNDO_ENTRY_SZ
    mov r10, [r9 + rax + 16]
.loop:
    mov rcx, [undo_top]
    test rcx, rcx
    jz .done
    lea rax, [rcx - 1]
    imul rax, rax, UNDO_ENTRY_SZ
    lea r11, [r9 + rax]
    cmp [r11 + 16], r10
    jne .done
    mov rdi, [r11 + 8]
    mov rdx, [r11 + 24]
    xor r8d, r8d
    cmp qword [r11], 1
    jne .u_del
    call delete_bytes
    jmp .u_next
.u_del:
    mov rsi, [undo_data]
    add rsi, [r11 + 32]
    call insert_bytes
.u_next:
    mov rax, [r11 + 40]
    mov [cursor_pos], rax
    dec qword [undo_top]
    jmp .loop
.done:
    mov qword [active_group_id], 0
    call clear_selection
    SETSTATUS msg_undo_ok
    jmp .out
.nothing:
    SETSTATUS msg_undo_empty
.out:
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

do_redo:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    mov rcx, [undo_top]
    cmp rcx, [undo_end]
    jae .nothing
    mov r9, [undo_buf]
    mov rax, rcx
    imul rax, rax, UNDO_ENTRY_SZ
    mov r10, [r9 + rax + 16]
.loop:
    mov rcx, [undo_top]
    cmp rcx, [undo_end]
    jae .done
    mov rax, rcx
    imul rax, rax, UNDO_ENTRY_SZ
    lea r11, [r9 + rax]
    cmp [r11 + 16], r10
    jne .done
    mov rdi, [r11 + 8]
    mov rdx, [r11 + 24]
    xor r8d, r8d
    cmp qword [r11], 1
    jne .r_del
    mov rsi, [undo_data]
    add rsi, [r11 + 32]
    call insert_bytes
    mov rax, [r11 + 8]
    add rax, [r11 + 24]
    mov [cursor_pos], rax
    jmp .r_next
.r_del:
    call delete_bytes
    mov rax, [r11 + 8]
    mov [cursor_pos], rax
.r_next:
    inc qword [undo_top]
    jmp .loop
.done:
    mov qword [active_group_id], 0
    call clear_selection
    SETSTATUS msg_redo_ok
    jmp .out
.nothing:
    SETSTATUS msg_redo_empty
.out:
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; ============================================================ comandos de edicion
do_delete_current_line:
    push rbx
    push rcx
    push rdx
    push r8
    push r12
    call get_current_line_bounds
    mov r12, rax
    mov rbx, rdx
    sub rbx, rax
    test rbx, rbx
    jz .no_line_del
    mov rcx, [text_len]
    cmp rdx, rcx
    jb .do_line_range
    test r12, r12
    jz .do_line_range
    mov r8, [text_buf]
    cmp byte [r8 + r12 - 1], 10
    jne .do_line_range
    dec r12
.do_line_range:
    mov rax, r12
    call delete_range
    SETSTATUS msg_line_del
.no_line_del:
    pop r12
    pop r8
    pop rdx
    pop rcx
    pop rbx
    ret

do_copy:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    call has_selection
    test eax, eax
    jz .copy_line
    call get_sel_range
    jmp .do_cpy
.copy_line:
    call get_current_line_bounds
.do_cpy:
    mov rcx, rdx
    sub rcx, rax
    cmp rcx, CLIP_CAP
    jbe .cpy_ok
    mov rcx, CLIP_CAP
.cpy_ok:
    mov rsi, [text_buf]
    add rsi, rax
    mov rdi, [clip_buf]
    mov [clip_len], rcx
    rep movsb
    cmp qword [osc52_on], 0
    je .cpy_msg
    call send_osc52
.cpy_msg:
    SETSTATUS msg_copied
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; Copia el portapapeles interno al del terminal (OSC 52)
send_osc52:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    cmp qword [clip_len], 0
    je .d
    lea rdi, [out_buf]
    EMIT osc52_pre, osc52_pre_l
    mov rsi, [clip_buf]
    mov rbx, [clip_len]
    cmp rbx, OSC52_MAX
    jbe .l
    mov ebx, OSC52_MAX
.l:
    lea r8, [b64_tab]
    cmp rbx, 3
    jb .tail
    movzx eax, byte [rsi]
    shl eax, 8
    mov al, [rsi + 1]
    shl eax, 8
    mov al, [rsi + 2]
    add rsi, 3
    sub rbx, 3
    mov edx, eax
    shr edx, 18
    and edx, 63
    mov cl, [r8 + rdx]
    mov [rdi], cl
    mov edx, eax
    shr edx, 12
    and edx, 63
    mov cl, [r8 + rdx]
    mov [rdi + 1], cl
    mov edx, eax
    shr edx, 6
    and edx, 63
    mov cl, [r8 + rdx]
    mov [rdi + 2], cl
    mov edx, eax
    and edx, 63
    mov cl, [r8 + rdx]
    mov [rdi + 3], cl
    add rdi, 4
    jmp .l
.tail:
    test rbx, rbx
    jz .fin
    movzx eax, byte [rsi]
    shl eax, 16
    cmp rbx, 2
    jb .t1
    movzx ecx, byte [rsi + 1]
    shl ecx, 8
    or eax, ecx
.t1:
    mov edx, eax
    shr edx, 18
    and edx, 63
    mov cl, [r8 + rdx]
    mov [rdi], cl
    mov edx, eax
    shr edx, 12
    and edx, 63
    mov cl, [r8 + rdx]
    mov [rdi + 1], cl
    cmp rbx, 2
    jb .p2
    mov edx, eax
    shr edx, 6
    and edx, 63
    mov cl, [r8 + rdx]
    mov [rdi + 2], cl
    jmp .p1
.p2:
    mov byte [rdi + 2], '='
.p1:
    mov byte [rdi + 3], '='
    add rdi, 4
.fin:
    EMIT osc52_post, osc52_post_l
    mov rdx, rdi
    lea rsi, [out_buf]
    sub rdx, rsi
    mov rdi, 1
    mov rax, SYS_WRITE
    syscall
.d:
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

do_cut:
    push rsi
    push rdx
    call has_selection
    test eax, eax
    jz .cut_line
    call do_copy
    call get_sel_range
    call delete_range
    jmp .cut_msg
.cut_line:
    call do_copy
    call get_current_line_bounds
    call delete_range
.cut_msg:
    SETSTATUS msg_cut
    pop rdx
    pop rsi
    ret

do_paste:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    cmp qword [clip_len], 0
    je .done
    call begin_undo_group
    call has_selection
    test eax, eax
    jz .p1
    call get_sel_range
    call delete_range
.p1:
    call clear_selection
    mov rdi, [cursor_pos]
    mov rsi, [clip_buf]
    mov rdx, [clip_len]
    mov r8d, 1
    call insert_bytes
    test rax, rax
    jz .p2
    mov rax, [clip_len]
    add [cursor_pos], rax
.p2:
    mov qword [active_group_id], 0
    SETSTATUS msg_pasted
.done:
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; pegado desde el terminal (bracketed paste): se acumula y se inserta de una vez
paste_begin:
    mov qword [in_paste], 1
    mov qword [paste_len], 0
    mov qword [paste_cr], 0
    ret

paste_add:                  ; r12d = byte
    cmp r12d, 255
    ja .d
    cmp r12d, 13
    je .cr
    cmp r12d, 10
    je .lf
    cmp r12d, 9
    je .ok
    cmp r12d, 32
    jb .d
    cmp r12d, 127
    je .d
.ok:
    mov qword [paste_cr], 0
    mov al, r12b
    jmp .put
.cr:
    mov qword [paste_cr], 1
    mov al, 10
    jmp .put
.lf:
    cmp qword [paste_cr], 0
    je .lfok
    mov qword [paste_cr], 0
    jmp .d
.lfok:
    mov al, 10
.put:
    mov rcx, [paste_len]
    cmp rcx, PASTE_CAP
    jae .d
    mov rdx, [paste_buf]
    mov [rdx + rcx], al
    inc qword [paste_len]
.d:
    ret

paste_end:
    mov qword [in_paste], 0
    cmp qword [paste_len], 0
    je .d
    mov qword [quit_armed], 0
    call begin_undo_group
    call has_selection
    test eax, eax
    jz .p1
    call get_sel_range
    call delete_range
.p1:
    call clear_selection
    mov rdi, [cursor_pos]
    mov rsi, [paste_buf]
    mov rdx, [paste_len]
    mov r8d, 1
    call insert_bytes
    test rax, rax
    jz .p2
    mov rax, [paste_len]
    add [cursor_pos], rax
.p2:
    mov qword [active_group_id], 0
    mov qword [paste_len], 0
    SETSTATUS msg_pasted
.d:
    ret

do_duplicate_line:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    call get_current_line_bounds
    mov rbx, rax                ; inicio
    mov r9, rdx                 ; fin
    mov rcx, rdx
    sub rcx, rax                ; largo
    mov rsi, [text_buf]
    test rcx, rcx
    jz .need_nl
    cmp byte [rsi + r9 - 1], 10
    je .plain
.need_nl:
    cmp rcx, TMP_CAP - 2
    ja .done
    lea rdi, [tmp_buf]
    mov byte [rdi], 10
    inc rdi
    add rsi, rbx
    push rcx
    rep movsb
    pop rcx
    lea rsi, [tmp_buf]
    lea rdx, [rcx + 1]
    jmp .ins
.plain:
    add rsi, rbx
    mov rdx, rcx
.ins:
    mov rdi, r9
    mov r8d, 1
    call insert_bytes
    call clear_selection
.done:
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; swap_lines_block: rdi = 0 baja la linea, 1 la sube
swap_lines_block:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15
    mov r14, rdi
    mov rbx, [text_buf]
    mov rcx, [text_len]
    call get_current_line_bounds
    mov r8, rax                 ; inicio linea actual
    mov r9, rdx                 ; fin linea actual
    ; desplazamiento del cursor dentro de la linea (acotado al contenido)
    mov rax, r9
    sub rax, r8
    jz .cl_ok
    cmp byte [rbx + r9 - 1], 10
    jne .cl_ok
    dec rax
.cl_ok:
    mov rdx, [cursor_pos]
    sub rdx, r8
    cmp rdx, rax
    jbe .off_ok
    mov rdx, rax
.off_ok:
    mov [tmp_q1], rdx
    test r14, r14
    jnz .up
    ; ---- bajar: primera = actual, segunda = siguiente
    cmp r9, rcx
    jae .exit
    mov r10, r8
    mov r11, r9
    mov r12, r11
.dn_e:
    cmp r12, rcx
    jae .common
    cmp byte [rbx + r12], 10
    je .dn_nl
    inc r12
    jmp .dn_e
.dn_nl:
    inc r12
    jmp .common
.up:
    test r8, r8
    jz .exit
    mov r10, r8
    dec r10
.up_p:
    test r10, r10
    jz .up_ok
    cmp byte [rbx + r10 - 1], 10
    je .up_ok
    dec r10
    jmp .up_p
.up_ok:
    mov r11, r8
    mov r12, r9
.common:
    ; primera = [r10,r11)  segunda = [r11,r12)
    mov r13, r12
    sub r13, r10
    cmp r13, TMP_CAP - 4
    ja .exit
    xor r15d, r15d
    cmp r12, r11
    jbe .nonl
    cmp byte [rbx + r12 - 1], 10
    jne .nonl
    mov r15d, 1
.nonl:
    lea rdi, [tmp_buf]
    lea rsi, [rbx + r11]
    mov rcx, r12
    sub rcx, r11
    rep movsb
    test r15d, r15d
    jnz .cf
    mov byte [rdi], 10
    inc rdi
.cf:
    lea rsi, [rbx + r10]
    mov rcx, r11
    sub rcx, r10
    test r15d, r15d
    jnz .cf2
    dec rcx
.cf2:
    rep movsb
    call begin_undo_group
    mov rdi, r10
    mov rdx, r13
    mov r8d, 1
    call delete_bytes
    mov rdi, r10
    lea rsi, [tmp_buf]
    mov rdx, r13
    mov r8d, 1
    call insert_bytes
    mov qword [active_group_id], 0
    mov rax, r10
    test r14, r14
    jnz .set
    add rax, r12
    sub rax, r11
    inc rax
    sub rax, r15
.set:
    add rax, [tmp_q1]
    mov [cursor_pos], rax
    call clear_selection
.exit:
    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; do_tab: Tab (indenta) / Shift+Tab (quita sangria)
%macro ADJ_DOWN 1               ; rbx = pos de borrado, r14 = cantidad
    mov rax, %1
    cmp rax, rbx
    jbe %%skip
    mov rdx, rax
    sub rdx, rbx
    cmp rdx, r14
    jbe %%ok
    mov rdx, r14
%%ok:
    sub rax, rdx
    mov %1, rax
%%skip:
%endmacro

do_tab:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r12
    push r14
    mov qword [quit_armed], 0
    test qword [key_mods], MOD_SHIFT
    jnz .dedent
    call has_selection
    test eax, eax
    jnz .indent_sel
    ; sin seleccion: espacios hasta el siguiente multiplo de 4
    mov edi, 4
    mov esi, 1
    call choose_group
    mov rax, [cursor_pos]
    call vis_col_at
    and eax, 3
    mov edx, 4
    sub edx, eax
    mov rdi, [cursor_pos]
    lea rsi, [spaces4]
    mov r8d, 1
    push rdx
    call insert_bytes
    pop rdx
    add [cursor_pos], rdx
    mov qword [active_group_id], 0
    jmp .out

.indent_sel:
    call begin_undo_group
    call get_sel_range
    mov r12, rdx                ; fin
    mov rbx, rax
    mov rsi, [text_buf]
.i_bol:
    test rbx, rbx
    jz .i_loop
    cmp byte [rsi + rbx - 1], 10
    je .i_loop
    dec rbx
    jmp .i_bol
.i_loop:
    mov rdi, rbx
    lea rsi, [spaces4]
    mov edx, 4
    mov r8d, 1
    call insert_bytes
    cmp [sel_anchor], rbx
    jb .i_a1
    add qword [sel_anchor], 4
.i_a1:
    cmp [cursor_pos], rbx
    jb .i_a2
    add qword [cursor_pos], 4
.i_a2:
    add r12, 4
    lea rcx, [rbx + 4]
    mov rsi, [text_buf]
.i_sc:
    cmp rcx, [text_len]
    jae .i_done
    cmp byte [rsi + rcx], 10
    je .i_found
    inc rcx
    jmp .i_sc
.i_found:
    inc rcx
    cmp rcx, r12
    jae .i_done
    mov rbx, rcx
    jmp .i_loop
.i_done:
    mov qword [active_group_id], 0
    jmp .out

.dedent:
    call begin_undo_group
    call has_selection
    test eax, eax
    jz .d_single
    call get_sel_range
    mov [tmp_q2], rdx
    jmp .d_bol
.d_single:
    mov rax, [cursor_pos]
    mov [tmp_q2], rax
    mov rax, [cursor_pos]
.d_bol:
    mov rbx, rax
    mov rsi, [text_buf]
.d_b2:
    test rbx, rbx
    jz .d_loop
    cmp byte [rsi + rbx - 1], 10
    je .d_loop
    dec rbx
    jmp .d_b2
.d_loop:
    mov rsi, [text_buf]
    xor r14d, r14d
    cmp rbx, [text_len]
    jae .d_next
    cmp byte [rsi + rbx], 9
    jne .d_sp
    mov r14d, 1
    jmp .d_do
.d_sp:
    lea rax, [rbx + r14]
    cmp rax, [text_len]
    jae .d_do
    cmp byte [rsi + rax], ' '
    jne .d_do
    inc r14d
    cmp r14d, 4
    jb .d_sp
.d_do:
    test r14d, r14d
    jz .d_next
    mov rdi, rbx
    mov rdx, r14
    mov r8d, 1
    call delete_bytes
    ADJ_DOWN [sel_anchor]
    ADJ_DOWN [cursor_pos]
    ADJ_DOWN [tmp_q2]
.d_next:
    mov rcx, rbx
    mov rsi, [text_buf]
.d_sc:
    cmp rcx, [text_len]
    jae .d_done
    cmp byte [rsi + rcx], 10
    je .d_found
    inc rcx
    jmp .d_sc
.d_found:
    inc rcx
    cmp rcx, [tmp_q2]
    jae .d_done
    mov rbx, rcx
    jmp .d_loop
.d_done:
    mov qword [active_group_id], 0
.out:
    pop r14
    pop r12
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; ============================================================ busqueda / ir a linea
open_search_prompt:
    mov qword [prompt_mode], 1
    mov rcx, [search_len]
    mov [prompt_len], rcx
    lea rsi, [search_buf]
    lea rdi, [prompt_buf]
    rep movsb
    ret

do_find_next:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    mov r8, [search_len]
    test r8, r8
    jz .out
    mov r9, [text_len]
    cmp r9, r8
    jb .notfound
    mov r10, [text_buf]
    mov r11, r9
    sub r11, r8
    mov rbx, [cursor_pos]
    xor edi, edi
.try:
    cmp rbx, r11
    ja .wrap
    xor ecx, ecx
.cmp:
    cmp rcx, r8
    jae .found
    lea rax, [rbx + rcx]
    movzx edx, byte [r10 + rax]
    lea rsi, [search_buf]
    movzx eax, byte [rsi + rcx]
    cmp edx, 'A'
    jb .f1
    cmp edx, 'Z'
    ja .f1
    or edx, 0x20
.f1:
    cmp eax, 'A'
    jb .f2
    cmp eax, 'Z'
    ja .f2
    or eax, 0x20
.f2:
    cmp eax, edx
    jne .next
    inc rcx
    jmp .cmp
.next:
    inc rbx
    jmp .try
.wrap:
    test edi, edi
    jnz .notfound
    mov edi, 1
    xor ebx, ebx
    jmp .try
.found:
    mov [sel_anchor], rbx
    add rbx, r8
    mov [cursor_pos], rbx
    mov qword [sel_active], 1
    mov qword [mark_mode], 0
    test edi, edi
    jnz .wr_msg
    SETSTATUS msg_found
    jmp .out
.wr_msg:
    SETSTATUS msg_wrapped
    jmp .out
.notfound:
    SETSTATUS msg_notfound
.out:
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; do_goto_line: rax = numero de linea (1..)
do_goto_line:
    push rbx
    push rcx
    push rdx
    mov rbx, [text_buf]
    mov rcx, [text_len]
    xor edx, edx                ; posicion
    mov r8, rax
    push r8
    mov r8, 1                   ; linea actual
    pop rax
.l:
    cmp r8, rax
    jae .done
    cmp rdx, rcx
    jae .done
.f:
    cmp rdx, rcx
    jae .done
    cmp byte [rbx + rdx], 10
    je .nl
    inc rdx
    jmp .f
.nl:
    inc rdx
    inc r8
    jmp .l
.done:
    mov [cursor_pos], rdx
    call clear_selection
    pop rdx
    pop rcx
    pop rbx
    ret

; ============================================================ dibujo
emit_move_rc:
    push rax
    push rdx
    mov byte [rdi], 27
    inc rdi
    mov byte [rdi], '['
    inc rdi
    call write_uint_ascii
    mov byte [rdi], ';'
    inc rdi
    pop rax
    call write_uint_ascii
    mov byte [rdi], 'H'
    inc rdi
    pop rax
    ret

write_uint_ascii:
    push rbx
    push rcx
    push rdx
    xor rcx, rcx
    mov rbx, 10
    test rax, rax
    jnz .dloop
    mov byte [rdi], '0'
    inc rdi
    jmp .done
.dloop:
    xor rdx, rdx
    div rbx
    add dl, '0'
    push rdx
    inc rcx
    test rax, rax
    jnz .dloop
.ploop:
    pop rax
    mov [rdi], al
    inc rdi
    dec rcx
    jnz .ploop
.done:
    pop rdx
    pop rcx
    pop rbx
    ret

; write_line_num: rax = numero, alineado a la derecha segun gutter_digits
write_line_num:
    push rbx
    push rcx
    push rdx
    mov rbx, rax
    mov ecx, 1
    mov edx, 10
.cnt:
    cmp rbx, rdx
    jb .cnt_done
    imul rdx, rdx, 10
    inc ecx
    jmp .cnt
.cnt_done:
    mov rdx, [gutter_digits]
    sub rdx, rcx
    jbe .nopad
.pad:
    mov byte [rdi], ' '
    inc rdi
    dec rdx
    jnz .pad
.nopad:
    mov rax, rbx
    call write_uint_ascii
    mov byte [rdi], ' '
    inc rdi
    mov byte [rdi], '|'
    inc rdi
    mov byte [rdi], ' '
    inc rdi
    pop rdx
    pop rcx
    pop rbx
    ret

; fit_to_width: r8 = inicio, rdi = fin -> rellena/corta a columnas de pantalla
fit_to_width:
    push rax
    push rcx
    mov rax, rdi
    sub rax, r8
    movzx rcx, word [winsize + 2]
    cmp rax, rcx
    jae .trunc
    sub rcx, rax
.pad:
    mov byte [rdi], ' '
    inc rdi
    dec rcx
    jnz .pad
    jmp .d
.trunc:
    mov rdi, r8
    add rdi, rcx
.d:
    pop rcx
    pop rax
    ret

; compute_metrics: lineas, ancho de margen, linea/columna del cursor, rango seleccionado
compute_metrics:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    mov rax, [cursor_pos]
    cmp rax, [text_len]
    jbe .c1
    mov rax, [text_len]
    mov [cursor_pos], rax
.c1:
    mov rbx, [text_buf]
    mov rcx, [text_len]
    xor r8d, r8d
    xor esi, esi
.cnt:
    cmp rsi, rcx
    jae .cnt_done
    cmp byte [rbx + rsi], 10
    jne .cn
    inc r8
.cn:
    inc rsi
    jmp .cnt
.cnt_done:
    inc r8
    mov [line_count], r8
    mov rax, r8
    xor ecx, ecx
    mov r9, 10
.dg:
    xor edx, edx
    div r9
    inc ecx
    test rax, rax
    jnz .dg
    cmp ecx, 3
    jae .dg_ok
    mov ecx, 3
.dg_ok:
    mov [gutter_digits], rcx
    add rcx, 3
    mov [gutter_w], rcx
    ; linea / columna del cursor
    xor r8d, r8d                ; linea
    xor r9d, r9d                ; columna
    xor esi, esi
    mov rdi, [cursor_pos]
.cl:
    cmp rsi, rdi
    jae .cl_done
    movzx eax, byte [rbx + rsi]
    inc rsi
    cmp eax, 10
    jne .cl1
    inc r8
    xor r9d, r9d
    jmp .cl
.cl1:
    cmp eax, 9
    jne .cl2
    or r9d, 3
    inc r9d
    jmp .cl
.cl2:
    and eax, 0xC0
    cmp eax, 0x80
    je .cl
    inc r9d
    jmp .cl
.cl_done:
    mov [cur_line], r8
    mov [cur_col], r9
    call has_selection
    test eax, eax
    jz .nosel
    call get_sel_range
    mov [sel_lo], rax
    mov [sel_hi], rdx
    jmp .out
.nosel:
    mov qword [sel_lo], 0
    mov qword [sel_hi], 0
.out:
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

update_scrolls:
    push rax
    push rdx
    push r8
    push r9
    movzx r8, word [winsize]
    sub r8, 2
    cmp r8, 1
    jge .v_ok
    mov r8d, 1
.v_ok:
    mov [rows_vis], r8
    mov rax, [cur_line]
    cmp rax, [row_scroll]
    jae .v_bot
    mov [row_scroll], rax
.v_bot:
    mov r9, [row_scroll]
    add r9, r8
    cmp rax, r9
    jb .h_scroll
    sub rax, r8
    inc rax
    mov [row_scroll], rax
.h_scroll:
    call get_gutter_width
    movzx r8, word [winsize + 2]
    sub r8, rax
    cmp r8, 1
    jge .h_ok
    mov r8d, 1
.h_ok:
    mov [text_w], r8
    mov rdx, [cur_col]
    cmp rdx, [col_scroll]
    jae .h_right
    mov [col_scroll], rdx
.h_right:
    mov r9, [col_scroll]
    add r9, r8
    cmp rdx, r9
    jb .done_s
    mov rax, rdx
    sub rax, r8
    inc rax
    mov [col_scroll], rax
.done_s:
    pop r9
    pop r8
    pop rdx
    pop rax
    ret

; Dibuja ventana modal centrada en azul con marco ASCII (+, -, |)
render_help_modal:
    push rbx
    push rcx
    push rdx
    push rsi
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13

    movzx r8, word [winsize]
    movzx r9, word [winsize + 2]

    mov r10, HELP_INNER_W
    add r10, 4
    cmp r9, r10
    jae .box_w_ok
    mov r10, r9
.box_w_ok:
    cmp r10, 6
    jae .min_w_ok
    mov r10, 6
.min_w_ok:

    mov r12, r9
    sub r12, r10
    shr r12, 1
    inc r12

    mov r11, HELP_LINE_CNT
    add r11, 2
    mov rax, r8
    sub rax, 2
    cmp rax, r11
    jae .box_h_ok
    mov r11, rax
.box_h_ok:
    cmp r11, 3
    jae .min_h_ok
    mov r11, 3
.min_h_ok:

    mov r13, r8
    sub r13, r11
    shr r13, 1
    inc r13

    xor rbx, rbx
.modal_row_loop:
    cmp rbx, r11
    jae .modal_done

    mov rax, r13
    add rax, rbx
    mov rdx, r12
    call emit_move_rc

    mov rsi, ansi_help_box
    mov rcx, ansi_help_box_l
    rep movsb

    test rbx, rbx
    jz .draw_horiz_border

    mov rax, r11
    dec rax
    cmp rbx, rax
    je .draw_horiz_border

    mov byte [rdi], '|'
    inc rdi
    mov byte [rdi], ' '
    inc rdi

    mov rcx, rbx
    dec rcx
    cmp rcx, HELP_LINE_CNT
    jae .blank_inner_line

    push r8
    push r9
    lea r8, [help_lines_ptr]
    mov rsi, [r8 + rcx * 8]
    lea r9, [help_lines_len]
    mov rcx, [r9 + rcx * 8]

    mov r8, r10
    sub r8, 4
    cmp rcx, r8
    jbe .copy_inner_ok
    mov rcx, r8
.copy_inner_ok:
    push rcx
    rep movsb
    pop rax

    mov rcx, r8
    sub rcx, rax
    test rcx, rcx
    jle .after_pad_inner
.pad_inner_loop:
    mov byte [rdi], ' '
    inc rdi
    dec rcx
    jnz .pad_inner_loop
.after_pad_inner:
    pop r9
    pop r8
    jmp .close_vert_border

.blank_inner_line:
    mov rcx, r10
    sub rcx, 4
.blank_inner_loop:
    mov byte [rdi], ' '
    inc rdi
    dec rcx
    jnz .blank_inner_loop

.close_vert_border:
    mov byte [rdi], ' '
    inc rdi
    mov byte [rdi], '|'
    inc rdi
    jmp .end_modal_row

.draw_horiz_border:
    mov byte [rdi], '+'
    inc rdi
    mov rcx, r10
    sub rcx, 2
.horiz_dash_loop:
    mov byte [rdi], '-'
    inc rdi
    dec rcx
    jnz .horiz_dash_loop
    mov byte [rdi], '+'
    inc rdi

.end_modal_row:
    mov rsi, ansi_reset
    mov rcx, ansi_reset_l
    rep movsb

    inc rbx
    jmp .modal_row_loop

.modal_done:
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

render_screen:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp

    call get_winsize
    call compute_metrics
    call update_scrolls

    lea rdi, [out_buf]
    EMIT ansi_pre, ansi_pre_l

    ; ---- barra superior
    mov eax, 1
    mov edx, 1
    call emit_move_rc
    EMIT ansi_top_bar, ansi_top_bar_l
    mov r8, rdi
    EMIT hdr_prefix, hdr_prefix_l
    mov rsi, [filename]
.cp_fn:
    lodsb
    test al, al
    jz .fn_done
    mov [rdi], al
    inc rdi
    jmp .cp_fn
.fn_done:
    cmp qword [dirty], 0
    je .no_dirty_hdr
    EMIT hdr_dirty, hdr_dirty_l
.no_dirty_hdr:
    EMIT hdr_ln_lbl, hdr_ln_lbl_l
    mov rax, [cur_line]
    inc rax
    call write_uint_ascii
    mov byte [rdi], '/'
    inc rdi
    mov rax, [line_count]
    call write_uint_ascii
    EMIT hdr_col_lbl, hdr_col_lbl_l
    mov rax, [cur_col]
    inc rax
    call write_uint_ascii
    call fit_to_width
    EMIT ansi_reset, ansi_reset_l

    ; ---- cuerpo
    mov r14, [col_scroll]
    add r14, [text_w]               ; limite derecho (columna absoluta)
    mov r12, [text_buf]
    mov r13, [text_len]
    xor ebx, ebx
    xor r15d, r15d
    mov rcx, [row_scroll]
.skip:
    test rcx, rcx
    jz .skip_done
.sk2:
    cmp rbx, r13
    jae .set_eof
    cmp byte [r12 + rbx], 10
    jne .sk3
    inc rbx
    dec rcx
    jmp .skip
.sk3:
    inc rbx
    jmp .sk2
.set_eof:
    mov r15d, 1
.skip_done:
    xor r9d, r9d

.row_loop:
    cmp r9, [rows_vis]
    jae .rows_done

    lea rax, [r9 + 2]
    mov edx, 1
    call emit_move_rc
    EMIT ansi_reset, ansi_reset_l

    test r15, r15
    jnz .tilde_row

    cmp qword [show_line_nums], 0
    je .no_gut
    EMIT ansi_lnum_dim, ansi_lnum_dim_l
    mov rax, [row_scroll]
    add rax, r9
    inc rax
    call write_line_num
    EMIT ansi_reset, ansi_reset_l
.no_gut:
    xor r10d, r10d                  ; columna visual
    xor r11d, r11d                  ; estilo actual (0 normal, 1 seleccion)

.char_loop:
    cmp r10, r14
    jae .skip_tail
    cmp rbx, r13
    jae .line_eof
    movzx r8d, byte [r12 + rbx]
    cmp r8d, 10
    je .line_nl
    mov rsi, rbx
    call char_len_at
    mov [chlen], rax
    mov ebp, 1
    cmp r8d, 9
    jne .w1
    mov ebp, r10d
    and ebp, 3
    neg ebp
    add ebp, 4
    jmp .w_done
.w1:
    mov eax, r8d
    and eax, 0xC0
    cmp eax, 0x80
    jne .w_done
    xor ebp, ebp
.w_done:
    xor edx, edx
    cmp rbx, [sel_lo]
    jb .sel_no
    cmp rbx, [sel_hi]
    jae .sel_no
    mov edx, 1
.sel_no:
.cell_loop:
    test ebp, ebp
    jz .cell_done
    cmp r10, [col_scroll]
    jb .cell_adv
    cmp r10, r14
    jae .cell_adv
    cmp edx, r11d
    je .style_ok
    test edx, edx
    jz .st_off
    EMIT ansi_sel, ansi_sel_l
    mov r11d, 1
    jmp .style_ok
.st_off:
    EMIT ansi_reset, ansi_reset_l
    xor r11d, r11d
.style_ok:
    cmp r8d, 9
    je .g_space
    cmp r8d, 32
    jb .g_dot
    cmp r8d, 127
    je .g_dot
    lea rsi, [r12 + rbx]
    mov rcx, [chlen]
    rep movsb
    jmp .cell_adv
.g_space:
    mov byte [rdi], ' '
    inc rdi
    jmp .cell_adv
.g_dot:
    mov byte [rdi], '.'
    inc rdi
.cell_adv:
    inc r10
    dec ebp
    jmp .cell_loop
.cell_done:
    add rbx, [chlen]
    jmp .char_loop

.skip_tail:
    cmp rbx, r13
    jae .line_eof
    cmp byte [r12 + rbx], 10
    je .tail_nl
    inc rbx
    jmp .skip_tail
.tail_nl:
    inc rbx
    jmp .row_end

.line_nl:
    cmp rbx, [sel_lo]
    jb .nl_plain
    cmp rbx, [sel_hi]
    jae .nl_plain
    cmp r10, [col_scroll]
    jb .nl_plain
    cmp r10, r14
    jae .nl_plain
    cmp r11d, 1
    je .nl_sp
    EMIT ansi_sel, ansi_sel_l
    mov r11d, 1
.nl_sp:
    mov byte [rdi], ' '
    inc rdi
.nl_plain:
    inc rbx
    jmp .row_end

.line_eof:
    mov r15d, 1
.row_end:
    EMIT ansi_reset, ansi_reset_l
    EMIT ansi_clr_eol, ansi_clr_eol_l
    inc r9
    jmp .row_loop

.tilde_row:
    mov byte [rdi], '~'
    inc rdi
    EMIT ansi_clr_eol, ansi_clr_eol_l
    inc r9
    jmp .row_loop

.rows_done:
    cmp qword [help_open], 0
    je .no_help
    call render_help_modal
.no_help:

    ; ---- barra inferior
    movzx eax, word [winsize]
    mov edx, 1
    call emit_move_rc

    cmp qword [prompt_mode], 0
    jne .ftr_prompt
    cmp qword [dirty], 0
    jne .use_yellow
    EMIT ansi_ftr_green, ansi_ftr_grn_l
    jmp .ftr_col_done
.use_yellow:
    EMIT ansi_ftr_yellow, ansi_ftr_yel_l
.ftr_col_done:
    mov r8, rdi
    cmp byte [status_msg], 0
    jne .ftr_status
    EMIT ftr_base, ftr_base_l
    jmp .ftr_fit
.ftr_status:
    lea rsi, [status_msg]
.cp_st:
    lodsb
    test al, al
    jz .ftr_fit
    mov [rdi], al
    inc rdi
    jmp .cp_st
.ftr_fit:
    call fit_to_width
    jmp .ftr_done

.ftr_prompt:
    EMIT ansi_ftr_cyan, ansi_ftr_cyan_l
    mov r8, rdi
    cmp qword [prompt_mode], 2
    je .pl_goto
    EMIT prm_search, prm_search_l
    jmp .pl_text
.pl_goto:
    EMIT prm_goto, prm_goto_l
.pl_text:
    lea rsi, [prompt_buf]
    mov rcx, [prompt_len]
    rep movsb
    ; columna del cursor del prompt = caracteres escritos
    mov rsi, r8
    xor ecx, ecx
.pc:
    cmp rsi, rdi
    jae .pc_done
    movzx eax, byte [rsi]
    inc rsi
    and eax, 0xC0
    cmp eax, 0x80
    je .pc
    inc ecx
    jmp .pc
.pc_done:
    mov [prompt_col], rcx
    call fit_to_width
.ftr_done:
    EMIT ansi_reset, ansi_reset_l

    ; ---- posicion del cursor
    cmp qword [prompt_mode], 0
    je .cur_text
    movzx eax, word [winsize]
    mov rdx, [prompt_col]
    inc rdx
    jmp .cur_clamp
.cur_text:
    mov rax, [cur_line]
    sub rax, [row_scroll]
    add rax, 2
    call get_gutter_width
    mov rdx, [cur_col]
    sub rdx, [col_scroll]
    add rdx, rax
    inc rdx
    mov rax, [cur_line]
    sub rax, [row_scroll]
    add rax, 2
.cur_clamp:
    movzx rcx, word [winsize + 2]
    cmp rdx, rcx
    jbe .col_ok
    mov rdx, rcx
.col_ok:
    call emit_move_rc

    cmp qword [help_open], 0
    jne .no_show
    EMIT ansi_show_cur, ansi_show_l
.no_show:

    mov rdx, rdi
    lea rsi, [out_buf]
    sub rdx, rsi
.wloop:
    mov rax, SYS_WRITE
    mov rdi, 1
    syscall
    cmp rax, -4
    je .wloop
    test rax, rax
    jle .wdone
    add rsi, rax
    sub rdx, rax
    jnz .wloop
.wdone:
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================ teclas
; handle_key: eax = tecla, [key_mods] = modificadores
handle_key:
    push rbx
    push r12
    push r13
    push r14
    mov r12d, eax
    mov r13, [key_mods]

    cmp r12d, KEY_EOF
    je quit_now
    cmp r12d, KEY_NONE
    je .hk_done
    cmp r12d, KEY_PASTE_BEGIN
    jne .h1
    call paste_begin
    jmp .hk_done
.h1:
    cmp r12d, KEY_PASTE_END
    jne .h2
    call paste_end
    jmp .hk_done
.h2:
    cmp qword [in_paste], 0
    je .h3
    call paste_add
    jmp .hk_done
.h3:
    mov rax, [edit_kind]
    mov [prev_kind], rax
    mov qword [edit_kind], 0
    mov byte [status_msg], 0

    cmp r12d, KEY_UP
    je .g_keep
    cmp r12d, KEY_DOWN
    je .g_keep
    cmp r12d, KEY_PGUP
    je .g_keep
    cmp r12d, KEY_PGDN
    je .g_keep
    mov qword [goal_valid], 0
.g_keep:
    cmp qword [prompt_mode], 0
    jne .hk_prompt
    cmp qword [help_open], 0
    je .h4
    mov qword [help_open], 0        ; cualquier tecla cierra la ayuda
    jmp .hk_done
.h4:
    test r13d, MOD_ALT
    jnz .hk_alt
    cmp r12d, 0x100
    jae .hk_special

    cmp r12d, 1
    je .c_selall
    cmp r12d, 3
    je .c_copy
    cmp r12d, 4
    je .c_dup
    cmp r12d, 6
    je .c_find
    cmp r12d, 7
    je .c_goto
    cmp r12d, 8
    je .c_help
    cmp r12d, 9
    je .c_tab
    cmp r12d, 10
    je .c_insbelow
    cmp r12d, 11
    je .c_delline
    cmp r12d, 13
    je .c_enter
    cmp r12d, 14
    je .c_lnum
    cmp r12d, 17
    je .c_quit
    cmp r12d, 19
    je .c_save
    cmp r12d, 22
    je .c_paste
    cmp r12d, 23
    je .c_delword
    cmp r12d, 24
    je .c_cut
    cmp r12d, 25
    je .c_redo
    cmp r12d, 26
    je .c_undo
    cmp r12d, 27
    je .c_esc
    cmp r12d, 127
    je .c_bs
    cmp r12d, 32
    jb .hk_done
    jmp .c_type

.hk_special:
    cmp r12d, KEY_F1
    je .c_help
    cmp r12d, KEY_F3
    je .c_findnext
    cmp r12d, KEY_DEL
    je .c_del
    cmp r12d, KEY_UP
    jb .hk_done
    cmp r12d, KEY_PGDN
    ja .hk_done
    jmp .hk_move

.hk_alt:
    cmp r12d, KEY_UP
    je .a_up
    cmp r12d, KEY_DOWN
    je .a_dn
    cmp r12d, 0x80
    jae .hk_done
    or r12d, 0x20
    cmp r12d, 'a'
    je .a_mark
    cmp r12d, 'u'
    je .a_desel
    cmp r12d, 'l'
    je .a_line
    jmp .hk_done

.a_up:
    mov qword [quit_armed], 0
    mov edi, 1
    call swap_lines_block
    jmp .hk_done
.a_dn:
    mov qword [quit_armed], 0
    xor edi, edi
    call swap_lines_block
    jmp .hk_done
.a_mark:
    call toggle_mark_mode
    jmp .hk_done
.a_desel:
    call do_deselect
    jmp .hk_done
.a_line:
    call do_select_line
    jmp .hk_done

.c_selall:
    call do_select_all
    jmp .hk_done
.c_copy:
    call do_copy
    jmp .hk_done
.c_cut:
    mov qword [quit_armed], 0
    call do_cut
    jmp .hk_done
.c_paste:
    mov qword [quit_armed], 0
    call do_paste
    jmp .hk_done
.c_dup:
    mov qword [quit_armed], 0
    call do_duplicate_line
    jmp .hk_done
.c_undo:
    mov qword [quit_armed], 0
    call do_undo
    jmp .hk_done
.c_redo:
    mov qword [quit_armed], 0
    call do_redo
    jmp .hk_done
.c_help:
    call toggle_help_modal
    jmp .hk_done
.c_lnum:
    call toggle_line_nums
    jmp .hk_done
.c_save:
    call save_file
    jmp .hk_done
.c_delline:
    mov qword [quit_armed], 0
    call do_delete_current_line
    jmp .hk_done
.c_tab:
    call do_tab
    jmp .hk_done
.c_esc:
    call clear_selection
    jmp .hk_done
.c_find:
    call open_search_prompt
    jmp .hk_done
.c_goto:
    mov qword [prompt_mode], 2
    mov qword [prompt_len], 0
    jmp .hk_done
.c_findnext:
    cmp qword [search_len], 0
    je .c_find
    call do_find_next
    jmp .hk_done

.c_quit:
    cmp qword [dirty], 0
    je quit_now
    cmp qword [quit_armed], 1
    je quit_now
    mov qword [quit_armed], 1
    SETSTATUS msg_unsaved
    jmp .hk_done

; ---- escribir un byte (UTF-8 llega byte a byte)
.c_type:
    mov qword [quit_armed], 0
    xor esi, esi
    call has_selection
    test eax, eax
    jz .ty1
    mov esi, 1
.ty1:
    cmp r12d, ' '
    jne .ty2
    mov esi, 1
.ty2:
    mov edi, 1
    call choose_group
    call has_selection
    test eax, eax
    jz .ty3
    call get_sel_range
    call delete_range
.ty3:
    call clear_selection
    mov [key_byte], r12b
    mov rdi, [cursor_pos]
    lea rsi, [key_byte]
    mov edx, 1
    mov r8d, 1
    call insert_bytes
    test rax, rax
    jz .ty4
    inc qword [cursor_pos]
.ty4:
    mov qword [active_group_id], 0
    jmp .hk_done

; ---- Enter con autoindent
.c_enter:
    mov qword [quit_armed], 0
    mov edi, 4
    mov esi, 1
    call choose_group
    call has_selection
    test eax, eax
    jz .en1
    call get_sel_range
    call delete_range
.en1:
    call clear_selection
    mov rdx, [cursor_pos]
    call build_newline_indent
    mov rdx, rax
    mov rdi, [cursor_pos]
    lea rsi, [tmp_buf]
    mov r8d, 1
    push rdx
    call insert_bytes
    pop rdx
    test rax, rax
    jz .en2
    add [cursor_pos], rdx
.en2:
    mov qword [active_group_id], 0
    jmp .hk_done

; ---- Ctrl+J: nueva linea abajo
.c_insbelow:
    mov qword [quit_armed], 0
    mov edi, 4
    mov esi, 1
    call choose_group
    call has_selection
    test eax, eax
    jz .ib1
    call get_sel_range
    call delete_range
.ib1:
    call clear_selection
    mov rdx, [text_len]
    call build_newline_indent
    push rax
    call move_end_vscode
    pop rdx
    mov rdi, [cursor_pos]
    lea rsi, [tmp_buf]
    mov r8d, 1
    push rdx
    call insert_bytes
    pop rdx
    test rax, rax
    jz .ib2
    add [cursor_pos], rdx
.ib2:
    mov qword [active_group_id], 0
    jmp .hk_done

; ---- Retroceso
.c_bs:
    mov qword [quit_armed], 0
    call has_selection
    test eax, eax
    jz .bs1
    mov edi, 2
    mov esi, 1
    call choose_group
    call get_sel_range
    call delete_range
    mov qword [active_group_id], 0
    jmp .hk_done
.bs1:
    call clear_selection
    mov rax, [cursor_pos]
    test rax, rax
    jz .hk_done
    mov edi, 2
    xor esi, esi
    call choose_group
    mov rax, [cursor_pos]
    call prev_char_start
    mov rdi, rax
    mov rdx, [cursor_pos]
    sub rdx, rax
    mov r8d, 1
    mov rbx, rax
    call delete_bytes
    mov [cursor_pos], rbx
    mov qword [active_group_id], 0
    jmp .hk_done

; ---- Supr
.c_del:
    mov qword [quit_armed], 0
    call has_selection
    test eax, eax
    jz .dl1
    mov edi, 3
    mov esi, 1
    call choose_group
    call get_sel_range
    call delete_range
    mov qword [active_group_id], 0
    jmp .hk_done
.dl1:
    call clear_selection
    mov rax, [cursor_pos]
    cmp rax, [text_len]
    jae .hk_done
    mov edi, 3
    xor esi, esi
    call choose_group
    mov rsi, [cursor_pos]
    call char_len_at
    mov rdi, [cursor_pos]
    mov edx, eax
    mov r8d, 1
    call delete_bytes
    mov qword [active_group_id], 0
    jmp .hk_done

; ---- Ctrl+W: borrar palabra anterior
.c_delword:
    mov qword [quit_armed], 0
    call has_selection
    test eax, eax
    jz .dw1
    mov edi, 4
    mov esi, 1
    call choose_group
    call get_sel_range
    call delete_range
    mov qword [active_group_id], 0
    jmp .hk_done
.dw1:
    call clear_selection
    mov rbx, [cursor_pos]
    test rbx, rbx
    jz .hk_done
    call word_left_impl
    mov r14, [cursor_pos]
    cmp r14, rbx
    jae .hk_done
    mov [cursor_pos], rbx
    mov edi, 4
    mov esi, 1
    call choose_group
    mov rdi, r14
    mov rdx, rbx
    sub rdx, r14
    mov r8d, 1
    call delete_bytes
    mov [cursor_pos], r14
    mov qword [active_group_id], 0
    jmp .hk_done

; ---- movimiento (con o sin Shift)
.hk_move:
    test r13d, MOD_SHIFT
    jnz .mv_shift
    cmp qword [mark_mode], 0
    jne .mv_exec
    call has_selection
    test eax, eax
    jz .mv_clr
    test r13d, MOD_CTRL
    jnz .mv_clr
    cmp r12d, KEY_LEFT
    jne .mv_r
    call get_sel_range
    mov [cursor_pos], rax
    call clear_selection
    jmp .hk_done
.mv_r:
    cmp r12d, KEY_RIGHT
    jne .mv_clr
    call get_sel_range
    mov [cursor_pos], rdx
    call clear_selection
    jmp .hk_done
.mv_clr:
    call clear_selection
.mv_exec:
    call do_cursor_move
    jmp .hk_done
.mv_shift:
    cmp qword [sel_active], 0
    jne .mv_s2
    mov rax, [cursor_pos]
    mov [sel_anchor], rax
    mov qword [sel_active], 1
.mv_s2:
    call do_cursor_move
    call normalize_selection
    jmp .hk_done

; ---- teclas dentro del prompt (buscar / ir a linea)
.hk_prompt:
    cmp r12d, 27
    je .p_cancel
    cmp r12d, 13
    je .p_enter
    cmp r12d, 10
    je .p_enter
    cmp r12d, KEY_F3
    je .p_enter
    cmp r12d, 127
    je .p_bs
    cmp r12d, 8
    je .p_bs
    cmp r12d, 21
    je .p_clear
    cmp r12d, 255
    ja .hk_done
    cmp r12d, 32
    jb .hk_done
    cmp qword [prompt_mode], 2
    jne .p_add
    cmp r12d, '0'
    jb .hk_done
    cmp r12d, '9'
    ja .hk_done
.p_add:
    mov rax, [prompt_len]
    cmp rax, 100
    jae .hk_done
    lea rcx, [prompt_buf]
    mov [rcx + rax], r12b
    inc qword [prompt_len]
    jmp .hk_done
.p_bs:
    mov rax, [prompt_len]
    test rax, rax
    jz .hk_done
    dec rax
    lea rcx, [prompt_buf]
.p_bs2:
    test rax, rax
    jz .p_bs3
    mov dl, [rcx + rax]
    and dl, 0xC0
    cmp dl, 0x80
    jne .p_bs3
    dec rax
    jmp .p_bs2
.p_bs3:
    mov [prompt_len], rax
    jmp .hk_done
.p_clear:
    mov qword [prompt_len], 0
    jmp .hk_done
.p_cancel:
    mov qword [prompt_mode], 0
    jmp .hk_done
.p_enter:
    mov rcx, [prompt_len]
    mov rax, [prompt_mode]
    mov qword [prompt_mode], 0
    test rcx, rcx
    jz .hk_done
    cmp rax, 2
    je .p_goto
    mov [search_len], rcx
    lea rsi, [prompt_buf]
    lea rdi, [search_buf]
    rep movsb
    call do_find_next
    jmp .hk_done
.p_goto:
    lea rsi, [prompt_buf]
    xor eax, eax
    xor edx, edx
.pg:
    cmp rdx, rcx
    jae .pg_done
    movzx ebx, byte [rsi + rdx]
    sub ebx, '0'
    imul rax, rax, 10
    add rax, rbx
    cmp rax, 100000000
    ja .pg_done
    inc rdx
    jmp .pg
.pg_done:
    call do_goto_line
    jmp .hk_done

.hk_done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

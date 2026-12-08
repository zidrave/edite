#!/usr/bin/env python3
# EDITE - reimplementacion Python 3 basada en la especificacion y edite(1).asm
# Copyright (C) 2026 ZIDRAVE.NET
# SPDX-License-Identifier: GPL-3.0-or-later

import os, sys, time, base64, shutil, platform

# Backend elegido automaticamente. Los imports especificos se hacen solo en
# la plataforma que los necesita, para que Windows no falle al importar.
PLATFORM = sys.platform
IS_WINDOWS = os.name == "nt"
IS_POSIX = os.name == "posix"
if IS_POSIX:
    import termios, fcntl, struct, select, signal
if IS_WINDOWS:
    import msvcrt
    import ctypes
    from ctypes import wintypes

BUF_CAP = 4_194_304
CLIP_CAP = PASTE_CAP = 1_048_576
UNDO_MAX = 131_072
UNDO_DATA_CAP = 16_777_216
OSC52_MAX = 49_152
ESC = b'\x1b'
CSI = ESC + b'['

HELP = [
"    COMANDOS DE EDITE (cualquier tecla cierra)",
"  F1 / Ctrl+H    : Abrir / cerrar esta ayuda",
"  Ctrl+S         : Guardar    Ctrl+Q : Salir (doble ^Q)",
"  Ctrl+F Buscar | F3 Siguiente | Ctrl+G Ir a linea N",
"  Ctrl+A Todo | Alt+U Deseleccionar | Alt+L Linea",
"  Alt + A        : Activar / desactivar marca + mover",
"  Shift+Flechas/Home/End/PgUp/PgDn : Seleccionar",
"  Ctrl+Izq/Der   : Saltar palabras (+Shift selecciona)",
"  Alt+Arriba/Abajo : Mover linea actual",
"  Ctrl + J       : Nueva linea abajo (autoindenta)",
"  Ctrl + K       : Borrar linea actual completa (Undo)",
"  Ctrl + C / X / V : Copiar / Cortar / Pegar (linea/sel)",
"  Ctrl + D       : Duplicar linea",
"  Ctrl + Z / Y   : Deshacer / Rehacer",
"  Ctrl + N       : Mostrar / ocultar numeros de linea",
"  Tab / Shift+Tab: Indentar / quitar sangria (con sel.)",
"  Ctrl+W Borra palabra | Retroceso/Supr Borra car./sel.",
"  Ctrl+Home/End  : Inicio / fin del archivo | PgUp/PgDn",
"  * EDITE multiplataforma | Python 3 | ZIDRAVE.NET *",
]
SHORTCUTS = b' F1/^H Ayuda | ^S Guardar | ^Q Salir | ^F Buscar | ^G Ir | ^N Num | ^C/^X/^V | ^D Dup | ^Z/^Y Undo/Redo'


def utf_len(buf, p):
    if p >= len(buf): return 1
    c = buf[p]
    if c < 0x80: return 1
    n = 2 if 0xC2 <= c <= 0xDF else 3 if 0xE0 <= c <= 0xEF else 4 if 0xF0 <= c <= 0xF4 else 1
    return min(n, max(1, len(buf)-p))

def prev_char(buf, p):
    if p <= 0: return 0
    q = p-1
    while q > 0 and 0x80 <= buf[q] <= 0xBF: q -= 1
    return q

def char_class(c):
    if c in (9,10,13,32): return 0
    if c == 95 or c >= 128 or 48 <= c <= 57 or 65 <= c <= 90 or 97 <= c <= 122: return 1
    return 2

def ascii_fold(x):
    return x+32 if 65 <= x <= 90 else x

class Editor:
    def __init__(self, path):
        self.path = path
        self.buf = bytearray()
        self.pos = 0
        self.anchor = 0
        self.sel = False
        self.mark = False
        self.show_nums = True
        self.dirty = False
        self.quit_armed = False
        self.help = False
        self.status = ''
        self.clip = b''
        self.search = b''
        self.prompt = None
        self.prompt_data = bytearray()
        self.row_scroll = self.col_scroll = 0
        self.goal_col = None
        self.rows = 24; self.cols = 80; self.rows_vis = 22
        self.orig = None; self.raw = False
        self.undo = []; self.redo = []; self.undo_bytes = 0
        self.paste_mode = False; self.paste_data = bytearray()
        self.running = True
        self.osc52 = os.environ.get('TERM') != 'linux'
        self.load_protected = False
        self.load()

    def load(self):
        try:
            with open(self.path, 'rb') as f:
                data = f.read(BUF_CAP - 1)
                extra = f.read(1)
            if extra:
                self.buf = bytearray(data[:BUF_CAP-1]); self.load_protected = True
                self.status = '[Archivo truncado: excede 4 MiB]'
            else:
                self.buf = bytearray(data)
        except FileNotFoundError:
            self.buf = bytearray(); self.status = '[Archivo nuevo]'
        except OSError:
            self.buf = bytearray(); self.load_protected = True; self.status = '[Error al leer archivo]'

    def write(self, b):
        if not b: return
        view = memoryview(b)
        while view:
            try: n = os.write(1, view)
            except InterruptedError: continue
            if n <= 0: break
            view = view[n:]

    def winsize(self):
        # shutil usa el mecanismo nativo de cada sistema operativo.
        try:
            size = shutil.get_terminal_size((80, 24))
            self.cols = size.columns if size.columns >= 20 else 80
            self.rows = size.lines if size.lines >= 4 else 24
        except Exception:
            self.rows, self.cols = 24, 80
        self.rows_vis = max(1, self.rows - 2)

    def raw_on(self):
        if IS_POSIX:
            self.orig = termios.tcgetattr(0)
            raw = termios.tcgetattr(0)
            raw[0] &= ~(termios.ICRNL | termios.IXON)
            raw[1] |= termios.OPOST
            raw[3] &= ~(termios.ECHO | termios.ICANON | termios.ISIG)
            raw[6][termios.VMIN] = 1
            raw[6][termios.VTIME] = 0
            termios.tcsetattr(0, termios.TCSAFLUSH, raw)
            self.raw = True
        elif IS_WINDOWS:
            # Activar ANSI/VT en Windows 10+ y UTF-8 para la salida de consola.
            kernel = ctypes.windll.kernel32
            self._win_out_handle = kernel.GetStdHandle(-11)  # STD_OUTPUT_HANDLE
            self._win_in_handle = kernel.GetStdHandle(-10)   # STD_INPUT_HANDLE
            mode = wintypes.DWORD()
            if not kernel.GetConsoleMode(self._win_out_handle, ctypes.byref(mode)):
                raise OSError("EDITE necesita una consola Windows interactiva")
            self._win_old_out_mode = mode.value
            if not kernel.SetConsoleMode(self._win_out_handle, mode.value | 0x0004):
                raise OSError("No se pudo activar el modo ANSI/VT de Windows")
            in_mode = wintypes.DWORD()
            if kernel.GetConsoleMode(self._win_in_handle, ctypes.byref(in_mode)):
                self._win_old_in_mode = in_mode.value
                # Desactivar Quick Edit y habilitar entrada extendida.
                new_mode = (in_mode.value | 0x0080) & ~(0x0001 | 0x0002 | 0x0004 | 0x0040)
                kernel.SetConsoleMode(self._win_in_handle, new_mode)
            kernel.SetConsoleOutputCP(65001)
            self.raw = True
        else:
            raise OSError("Sistema operativo no compatible con la terminal de EDITE")
        self.write(b'\x1b[?1049h\x1b[?2004h\x1b[2J\x1b[H')

    def restore(self):
        if self.raw:
            if IS_POSIX and self.orig is not None:
                try: termios.tcsetattr(0, termios.TCSAFLUSH, self.orig)
                except Exception: pass
            elif IS_WINDOWS:
                try:
                    kernel = ctypes.windll.kernel32
                    if hasattr(self, "_win_old_out_mode"):
                        kernel.SetConsoleMode(self._win_out_handle, self._win_old_out_mode)
                    if hasattr(self, "_win_old_in_mode"):
                        kernel.SetConsoleMode(self._win_in_handle, self._win_old_in_mode)
                except Exception: pass
            self.raw = False
        self.write(b'\x1b[0m\x1b[?25h\x1b[?7h\x1b[?2004l\x1b[?1049l')

    def set_status(self,s): self.status=s[:120]; self.quit_armed=False
    def line_bounds(self,p=None):
        if p is None: p=self.pos
        p=max(0,min(p,len(self.buf)))
        a=self.buf.rfind(b'\n',0,p)+1
        z=self.buf.find(b'\n',p)
        if z<0: z=len(self.buf)
        return a,z+(1 if z<len(self.buf) else 0),z
    def line_starts(self):
        starts=[0]
        starts.extend(i+1 for i,x in enumerate(self.buf) if x==10)
        return starts
    def metrics(self,p=None):
        if p is None:p=self.pos
        line=self.buf.count(10,0,p)
        st=self.buf.rfind(b'\n',0,p)+1
        col=0; i=st
        while i<p:
            c=self.buf[i]
            if c==9: col += 4-col%4; i+=1
            elif c>=128:
                n=utf_len(self.buf,i); col+=1; i+=n
            else: col+=1; i+=1
        return line,col
    def pos_vcol(self,start,end,target):
        col=0;i=start
        while i<end and col<target:
            c=self.buf[i]
            if c==9: nc=col+4-col%4
            else: nc=col+1
            if nc>target: break
            col=nc; i+=utf_len(self.buf,i)
        return i
    def bounds(self):
        return (min(self.anchor,self.pos),max(self.anchor,self.pos)) if self.sel else (self.pos,self.pos)
    def clear_sel(self): self.sel=False; self.mark=False; self.anchor=self.pos
    def select_all(self): self.anchor=0; self.pos=len(self.buf); self.sel=True; self.mark=False; self.set_status('[Todo seleccionado]')
    def select_line(self):
        a,b,_=self.line_bounds(); self.anchor=a; self.pos=b; self.sel=(b>a); self.mark=False; self.set_status('[Linea seleccionada]')
    def move_to(self,p,shift=False,vertical=False):
        p=max(0,min(len(self.buf),p))
        if shift:
            if not self.sel: self.anchor=self.pos
            self.pos=p; self.sel=(self.pos!=self.anchor) or self.mark
        else:
            if self.sel and not self.mark and p!=self.pos:
                lo,hi=self.bounds()
                if p==self.pos: pass
                elif p<self.pos: p=lo
                else: p=hi
            self.pos=p
            if not self.mark: self.sel=False; self.anchor=p
        if not vertical:self.goal_col=None
        self.quit_armed=False
    def move_h(self,d,shift=False,word=False):
        if self.sel and not shift and not word:
            lo,hi=self.bounds(); self.move_to(lo if d<0 else hi); return
        p=self.pos
        if word:
            if d<0:
                while p>0 and char_class(self.buf[prev_char(self.buf,p)])==0:p=prev_char(self.buf,p)
                if p>0:
                    k=char_class(self.buf[prev_char(self.buf,p)])
                    while p>0 and char_class(self.buf[prev_char(self.buf,p)])==k:p=prev_char(self.buf,p)
            else:
                while p<len(self.buf) and char_class(self.buf[p])==0:p+=utf_len(self.buf,p)
                if p<len(self.buf):
                    k=char_class(self.buf[p])
                    while p<len(self.buf) and char_class(self.buf[p])==k:p+=utf_len(self.buf,p)
        else: p=prev_char(self.buf,p) if d<0 else min(len(self.buf),p+utf_len(self.buf,p))
        self.move_to(p,shift)
    def move_home(self,shift=False):
        a,_,_=self.line_bounds(); p=a
        while p<len(self.buf) and self.buf[p] in (32,9):p+=1
        self.move_to(a if self.pos==p else p,shift)
    def move_end(self,shift=False): self.move_to(self.line_bounds()[2],shift)
    def move_v(self,d,shift=False):
        line,col=self.metrics()
        if self.goal_col is None:self.goal_col=col
        starts=self.line_starts(); target=max(0,min(len(starts)-1,line+d))
        st=starts[target]; en=self.buf.find(b'\n',st)
        if en<0:en=len(self.buf)
        p=self.pos_vcol(st,en,self.goal_col)
        self.move_to(p,shift,True)
    def page(self,d,shift=False):
        self.winsize()
        for _ in range(max(1,self.rows_vis-1)): self.move_v(d,shift)
    def record_group(self, ops):
        if not ops:return
        self.undo.append(ops); self.undo_bytes += sum(len(x[2]) for x in ops)
        self.redo.clear()
        if len(self.undo)>UNDO_MAX or self.undo_bytes>UNDO_DATA_CAP:
            self.undo.clear(); self.redo.clear(); self.undo_bytes=0
    def replace_range(self,a,b,data, label='edit'):
        if len(self.buf)-(b-a)+len(data)>BUF_CAP-1:self.set_status('[Buffer lleno]'); return False
        old=bytes(self.buf[a:b]); cur=self.pos
        self.buf[a:b]=data; self.pos=a+len(data); self.anchor=self.pos; self.sel=False; self.mark=False
        self.dirty=True; self.quit_armed=False
        ops=[]
        if old: ops.append(('del',a,old,cur,self.pos))
        if data: ops.append(('ins',a,bytes(data),cur,self.pos))
        self.record_group(ops)
        return True
    def undo_once(self,redo=False):
        src=self.redo if redo else self.undo; dst=self.undo if redo else self.redo
        if not src:self.set_status('[Nada que rehacer]' if redo else '[Nada que deshacer]');return
        ops=src.pop()
        seq=ops if redo else list(reversed(ops))
        for typ,p,data,cb,ca in seq:
            if redo:
                if typ=='ins':self.buf[p:p]=data
                else:del self.buf[p:p+len(data)]
                self.pos=ca
            else:
                if typ=='ins':del self.buf[p:p+len(data)]
                else:self.buf[p:p]=data
                self.pos=cb
        dst.append(ops); self.anchor=self.pos; self.sel=False; self.mark=False; self.dirty=True
        self.set_status('[Rehecho]' if redo else '[Deshecho]')
    def save(self):
        if self.load_protected:self.set_status('[No guardado: carga incompleta o archivo >4 MiB]');return
        try:
            fd=os.open(self.path,os.O_WRONLY|os.O_CREAT|os.O_TRUNC,0o644)
            try:
                v=memoryview(self.buf)
                while v:
                    try:n=os.write(fd,v)
                    except InterruptedError:continue
                    if n<=0:raise OSError('write')
                    v=v[n:]
            finally:os.close(fd)
            self.dirty=False; self.quit_armed=False; self.set_status('[Guardado]')
        except OSError:self.set_status('[Error al guardar]')
    def delete_selection(self):
        if not self.sel:return False
        a,b=self.bounds(); return self.replace_range(a,b,b'')
    def insert(self,data):
        if self.sel:a,b=self.bounds()
        else:a=b=self.pos
        self.replace_range(a,b,data)
    def indent(self,out=False):
        if not self.sel:
            a,_,_=self.line_bounds(); lead=self.buf[a:a+1]
            if out:
                n=1 if lead==b'\t' else min(4,len(self.buf[a:])-len(self.buf[a:].lstrip(b' ')))
                if n:self.replace_range(a,a+n,b'')
            else:
                _,col=self.metrics(); n=4-col%4 or 4; self.insert(b' '*n)
            return
        lo,hi=self.bounds(); starts=[0]+[i+1 for i,x in enumerate(self.buf[:hi]) if x==10]
        starts=[x for x in starts if lo<=x<=hi]
        if not starts: starts=[self.buf.rfind(b'\n',0,lo)+1]
        # una sola unidad de undo: aplicar desde atras
        oldpos=self.pos; ops=[]
        for p in reversed(starts):
            if out:
                n=1 if self.buf[p:p+1]==b'\t' else min(4,len(self.buf[p:])-len(self.buf[p:].lstrip(b' ')))
                if n:
                    d=bytes(self.buf[p:p+n]); self.buf[p:p+n]=b''; ops.append(('del',p,d,oldpos,oldpos))
            else:self.buf[p:p]=b'    '; ops.append(('ins',p,b'    ',oldpos,oldpos))
        if ops:
            delta=sum(len(o[2])*(1 if o[0]=='ins' else -1) for o in ops)
            self.anchor=max(0,self.anchor+(delta if self.anchor>=lo else 0)); self.pos=max(0,self.pos+(delta if self.pos>=lo else 0))
            self.dirty=True; self.record_group(ops)
    def line_delete(self):
        a,b,_=self.line_bounds()
        if b==a and a>0:a-=1
        self.replace_range(a,b,b''); self.set_status('[Linea borrada]')
    def duplicate(self):
        a,b,z=self.line_bounds(); data=bytes(self.buf[a:b])
        if z==len(self.buf) and data and not data.endswith(b'\n'): data=b'\n'+data
        self.pos=b; self.sel=False; self.insert(data)
    def move_line(self,d):
        a,b,_=self.line_bounds(); starts=self.line_starts()
        idx=self.buf.count(b'\n',0,a)
        _,_,line_end=self.line_bounds()
        offset=max(0,min(self.pos-a,line_end-a))
        if d<0 and idx>0:
            block_start=starts[idx-1]; block_end=b
            previous=bytes(self.buf[block_start:a])
            current=bytes(self.buf[a:block_end])
            final_nl=block_end>block_start and self.buf[block_end-1]==10
            prev_content=previous[:-1] if previous.endswith(b'\n') else previous
            cur_content=current[:-1] if current.endswith(b'\n') else current
            swapped=cur_content+b'\n'+prev_content+(b'\n' if final_nl else b'')
            self.replace_range(block_start,block_end,swapped)
            self.pos=block_start+min(offset,len(cur_content))
        elif d>0 and idx+1<len(starts):
            nxt=starts[idx+1]
            block_end=starts[idx+2] if idx+2<len(starts) else len(self.buf)
            current=bytes(self.buf[a:nxt]); following=bytes(self.buf[nxt:block_end])
            final_nl=block_end>a and self.buf[block_end-1]==10
            cur_content=current[:-1] if current.endswith(b'\n') else current
            next_content=following[:-1] if following.endswith(b'\n') else following
            swapped=next_content+b'\n'+cur_content+(b'\n' if final_nl else b'')
            self.replace_range(a,block_end,swapped)
            self.pos=a+len(next_content)+1+min(offset,len(cur_content))
        else:return
        self.clear_sel(); self.goal_col=None
    def copy(self,cut=False):
        if self.sel:a,b=self.bounds()
        else:a,b,_=self.line_bounds()
        self.clip=bytes(self.buf[a:b][:CLIP_CAP])
        if self.osc52 and self.clip:
            payload=base64.b64encode(self.clip[:OSC52_MAX]); self.write(b'\x1b]52;c;'+payload+b'\x07')
        if cut:
            self.replace_range(a,b,b''); self.set_status('[Cortado]')
        else:self.set_status('[Copiado]')
    def paste(self):
        if self.clip:self.insert(self.clip); self.set_status('[Pegado]')
    def find_next(self):
        if not self.search:self.prompt='search';self.prompt_data=bytearray();return
        hay=bytes(self.buf); needle=self.search
        def find(a,b):
            n=len(needle)
            for i in range(a,max(a,b-n+1)):
                if all(ascii_fold(hay[i+j])==ascii_fold(x) for j,x in enumerate(needle)):return i
            return -1
        p=find(self.pos,len(hay)); wrapped=False
        if p<0:p=find(0,self.pos);wrapped=p>=0
        if p>=0:self.anchor=p;self.pos=p+len(needle);self.sel=True;self.mark=False;self.set_status('[Encontrado (vuelta al inicio)]' if wrapped else '[Encontrado]')
        else:self.set_status('[No encontrado]')
    def goto_line(self):
        try:n=max(1,min(100_000_000,int(self.prompt_data or b'1')))
        except ValueError:n=1
        starts=self.line_starts(); self.pos=starts[min(n-1,len(starts)-1)] if n<=len(starts) else len(self.buf)
        self.clear_sel(); self.prompt=None; self.set_status('')
    def enter(self,below=False):
        if self.sel:self.delete_selection()
        a,_,z=self.line_bounds(); p=z if below else self.pos
        indent=bytearray();i=a
        while i<p and self.buf[i] in (32,9) and len(indent)<199:indent.append(self.buf[i]);i+=1
        self.insert(b'\n'+bytes(indent))
    def backspace(self):
        if self.sel:self.delete_selection();return
        if self.pos:self.replace_range(prev_char(self.buf,self.pos),self.pos,b'')
    def delete(self):
        if self.sel:self.delete_selection();return
        if self.pos<len(self.buf):self.replace_range(self.pos,self.pos+utf_len(self.buf,self.pos),b'')
    def backword(self):
        if self.sel:self.delete_selection();return
        p=self.pos
        while p>0 and char_class(self.buf[prev_char(self.buf,p)])==0:p=prev_char(self.buf,p)
        if p>0:
            k=char_class(self.buf[prev_char(self.buf,p)])
            while p>0 and char_class(self.buf[prev_char(self.buf,p)])==k:p=prev_char(self.buf,p)
        self.replace_range(p,self.pos,b'')
    def prompt_key(self,key):
        if key=='ESC':self.prompt=None;self.set_status('');return
        if key in ('ENTER','F3'):
            if self.prompt=='search':self.search=bytes(self.prompt_data);self.prompt=None;self.find_next()
            else:self.goto_line()
            return
        if key=='BACKSPACE':
            if self.prompt_data:
                p=prev_char(self.prompt_data,len(self.prompt_data));del self.prompt_data[p:]
            return
        if key=='CTRL_U':self.prompt_data.clear();return
        if isinstance(key,bytes) and key and key[0]>=32:
            if self.prompt=='goto' and not (48<=key[0]<=57):return
            if len(self.prompt_data)+len(key)<=100:self.prompt_data.extend(key)

    def read_key(self):
        if IS_WINDOWS:
            return self._read_key_windows()
        b = os.read(0, 1)
        if not b: return 'EOF'
        c = b[0]
        if c == 27:
            poll = select.poll(); poll.register(0, select.POLLIN)
            if not poll.poll(40): return 'ESC'
            seq = os.read(0, 1)
            if seq == b'[':
                s = b''
                while len(s) < 32:
                    if not poll.poll(40): break
                    x = os.read(0, 1); s += x
                    if x and x[0] in b'~ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz': break
                return self.decode_csi(s)
            if seq == b'O':
                x = os.read(0, 1); return {'P':'F1','R':'F3'}.get(x.decode('latin1'),'UNKNOWN')
            if seq: return ('ALT', seq)
            return 'ESC'
        return self._control_key(c)

    def _control_key(self, c):
        controls = {13:'ENTER', 10:'CTRL_J', 127:'BACKSPACE', 8:'CTRL_H',
          9:'TAB', 3:'CTRL_C', 4:'CTRL_D', 5:'CTRL_E', 6:'CTRL_F',
          7:'CTRL_G', 11:'CTRL_K', 14:'CTRL_N', 16:'CTRL_P',
          17:'CTRL_Q', 19:'CTRL_S', 21:'CTRL_U', 22:'CTRL_V',
          23:'CTRL_W', 24:'CTRL_X', 25:'CTRL_Y', 26:'CTRL_Z', 1:'CTRL_A'}
        return controls.get(c, bytes([c]))

    def _read_key_windows(self):
        ch = msvcrt.getwch()
        if ch in ('\x00', '\xe0'):
            scan = msvcrt.getwch()
            keys = {'H':('UP',False,False,False), 'P':('DOWN',False,False,False),
                    'K':('LEFT',False,False,False), 'M':('RIGHT',False,False,False),
                    'G':'HOME', 'O':'END', 'I':'PGUP', 'Q':'PGDN',
                    'S':'DELETE', 'R':'INS', ';':'F1', '=':'F3'}
            return keys.get(scan, 'UNKNOWN')
        if ch == '\x1b':
            # Escape y Alt se distinguen con una ventana corta de lectura.
            deadline = time.monotonic() + 0.04
            while time.monotonic() < deadline:
                if msvcrt.kbhit():
                    nxt = msvcrt.getwch()
                    return ('ALT', nxt.encode('utf-8', 'replace'))
                time.sleep(0.002)
            return 'ESC'
        if ch == '\r': return 'ENTER'
        if ch == '\n': return 'CTRL_J'
        if ch == '\b': return 'BACKSPACE'
        if ch == '\t': return 'TAB'
        if len(ch) == 1 and ord(ch) < 32:
            return self._control_key(ord(ch))
        # getwch entrega caracteres Unicode; conservar pares sustitutos.
        if 0xD800 <= ord(ch) <= 0xDBFF:
            if msvcrt.kbhit():
                low = msvcrt.getwch()
                ch += low
        return ch.encode('utf-8', 'replace')
    def decode_csi(self,s):
        # xterm: 1;mod A/B/C/D/H/F, numeric tilde sequences
        try:
            t=s.decode('ascii'); parts=t[:-1].split(';'); final=t[-1]
            mod=int(parts[-1]) if len(parts)>1 and parts[-1].isdigit() else 1
            shift=mod in (2,4,6,8); ctrl=mod in (5,6,7,8); alt=mod in (3,4,7,8)
            base={'A':'UP','B':'DOWN','C':'RIGHT','D':'LEFT','H':'HOME','F':'END'}.get(final)
            if final=='Z':return 'SHIFT_TAB'
            if base:return (base,shift,ctrl,alt)
            if final=='~':
                n=int(parts[0]); k={1:'HOME',2:'INS',3:'DELETE',4:'END',5:'PGUP',6:'PGDN',11:'F1',13:'F3',200:'PASTE_BEGIN',201:'PASTE_END'}.get(n,'UNKNOWN')
                return k
        except Exception:pass
        return 'UNKNOWN'
    def handle(self,k):
        if self.help:self.help=False;return
        if self.paste_mode:
            if k=='PASTE_END':
                data=bytes(self.paste_data).replace(b'\r\n',b'\n').replace(b'\r',b'\n')
                data=bytes(x for x in data if x in (9,10) or (x>=32 and x!=127))
                self.paste_mode=False;self.paste_data.clear();self.insert(data);self.set_status('[Pegado]')
            elif isinstance(k,bytes) and len(self.paste_data)<PASTE_CAP:self.paste_data.extend(k)
            return
        if k=='PASTE_BEGIN':self.paste_mode=True;self.paste_data.clear();return
        if self.prompt:
            self.prompt_key(k);return
        if self.status:self.status=''
        if isinstance(k,tuple) and k and k[0]=='ALT':
            x=k[1][:1].lower()
            if x==b'a':
                if self.sel:
                    self.clear_sel(); self.set_status('[Marca desactivada]')
                else:
                    self.mark=True; self.sel=True; self.anchor=self.pos
                    self.set_status('[Marca activa: mueve el cursor | Alt+A cancela]')
            elif x==b'u':self.clear_sel();self.set_status('[Deseleccionado]')
            elif x==b'l':self.select_line()
            return
        if isinstance(k,tuple) and k and k[0] in ('UP','DOWN','LEFT','RIGHT','HOME','END','PGUP','PGDN'):
            name,sh,ct,al=k
            if al and name in ('UP','DOWN'):self.move_line(-1 if name=='UP' else 1);return
            if name=='LEFT':self.move_h(-1,sh,ct)
            elif name=='RIGHT':self.move_h(1,sh,ct)
            elif name=='UP':self.move_v(-1,sh)
            elif name=='DOWN':self.move_v(1,sh)
            elif name=='HOME':self.move_to(0,sh) if ct else self.move_home(sh)
            elif name=='END':self.move_to(len(self.buf),sh) if ct else self.move_end(sh)
            elif name=='PGUP':self.page(-1,sh)
            elif name=='PGDN':self.page(1,sh)
            return
        if k=='ESC':self.clear_sel();return
        actions={
          'CTRL_S':self.save,'CTRL_A':self.select_all,'CTRL_C':lambda:self.copy(False),'CTRL_X':lambda:self.copy(True),'CTRL_V':self.paste,
          'CTRL_D':self.duplicate,'CTRL_Z':lambda:self.undo_once(False),'CTRL_Y':lambda:self.undo_once(True),'CTRL_K':self.line_delete,
          'CTRL_W':self.backword,'CTRL_N':self.toggle_nums,'CTRL_H':lambda:self.open_help(),'F1':self.open_help,
          'CTRL_F':lambda:self.open_prompt('search'),'F3':self.find_next,'CTRL_G':lambda:self.open_prompt('goto'),
          'CTRL_J':lambda:self.enter(True),'CTRL_Q':self.quit_key,'BACKSPACE':self.backspace,'DELETE':self.delete,
          'TAB':lambda:self.indent(False),'SHIFT_TAB':lambda:self.indent(True)
        }
        if k in actions:actions[k]();return
        if k=='ENTER':self.enter(False);return
        if isinstance(k,bytes) and k and k[0]>=32 and k[0]!=127:self.insert(k)
    def toggle_nums(self):self.show_nums=not self.show_nums;self.set_status('[Numeracion activada]' if self.show_nums else '[Numeracion oculta]')
    def open_help(self):self.help=True;self.set_status('[Ayuda abierta: cualquier tecla cierra]')
    def open_prompt(self,kind):self.prompt=kind;self.prompt_data=bytearray(self.search if kind=='search' else b'')
    def quit_key(self):
        if not self.dirty:self.running=False
        elif self.quit_armed:self.running=False
        else:self.quit_armed=True;self.status='[Cambios sin guardar: ^Q otra vez para salir]'

    def render(self):
        self.winsize(); line,col=self.metrics(); starts=self.line_starts(); total=len(starts)
        digits=max(3,len(str(total))) if self.show_nums else 0; gutter=digits+3 if self.show_nums else 0
        tw=max(1,self.cols-gutter); curline=line
        if curline<self.row_scroll:self.row_scroll=curline
        if curline>=self.row_scroll+self.rows_vis:self.row_scroll=curline-self.rows_vis+1
        if col<self.col_scroll:self.col_scroll=col
        if col>=self.col_scroll+tw:self.col_scroll=col-tw+1
        name=os.path.basename(self.path) or self.path
        head=f' EDITE | {name}'+(' [Modificado]' if self.dirty else '')+f'  |  Linea {line+1}/{total}  |  Col {col+1}'
        out=bytearray(b'\x1b[?25l\x1b[?7l\x1b[0m\x1b[1;1H\x1b[41;97;1m')
        out.extend(head.encode('utf-8','replace')[:self.cols].ljust(self.cols,b' '));out.extend(b'\x1b[0m')
        for r in range(self.rows_vis):
            idx=self.row_scroll+r; out.extend(f'\x1b[{r+2};1H'.encode())
            if idx>=total:out.extend(b'\x1b[90m~\x1b[0m\x1b[K');continue
            a=starts[idx]; z=self.buf.find(b'\n',a)
            if z<0:z=len(self.buf)
            if self.show_nums:out.extend(b'\x1b[38;5;244m'+f'{idx+1:>{digits}} | '.encode()+b'\x1b[0m')
            colv=0;i=a; visible=0
            sel_lo,sel_hi=self.bounds()
            while i<z:
                c=self.buf[i]; n=utf_len(self.buf,i)
                width=(4-colv%4) if c==9 else 1
                if colv+width>self.col_scroll and colv<self.col_scroll+tw:
                    active=self.sel and sel_lo<=i<sel_hi
                    if active:out.extend(b'\x1b[30;107m')
                    if c==9:out.extend(b' '*width)
                    elif c<32 or c==127:out.extend(b'.')
                    else:out.extend(self.buf[i:i+n])
                    if active:out.extend(b'\x1b[0m')
                    visible+=width
                colv+=width;i+=n
            out.extend(b'\x1b[K')
        out.extend(f'\x1b[{self.rows};1H'.encode())
        if self.prompt:
            label=b' Buscar: ' if self.prompt=='search' else b' Ir a linea: '
            msg=label+bytes(self.prompt_data)
            out.extend(b'\x1b[46;30m'+msg[:self.cols].ljust(self.cols,b' ')+b'\x1b[0m')
            x=min(self.cols,len(label)+len(self.prompt_data)+1);out.extend(f'\x1b[{self.rows};{x}H\x1b[?25h'.encode())
        else:
            msg=self.status.encode('utf-8','replace') if self.status else SHORTCUTS
            out.extend((b'\x1b[43;30m' if self.dirty else b'\x1b[42;30m')+msg[:self.cols].ljust(self.cols,b' ')+b'\x1b[0m')
            # Cursor visual, aproximado al modelo byte/columna del ASM
            x=max(1,min(self.cols,gutter+col-self.col_scroll+1)); y=max(2,min(self.rows,line-self.row_scroll+2))
            out.extend(f'\x1b[{y};{x}H\x1b[?25h'.encode())
        if self.help:self.render_help(out)
        self.write(out)
    def render_help(self,out):
        w=min(64,self.cols); h=min(len(HELP)+2,self.rows-2); x=max(1,(self.cols-w)//2+1); y=max(1,(self.rows-h)//2+1)
        out.extend(b'\x1b[?25l')
        for r in range(h):
            out.extend(f'\x1b[{y+r};{x}H\x1b[44;97;1m'.encode())
            if r==0 or r==h-1:s='+'+'-'*(w-2)+'+'
            else:
                idx=r-1;s='|'+(HELP[idx] if idx<len(HELP) else '').ljust(w-2)[:w-2]+'|'
            out.extend(s.rstrip('\n').encode('utf-8','replace')[:w].ljust(w,b' '))
        out.extend(b'\x1b[0m')

    def run(self):
        if not os.isatty(0) or not os.isatty(1):
            print('Error: se requiere una terminal interactiva (TTY).',file=sys.stderr);return 1
        self.raw_on(); self.winsize()
        if IS_POSIX:
            try: signal.signal(signal.SIGWINCH, lambda *_: None)
            except (AttributeError, ValueError): pass
            try: signal.signal(signal.SIGTERM, lambda *_: (_ for _ in ()).throw(SystemExit(128 + signal.SIGTERM)))
            except (AttributeError, ValueError): pass
        try:
            while self.running:
                if IS_POSIX:
                    poller = select.poll(); poller.register(0, select.POLLIN)
                    if not poller.poll(0): self.render()
                else:
                    self.render()
                k = self.read_key()
                if k == 'EOF': break
                self.handle(k)
        finally: self.restore()
        return 0


def main():
    if len(sys.argv)<2:
        print('Uso: edite <archivo>');return 1
    try:return Editor(sys.argv[1]).run()
    except KeyboardInterrupt:return 130
    except Exception as e:
        try:
            if IS_POSIX: termios.tcsetattr(0, termios.TCSAFLUSH, termios.tcgetattr(0))
        except Exception: pass
        print(f'EDITE: error: {e}',file=sys.stderr);return 1

if __name__=='__main__':sys.exit(main())

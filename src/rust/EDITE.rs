// EDITE — reimplementación Rust de EDITE NASM v2
// Copyright (C) 2026 ZIDRAVE.NET
// SPDX-License-Identifier: GPL-3.0-or-later
// Fuente única: compilar como binario Cargo con el manifiesto adjunto.
// El documento ASM es la autoridad funcional. Las posiciones del documento son bytes.

use crossterm::{
    cursor::{Hide, MoveTo, Show},
    event::{self, DisableBracketedPaste, EnableBracketedPaste, Event, KeyCode, KeyEvent, KeyEventKind, KeyModifiers},
    execute, queue,
    style::{Attribute, Color, Print, ResetColor, SetAttribute, SetBackgroundColor, SetForegroundColor},
    terminal::{self, Clear, ClearType, EnterAlternateScreen, LeaveAlternateScreen},
};
use std::{
    env, fs::File, io::{self, Read, Write}, path::{Path, PathBuf},
    time::Duration,
};

const BUF_CAP: usize = 4_194_304;
const TEXT_MAX: usize = BUF_CAP - 1;
const CLIP_CAP: usize = 1_048_576;
const PASTE_CAP: usize = 1_048_576;
const UNDO_MAX: usize = 131_072;
const UNDO_DATA_CAP: usize = 16_777_216;
const OSC52_MAX: usize = 49_152;
const PROMPT_MAX: usize = 100;
const STATUS_MAX: usize = 120;
const HELP: [&str; 19] = [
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
    "  * Codigo hecho en Peru por ZIDRAVE.NET * (x86_64 NASM)",
];
const SHORTCUTS: &str = " F1/^H Ayuda | ^S Guardar | ^Q Salir | ^F Buscar | ^G Ir | ^N Num | ^C/^X/^V | ^D Dup | ^Z/^Y Undo/Redo";

#[derive(Clone, Copy, PartialEq, Eq)] enum Prompt { Search, Goto }
#[derive(Clone)] struct EditOp { insert: bool, pos: usize, bytes: Vec<u8>, before: usize, after: usize }
#[derive(Clone)] struct UndoGroup { id: u64, ops: Vec<EditOp> }

struct Editor {
    path: PathBuf, buf: Vec<u8>, pos: usize, anchor: usize, selected: bool, mark: bool,
    show_nums: bool, help: bool, dirty: bool, quit_armed: bool, protected: bool,
    status: String, prompt: Option<Prompt>, prompt_data: Vec<u8>, search: Vec<u8>,
    clip: Vec<u8>, undo: Vec<UndoGroup>, redo: Vec<UndoGroup>,
    undo_bytes: usize, active_group: Option<u64>, next_group: u64,
    prev_kind: u8, edit_kind: u8, typing_gid: u64,
    goal_col: Option<usize>, row_scroll: usize, col_scroll: usize,
    osc52: bool, running: bool,
}

impl Editor {
    fn new(path: PathBuf) -> Self {
        let (buf, protected, status) = match File::open(&path) {
            Ok(f) => {
                let mut b = Vec::with_capacity(TEXT_MAX.min(64 * 1024));
                match f.take((TEXT_MAX + 1) as u64).read_to_end(&mut b) {
                    Ok(_) if b.len() > TEXT_MAX => { b.truncate(TEXT_MAX); (b, true, "[Archivo truncado: excede 4 MiB]".into()) },
                    Ok(_) => (b, false, String::new()),
                    Err(_) => (Vec::new(), true, "[Error al leer archivo]".into()),
                }
            }
            Err(e) if e.kind() == io::ErrorKind::NotFound => (Vec::new(), false, "[Archivo nuevo]".into()),
            Err(_) => (Vec::new(), true, "[Error al leer archivo]".into()),
        };
        let term = env::var("TERM").unwrap_or_default();
        Self { path, buf, pos: 0, anchor: 0, selected: false, mark: false, show_nums: true,
            help: false, dirty: false, quit_armed: false, protected, status, prompt: None,
            prompt_data: Vec::new(), search: Vec::new(), clip: Vec::new(),
            undo: Vec::new(), redo: Vec::new(), undo_bytes: 0,
            active_group: None, next_group: 1, prev_kind: 0, edit_kind: 0, typing_gid: 0,
            goal_col: None, row_scroll: 0, col_scroll: 0,
            osc52: term != "linux", running: true }
    }
    fn set_status(&mut self, s: &str) { self.status = s.chars().take(STATUS_MAX).collect(); }
    fn has_selection(&self) -> bool { self.selected && self.pos!=self.anchor }
    fn bounds(&self) -> (usize, usize) { if !self.has_selection() { (self.pos,self.pos) } else { (self.pos.min(self.anchor),self.pos.max(self.anchor)) } }
    fn clear_sel(&mut self) { self.selected=false; self.mark=false; self.anchor=self.pos; }
    fn select_all(&mut self) {
        self.anchor=0; self.pos=self.buf.len(); self.selected=!self.buf.is_empty(); self.mark=false;
        self.set_status("[Todo seleccionado]");
    }
    fn select_line(&mut self) {
        let (a,_,after)=self.line_bounds();
        if a==after { self.clear_sel(); self.pos=a; }
        else { self.anchor=a; self.pos=after; self.selected=true; self.mark=false; }
        self.set_status("[Linea seleccionada]");
    }
    fn line_bounds(&self) -> (usize,usize,usize) {
        let p=self.pos.min(self.buf.len()); let a=self.buf[..p].iter().rposition(|&b|b==b'\n').map_or(0,|i|i+1);
        let z=self.buf[p..].iter().position(|&b|b==b'\n').map_or(self.buf.len(),|i|p+i);
        (a,z,if z<self.buf.len(){z+1}else{z})
    }
    fn line_starts(&self) -> Vec<usize> { let mut v=vec![0]; for (i,&b) in self.buf.iter().enumerate(){if b==b'\n'{v.push(i+1)}} v }
    fn metrics_at(&self, p:usize) -> (usize,usize) {
        let p=p.min(self.buf.len()); let line=self.buf[..p].iter().filter(|&&b|b==b'\n').count();
        let a=self.buf[..p].iter().rposition(|&b|b==b'\n').map_or(0,|i|i+1);
        (line, visual_col(&self.buf[a..p]))
    }
    fn replace(&mut self, a:usize,b:usize,data:&[u8]) {
        let a=a.min(self.buf.len()); let b=b.min(self.buf.len()).max(a);
        if self.buf.len()-(b-a)+data.len()>TEXT_MAX { self.set_status("[Buffer lleno]"); return; }
        let old=self.buf[a..b].to_vec(); let before=self.pos;
        self.buf.splice(a..b,data.iter().copied()); self.pos=a+data.len(); self.anchor=self.pos;
        self.selected=false; self.mark=false; self.dirty=true; self.quit_armed=false; self.goal_col=None;
        let mut ops=Vec::new();
        if !old.is_empty(){ops.push(EditOp{insert:false,pos:a,bytes:old,before,after:self.pos});}
        if !data.is_empty(){ops.push(EditOp{insert:true,pos:a,bytes:data.to_vec(),before,after:self.pos});}
        if !ops.is_empty(){
            self.redo.clear();
            let id=self.active_group.unwrap_or_else(||{let n=self.next_group;self.next_group=self.next_group.wrapping_add(1).max(1);n});
            if self.active_group.is_some() && self.undo.last().map_or(false,|g|g.id==id) {
                self.undo.last_mut().unwrap().ops.extend(ops);
            } else { self.undo.push(UndoGroup{id,ops}); }
            self.recount_undo_bytes(); self.trim_undo();
        }
    }
    fn begin_group(&mut self) {
        let id=self.next_group; self.next_group=self.next_group.wrapping_add(1).max(1);
        self.active_group=Some(id);
    }
    fn choose_group(&mut self,kind:u8,force_new:bool) {
        if self.prev_kind!=kind || force_new || self.typing_gid==0 {
            let id=self.next_group; self.next_group=self.next_group.wrapping_add(1).max(1);
            self.typing_gid=id;
        }
        self.active_group=Some(self.typing_gid);
        self.edit_kind=kind;
    }
    fn end_group(&mut self) { self.active_group=None; }
    fn recount_undo_bytes(&mut self) {
        self.undo_bytes=self.undo.iter().flat_map(|g|g.ops.iter()).map(|o|o.bytes.len()).sum();
    }
    fn trim_undo(&mut self) {
        let entries:usize=self.undo.iter().map(|g|g.ops.len()).sum();
        if entries>UNDO_MAX || self.undo_bytes>UNDO_DATA_CAP {
            // El ASM reinicia el historial completo al alcanzar cualquiera de
            // los límites, en lugar de podar grupos antiguos individualmente.
            let last=self.undo.pop(); self.undo.clear();
            if let Some(g)=last {
                let bytes:usize=g.ops.iter().map(|o|o.bytes.len()).sum();
                if g.ops.len()<=UNDO_MAX && bytes<=UNDO_DATA_CAP { self.undo.push(g); }
            }
            self.redo.clear(); self.recount_undo_bytes();
        }
    }
    fn undo_redo(&mut self, redo:bool) {
        let group=if redo{self.redo.pop()}else{self.undo.pop()};
        let Some(g)=group else {self.set_status(if redo{"[Nada que rehacer]"}else{"[Nada que deshacer]"});return};
        if redo { for o in &g.ops { if o.insert {self.buf.splice(o.pos..o.pos,o.bytes.iter().copied());} else {let e=(o.pos+o.bytes.len()).min(self.buf.len());self.buf.drain(o.pos..e);} self.pos=o.after.min(self.buf.len()); } self.undo.push(g);self.set_status("[Rehecho]"); }
        else { for o in g.ops.iter().rev() { if o.insert {let e=(o.pos+o.bytes.len()).min(self.buf.len());self.buf.drain(o.pos..e);} else {self.buf.splice(o.pos..o.pos,o.bytes.iter().copied());} self.pos=o.before.min(self.buf.len()); } self.redo.push(g);self.set_status("[Deshecho]"); }
        self.clear_sel();self.active_group=None;self.recount_undo_bytes();self.dirty=true;
    }
    fn save(&mut self) {
        if self.protected {self.set_status("[No guardado: carga incompleta o archivo >4 MiB]");return;}
        let result=(||->io::Result<()> {
            let mut f=open_for_save(&self.path)?;
            f.write_all(&self.buf)?;
            f.flush()?;
            close_saved_file(f)
        })();
        if result.is_ok(){self.dirty=false;self.quit_armed=false;self.set_status("[Guardado]")}else{self.set_status("[Error al guardar]")}
    }
    fn insert(&mut self,d:&[u8]) {let (a,b)=self.bounds();self.replace(a,b,d);}
    fn delete_sel(&mut self)->bool {if !self.has_selection(){return false}let(a,b)=self.bounds();self.replace(a,b,&[]);true}
    fn char_len(&self,p:usize)->usize { utf_len(&self.buf,p) }
    fn prev_char(&self,p:usize)->usize { prev_utf(&self.buf,p) }
    fn move_to(&mut self,p:usize,shift:bool) {
        let p=p.min(self.buf.len());
        if shift {
            if !self.selected { self.anchor=self.pos; }
            self.selected=true;
        } else if !self.mark {
            self.clear_sel();
        }
        self.pos=p;
        if self.selected && !self.mark && self.pos==self.anchor { self.selected=false; }
        self.goal_col=None;
    }
    fn move_key(&mut self, key: KeyCode, shift: bool, ctrl: bool) {
        // El ASM colapsa una selección con izquierda/derecha cuando no hay Shift
        // ni Ctrl. En modo Alt+A, los movimientos normales conservan el ancla.
        if !shift && !ctrl && !self.mark && self.has_selection() {
            let (lo,hi)=self.bounds();
            match key {
                KeyCode::Left => { self.pos=lo; self.clear_sel(); self.goal_col=None; return; }
                KeyCode::Right => { self.pos=hi; self.clear_sel(); self.goal_col=None; return; }
                _ => {}
            }
        }
        match key {
            KeyCode::Left => self.move_horizontal(-1,shift,ctrl),
            KeyCode::Right => self.move_horizontal(1,shift,ctrl),
            KeyCode::Up => self.vertical(-1,shift,1),
            KeyCode::Down => self.vertical(1,shift,1),
            KeyCode::Home => if ctrl { self.move_to(0,shift) } else { self.home(shift) },
            KeyCode::End => if ctrl { self.move_to(self.buf.len(),shift) } else { self.end(shift) },
            _ => {}
        }
    }
    fn home(&mut self,shift:bool) {let(a,_,_)=self.line_bounds();let mut first=a;while first<self.buf.len()&&first<self.line_bounds().1&&matches!(self.buf[first],b' '|b'\t'){first+=1;}let p=if self.pos==first{a}else{first};self.move_to(p,shift);}
    fn end(&mut self,shift:bool) {let(_,z,_)=self.line_bounds();self.move_to(z,shift);}
    fn vertical(&mut self,dir:i32,shift:bool,rows:usize) {
        let (line,col)=self.metrics_at(self.pos);
        let goal=*self.goal_col.get_or_insert(col);
        let starts=self.line_starts();
        let target=(line as i64+dir as i64).clamp(0,starts.len().saturating_sub(1) as i64) as usize;
        let p=pos_at_vcol(&self.buf,starts[target],goal);
        self.move_to(p,shift); self.goal_col=Some(goal); let _=rows;
    }
    fn move_horizontal(&mut self,dir:i32,shift:bool,word:bool) {let mut p=self.pos;if dir<0{if word{while p>0&&class(self.buf[self.prev_char(p)])==0{p=self.prev_char(p)}if p>0{let k=class(self.buf[self.prev_char(p)]);while p>0&&class(self.buf[self.prev_char(p)])==k{p=self.prev_char(p)}}}else{p=self.prev_char(p)}}else if word{while p<self.buf.len()&&class(self.buf[p])==0{p+=self.char_len(p)}if p<self.buf.len(){let k=class(self.buf[p]);while p<self.buf.len()&&class(self.buf[p])==k{p+=self.char_len(p)}}}else if p<self.buf.len(){p+=self.char_len(p)}self.move_to(p,shift);}
    fn enter(&mut self,below:bool) {
        self.choose_group(4,true);
        if self.selected { self.delete_sel(); }
        let (a,line_end,_)=self.line_bounds();
        let p=if below { line_end } else { self.pos };
        let mut insertion=Vec::with_capacity(200);
        let mut i=a;
        while i<p && matches!(self.buf[i],b' '|b'\t') && insertion.len()<199 {
            insertion.push(self.buf[i]); i+=1;
        }
        // Una sola inserción: Enter/Ctrl+J deben deshacerse como una unidad.
        insertion.insert(0,b'\n');
        self.pos=p;
        self.clear_sel();
        self.replace(p,p,&insertion);
        self.end_group();
    }
    fn backspace(&mut self){
        let had_selection=self.has_selection();
        self.choose_group(2,had_selection);
        if had_selection { self.delete_sel(); self.end_group(); return; }
        self.clear_sel();
        if self.pos>0{let p=self.prev_char(self.pos);self.replace(p,self.pos,&[]);}
        self.end_group();
    }
    fn delete(&mut self){
        let had_selection=self.has_selection();
        self.choose_group(3,had_selection);
        if had_selection { self.delete_sel(); self.end_group(); return; }
        self.clear_sel();
        if self.pos<self.buf.len(){let z=self.pos+self.char_len(self.pos);self.replace(self.pos,z,&[]);}
        self.end_group();
    }
    fn backword(&mut self){
        let had_selection=self.has_selection();
        self.choose_group(4,true);
        if had_selection { self.delete_sel(); self.end_group(); return; }
        self.clear_sel();
        let mut p=self.pos;
        while p>0&&class(self.buf[self.prev_char(p)])==0{p=self.prev_char(p)}
        if p>0{let k=class(self.buf[self.prev_char(p)]);while p>0&&class(self.buf[self.prev_char(p)])==k{p=self.prev_char(p)}}
        self.replace(p,self.pos,&[]); self.end_group();
    }
    fn line_delete(&mut self){
        let (a,content_end,after)=self.line_bounds();
        // El ASM no borra una línea sin bytes. Para una última línea no
        // terminada en LF, incluye el LF anterior si existe.
        if a==content_end { return; }
        let start=if after==self.buf.len() && content_end==after && a>0 && self.buf[a-1]==b'\n' { a-1 } else { a };
        self.replace(start,after,&[]); self.set_status("[Linea borrada]");
    }
    fn duplicate(&mut self){
        let (a,content_end,after)=self.line_bounds();
        let data=if after>content_end {
            // Si la línea termina en LF, la copia también debe conservarlo.
            self.buf[a..after].to_vec()
        } else {
            // La última línea (incluida una línea vacía) no tiene LF:
            // el ASM construye LF + contenido en el búfer temporal.
            let mut v=Vec::with_capacity(content_end-a+1); v.push(b'\n'); v.extend_from_slice(&self.buf[a..content_end]);
            if v.len()>262_143 { self.set_status("[Linea demasiado larga para duplicar]"); return; }
            v
        };
        self.pos=after; self.clear_sel(); self.insert(&data);
    }
    fn copy(&mut self,cut:bool){let(a,b)=if self.has_selection(){self.bounds()}else{let(a,_,z)=self.line_bounds();(a,z)};self.clip=self.buf[a..b].iter().copied().take(CLIP_CAP).collect();if self.osc52&&!self.clip.is_empty(){let enc=base64(&self.clip[..self.clip.len().min(OSC52_MAX)]);let mut out=io::stdout();let _=write!(out,"\x1b]52;c;{}\x07",enc);let _=out.flush();}if cut{self.replace(a,b,&[]);self.set_status("[Cortado]")}else{self.set_status("[Copiado]")}}
    fn paste(&mut self){if !self.clip.is_empty(){let d=self.clip.clone();self.insert(&d);self.set_status("[Pegado]")}}
    fn find_next(&mut self){
        if self.search.is_empty(){self.prompt=Some(Prompt::Search);self.prompt_data.clear();return}
        let n=self.search.len();
        let fold=|b:u8|if b.is_ascii_uppercase(){b+32}else{b};
        let find=|start:usize,end:usize|->Option<usize>{
            if n==0||end<n{return None}
            (start..=end-n).find(|&i|self.buf[i..i+n].iter().zip(&self.search).all(|(&a,&b)|fold(a)==fold(b)))
        };
        let first=find(self.pos,self.buf.len());
        let wrapped=first.is_none();
        let found=first.or_else(||find(0,self.buf.len()));
        if let Some(p)=found {
            self.anchor=p;self.pos=p+n;self.selected=true;self.mark=false;
            self.set_status(if wrapped{"[Encontrado (vuelta al inicio)]"}else{"[Encontrado]"});
        } else { self.set_status("[No encontrado]"); }
    }
    fn goto_line(&mut self){
        let requested=std::str::from_utf8(&self.prompt_data).ok()
            .and_then(|s|s.parse::<u64>().ok()).unwrap_or(u64::MAX);
        let n=if requested>100_000_000 { usize::MAX } else { requested.max(1) as usize };
        let starts=self.line_starts();
        self.pos=if n<=starts.len(){starts[n-1]}else{self.buf.len()};
        self.clear_sel();self.prompt=None;self.set_status("");
    }
    fn indent(&mut self,out:bool){
        if !self.has_selection() {
            let (a,_,_)=self.line_bounds();
            let marked=self.mark; let old_anchor=self.anchor; let old_pos=self.pos;
            if out {
                let n=if self.buf.get(a)==Some(&b'\t'){1}else{self.buf[a..].iter().take_while(|&&b|b==b' ').count().min(4)};
                if n>0 {
                    self.replace(a,a+n,&[]);
                    let adjust=|v:usize| if v<=a {v} else {a+v.saturating_sub(a).saturating_sub(n)};
                    self.pos=adjust(old_pos); self.anchor=adjust(old_anchor);
                    if marked { self.mark=true; self.selected=true; }
                }
            } else {
                self.choose_group(4,true); let (_,c)=self.metrics_at(self.pos); let n=4-c%4;
                self.replace(self.pos,self.pos,&vec![b' ';n]); self.end_group();
                if marked { self.anchor=old_anchor; self.mark=true; self.selected=true; }
            }
            return;
        }
        let (lo,hi)=self.bounds();
        let old_anchor=self.anchor; let old_pos=self.pos; let old_mark=self.mark;
        let first_start=self.buf[..lo].iter().rposition(|&b|b==b'\n').map_or(0,|i|i+1);
        let mut starts=vec![first_start];
        for (i,&b) in self.buf[first_start..hi].iter().enumerate(){if b==b'\n'{starts.push(first_start+i+1)}}
        let ps:Vec<usize>=starts.into_iter().filter(|&p|p<hi).collect();
        self.begin_group();
        let mut anchor=old_anchor; let mut cursor=old_pos;
        for p in ps.into_iter().rev(){
            if out {
                let n=if self.buf.get(p)==Some(&b'\t'){1}else{self.buf[p..].iter().take_while(|&&b|b==b' ').count().min(4)};
                if n>0 { self.replace(p,p+n,&[]); if anchor>=p+n{anchor-=n}else if anchor>p{anchor=p;} if cursor>=p+n{cursor-=n}else if cursor>p{cursor=p;} }
            } else {
                self.replace(p,p,&[b' ';4]); if anchor>=p{anchor+=4;} if cursor>=p{cursor+=4;}
            }
        }
        self.end_group(); self.anchor=anchor.min(self.buf.len()); self.pos=cursor.min(self.buf.len());
        self.selected=true; self.mark=old_mark;
    }
    fn move_line(&mut self,dir:i32){
        let (a,_,after)=self.line_bounds();
        let starts=self.line_starts();
        let idx=starts.iter().position(|&p|p==a).unwrap_or(0);
        let line_end=after;
        let line_terminator=if line_end>a && self.buf[line_end-1]==b'\n' {1} else {0};
        let content_len=line_end-a-line_terminator;
        let offset=self.pos.saturating_sub(a).min(content_len);
        let (first_start,first_end,second_start,second_end)=if dir<0 {
            if idx==0 { return; }
            (starts[idx-1],a,a,line_end)
        } else {
            if idx+1>=starts.len() || line_end>=self.buf.len() { return; }
            let next=starts[idx+1];
            let end=if idx+2<starts.len(){starts[idx+2]}else{self.buf.len()};
            (a,next,next,end)
        };
        let span=second_end-first_start;
        if span>262_140 { return; }
        let first=self.buf[first_start..first_end].to_vec();
        let second=self.buf[second_start..second_end].to_vec();
        let ends_with_lf=second_end>first_start && self.buf[second_end-1]==b'\n';
        let mut data=Vec::with_capacity(span+1);
        data.extend_from_slice(&second);
        if !ends_with_lf { data.push(b'\n'); }
        if ends_with_lf {
            data.extend_from_slice(&first);
        } else if !first.is_empty() {
            // Elimina el LF final de la primera línea: se repone entre ambas.
            let cut=if first.last()==Some(&b'\n') {1} else {0};
            data.extend_from_slice(&first[..first.len()-cut]);
        }
        self.replace(first_start,second_end,&data);
        let separator=if ends_with_lf {0} else {1};
        self.pos=if dir<0 { first_start+offset } else { first_start+second.len()+separator+offset };
        self.clear_sel();
    }
    fn open_prompt(&mut self,p:Prompt){self.prompt=Some(p);self.prompt_data=if p==Prompt::Search{self.search.clone()}else{Vec::new()};}
    fn quit(&mut self){if !self.dirty||self.quit_armed{self.running=false}else{self.quit_armed=true;self.set_status("[Cambios sin guardar: ^Q otra vez para salir]")}}
    fn key(&mut self,k:KeyEvent){
        self.prev_kind=self.edit_kind; self.edit_kind=0;
        let is_quit=k.modifiers.contains(KeyModifiers::CONTROL)
            && !k.modifiers.contains(KeyModifiers::ALT)
            && matches!(k.code,KeyCode::Char('q')|KeyCode::Char('Q'));
        if !is_quit { self.quit_armed=false; }
        if self.help{self.help=false;return}
        if self.prompt.is_some(){self.prompt_key(k);return}
        if !self.status.is_empty(){self.status.clear()}
        let m=k.modifiers;let sh=m.contains(KeyModifiers::SHIFT);let ct=m.contains(KeyModifiers::CONTROL);let al=m.contains(KeyModifiers::ALT);
        if al {match k.code{
            KeyCode::Char('a')|KeyCode::Char('A')=>{if self.selected{self.clear_sel();self.set_status("[Marca desactivada]")}else{self.mark=true;self.selected=true;self.anchor=self.pos;self.set_status("[Marca activa: mueve el cursor | Alt+A cancela]")}},
            KeyCode::Char('u')|KeyCode::Char('U')=>{self.clear_sel();self.set_status("[Deseleccionado]")},
            KeyCode::Char('l')|KeyCode::Char('L')=>self.select_line(),
            KeyCode::Up=>{self.quit_armed=false;self.move_line(-1)},
            KeyCode::Down=>{self.quit_armed=false;self.move_line(1)}, _=>{}}
            return;
        }
        match k.code {
            KeyCode::Left|KeyCode::Right|KeyCode::Up|KeyCode::Down|KeyCode::Home|KeyCode::End => self.move_key(k.code,sh,ct),
            KeyCode::PageUp|KeyCode::PageDown=>{let(_,rows)=terminal::size().unwrap_or((80,24));let count=rows.saturating_sub(3).max(1) as usize;for _ in 0..count{self.vertical(if k.code==KeyCode::PageUp{-1}else{1},sh,count);}},
            KeyCode::Backspace if ct=>{self.help=true;self.set_status("[Ayuda abierta: cualquier tecla cierra]")},
            KeyCode::Enter if ct=>{self.quit_armed=false;self.enter(true)},
            KeyCode::Backspace=>{self.quit_armed=false;self.backspace()},
            KeyCode::Delete=>{self.quit_armed=false;self.delete()},
            KeyCode::Enter=>{self.quit_armed=false;self.enter(false)},
            KeyCode::Tab=>{self.quit_armed=false;self.indent(false)},
            KeyCode::BackTab=>{self.quit_armed=false;self.indent(true)},
            KeyCode::F(1)=>{self.help=true;self.set_status("[Ayuda abierta: cualquier tecla cierra]")},KeyCode::F(3)=>self.find_next(),
            KeyCode::Char(c) if ct=>{
                let cmd=c.to_ascii_lowercase();
                if matches!(cmd,'x'|'v'|'d'|'z'|'y'|'k'|'w'|'j'){self.quit_armed=false;}
                match cmd {'s'=>self.save(),'q'=>self.quit(),'a'=>self.select_all(),'c'=>self.copy(false),'x'=>self.copy(true),'v'=>self.paste(),'d'=>self.duplicate(),'z'=>self.undo_redo(false),'y'=>self.undo_redo(true),'k'=>self.line_delete(),'w'=>self.backword(),'n'=>{self.show_nums=!self.show_nums;self.set_status(if self.show_nums{"[Numeracion activada]"}else{"[Numeracion oculta]"})},'f'=>self.open_prompt(Prompt::Search),'g'=>self.open_prompt(Prompt::Goto),'j'=>self.enter(true),'h'=>{self.help=true;self.set_status("[Ayuda abierta: cualquier tecla cierra]")},_=>{}}
            },
            KeyCode::Char(c) if !ct=>{
                self.quit_armed=false;
                let had_selection=self.has_selection();
                self.choose_group(1,had_selection || c==' ');
                let mut b=[0;4]; self.insert(c.encode_utf8(&mut b).as_bytes()); self.end_group();
            },KeyCode::Esc=>self.clear_sel(),_=>{}
        }
    }
    fn prompt_key(&mut self,k:KeyEvent){match k.code{KeyCode::Esc=>{self.prompt=None;self.set_status("")},KeyCode::Enter=>{
        if self.prompt_data.is_empty(){self.prompt=None;return}
        if self.prompt==Some(Prompt::Search){self.search=self.prompt_data.clone();self.prompt=None;self.find_next()}else{self.goto_line()}
    },KeyCode::Backspace=>{if let Some(i)=self.prompt_data.iter().rposition(|b|b&0xc0!=0x80){self.prompt_data.truncate(i)}},KeyCode::Char('u') if k.modifiers.contains(KeyModifiers::CONTROL)=>self.prompt_data.clear(),KeyCode::Char(c) if !k.modifiers.contains(KeyModifiers::CONTROL)=>{let mut b=[0;4];let s=c.encode_utf8(&mut b).as_bytes();if self.prompt_data.len()+s.len()<=PROMPT_MAX&&(self.prompt!=Some(Prompt::Goto)||s.iter().all(|b|b.is_ascii_digit())){self.prompt_data.extend(s)}},_=>{}}}
    fn render_line(&self,out:&mut impl Write,row:usize,index:usize,start:usize,end:usize,
                   digits:usize,tw:usize,sel_lo:usize,sel_hi:usize)->io::Result<()> {
        queue!(out,MoveTo(0,row as u16),Clear(ClearType::CurrentLine))?;
        if self.show_nums {
            queue!(out,SetForegroundColor(Color::AnsiValue(244)),
                Print(format!("{:>width$} | ",index+1,width=digits)),ResetColor)?;
        }
        let mut p=start; let mut visual=0usize;
        while p<end {
            let n=utf_len(&self.buf,p); let byte=self.buf[p];
            let width=if byte==b'\t' {4-visual%4} else if byte&0xC0==0x80 {0} else {1};
            let selected=self.has_selection() && p>=sel_lo && p<sel_hi;
            if width>0 {
                for cell in visual..visual+width {
                    if cell<self.col_scroll || cell>=self.col_scroll+tw { continue; }
                    if selected { queue!(out,SetForegroundColor(Color::Black),SetBackgroundColor(Color::White))?; }
                    if byte==b'\t' { queue!(out,Print(" "))?; }
                    else if byte<32 || byte==127 { queue!(out,Print("."))?; }
                    else { out.write_all(&self.buf[p..p+n])?; }
                    if selected { queue!(out,ResetColor)?; }
                }
            }
            visual+=width; p+=n;
        }
        // El ASM dibuja una celda invertida para LF cuando ese byte está seleccionado.
        if end<self.buf.len() && self.buf[end]==b'\n' && self.has_selection()
            && end>=sel_lo && end<sel_hi && visual>=self.col_scroll && visual<self.col_scroll+tw {
            queue!(out,SetForegroundColor(Color::Black),SetBackgroundColor(Color::White),Print(" "),ResetColor)?;
        }
        queue!(out,ResetColor,Clear(ClearType::UntilNewLine))?;
        Ok(())
    }
    fn render(&mut self,out:&mut impl Write)->io::Result<()> {
        let (cols,rows)=terminal::size().unwrap_or((80,24));
        let cols=cols.max(20) as usize; let rows=rows.max(4) as usize; let rows_vis=rows-2;
        let starts=self.line_starts(); let total=starts.len(); let (line,col)=self.metrics_at(self.pos);
        let digits=if self.show_nums{3usize.max(total.to_string().len())}else{0};
        let gutter=if self.show_nums{digits+3}else{0}; let tw=cols.saturating_sub(gutter).max(1);
        if line<self.row_scroll{self.row_scroll=line}
        if line>=self.row_scroll+rows_vis{self.row_scroll=line-rows_vis+1}
        if col<self.col_scroll{self.col_scroll=col}
        if col>=self.col_scroll+tw{self.col_scroll=col-tw+1}
        queue!(out,Hide,SetAttribute(Attribute::Reset),MoveTo(0,0),SetBackgroundColor(Color::Red),SetForegroundColor(Color::White),SetAttribute(Attribute::Bold))?;
        let name=self.path.to_string_lossy();
        let head=format!(" EDITE | {}{}  |  Linea {}/{}  |  Col {}",name,if self.dirty{" [Modificado]"}else{""},line+1,total,col+1);
        queue!(out,Print(fit(&head,cols)),ResetColor,SetAttribute(Attribute::Reset))?;
        let (lo,hi)=self.bounds();
        for r in 0..rows_vis {
            let index=self.row_scroll+r;
            if index>=total {
                queue!(out,MoveTo(0,(r+1)as u16),Clear(ClearType::CurrentLine),SetForegroundColor(Color::DarkGrey),Print("~"),ResetColor,Clear(ClearType::UntilNewLine))?;
                continue;
            }
            let start=starts[index];
            let end=self.buf[start..].iter().position(|&b|b==b'\n').map_or(self.buf.len(),|i|start+i);
            self.render_line(out,r+1,index,start,end,digits,tw,lo,hi)?;
        }
        queue!(out,MoveTo(0,(rows-1)as u16))?;
        if let Some(prompt)=self.prompt {
            queue!(out,SetBackgroundColor(Color::Cyan),SetForegroundColor(Color::Black))?;
            let label=if prompt==Prompt::Search{" Buscar: "}else{" Ir a linea: "};
            let content=format!("{}{}",label,String::from_utf8_lossy(&self.prompt_data));
            queue!(out,Print(fit(&content,cols)),ResetColor)?;
            let x=(label.len()+visual_col(&self.prompt_data)).min(cols-1) as u16;
            queue!(out,MoveTo(x,(rows-1)as u16),Show)?;
        } else {
            queue!(out,SetBackgroundColor(if self.dirty{Color::Yellow}else{Color::Green}),SetForegroundColor(Color::Black))?;
            let msg=if self.status.is_empty(){SHORTCUTS}else{&self.status};
            queue!(out,Print(fit(msg,cols)),ResetColor)?;
            let x=(gutter+col.saturating_sub(self.col_scroll)).min(cols-1) as u16;
            let y=(line.saturating_sub(self.row_scroll)+1).min(rows-2) as u16;
            queue!(out,MoveTo(x,y),Show)?;
        }
        if self.help { self.render_help(out,cols,rows)?; }
        out.flush()
    }
    fn render_help(&self,out:&mut impl Write,cols:usize,rows:usize)->io::Result<()> {
        let w=64.min(cols).max(6);
        let h=(HELP.len()+2).min(rows.saturating_sub(2)).max(3);
        let x=(cols-w)/2; let y=(rows-h)/2; let inner=w.saturating_sub(4);
        for r in 0..h {
            queue!(out,MoveTo(x as u16,(y+r)as u16),SetBackgroundColor(Color::Blue),SetForegroundColor(Color::White),SetAttribute(Attribute::Bold))?;
            let s=if r==0||r==h-1 {
                format!("+{}+","-".repeat(w.saturating_sub(2)))
            } else {
                format!("| {} |",fit(HELP.get(r-1).copied().unwrap_or(""),inner))
            };
            queue!(out,Print(fit(&s,w)))?;
        }
        queue!(out,ResetColor,SetAttribute(Attribute::Reset),Hide)?; Ok(())
    }
    fn run(&mut self)->io::Result<()> {
        if !atty(){return Err(io::Error::new(io::ErrorKind::Other,"Error: se requiere una terminal interactiva (TTY)."))}
        terminal::enable_raw_mode()?;
        let guard=TerminalGuard;
        let mut out=io::stdout();
        execute!(out,EnterAlternateScreen,EnableBracketedPaste,Clear(ClearType::All),MoveTo(0,0))?;
        let _=write!(out,"\x1b[?7l"); let _=out.flush();
        let result=(||->io::Result<()>{while self.running{
            // Drena eventos ya disponibles antes de dibujar para evitar parpadeo
            // durante ráfagas de teclado o pegado.
            if event::poll(Duration::from_millis(0))? {
                let e=event::read()?;
                match e {
                    Event::Key(k) if matches!(k.kind,KeyEventKind::Press|KeyEventKind::Repeat)=>self.key(k),
                    Event::Paste(s)=>{
                        self.prev_kind=0; self.edit_kind=0;
                        let d=filter_paste(&s);
                        self.begin_group(); self.insert(&d); self.end_group(); self.set_status("[Pegado]");
                    }, _=>{}
                }
                continue;
            }
            self.render(&mut out)?;
            if event::poll(Duration::from_millis(100))? {
                let e=event::read()?;
                match e {
                    Event::Key(k) if matches!(k.kind,KeyEventKind::Press|KeyEventKind::Repeat)=>self.key(k),
                    Event::Paste(s)=>{
                        self.prev_kind=0; self.edit_kind=0;
                        let d=filter_paste(&s);
                        self.begin_group(); self.insert(&d); self.end_group(); self.set_status("[Pegado]");
                    }, _=>{}
                }
            }
        }Ok(())})();
        drop(guard);
        result
    }
}

fn utf_len(b:&[u8],p:usize)->usize{
    if p>=b.len() || b[p]<0xC0 { return 1; }
    // Réplica literal de char_len_at del ASM: parte de un byte y cuenta
    // continuaciones consecutivas, hasta cuatro, sin validar Unicode.
    let mut n=1;
    while n<4 && p+n<b.len() && b[p+n]&0xC0==0x80 { n+=1; }
    n
}
fn prev_utf(b:&[u8],p:usize)->usize{if p==0{return 0}let mut i=p-1;while i>0&&b[i]&0xc0==0x80{i-=1}i}
fn visual_col(b:&[u8])->usize{
    let mut col=0; let mut p=0;
    while p<b.len(){
        let byte=b[p];
        if byte==b'\t' { col=(col|3)+1; }
        else if byte&0xC0!=0x80 { col+=1; }
        p+=1;
    }
    col
}
fn pos_at_vcol(buf:&[u8],start:usize,goal:usize)->usize{
    let mut p=start.min(buf.len()); let mut col=0;
    while p<buf.len() && buf[p]!=b'\n' && col<goal {
        let byte=buf[p];
        if byte==b'\t' { col=(col|3)+1; }
        else if byte&0xC0!=0x80 { col+=1; }
        p+=utf_len(buf,p);
    }
    p
}
fn class(b:u8)->u8{if matches!(b,b' '|b'\t'|b'\n'|b'\r'){0}else if b==b'_'||b>=128||b.is_ascii_alphanumeric(){1}else{2}}
fn fit(s:&str,w:usize)->String{let mut x=s.chars().take(w).collect::<String>();let n=x.chars().count();if n<w{x.push_str(&" ".repeat(w-n))}x}
fn filter_paste(s:&str)->Vec<u8>{
    let normalized=s.replace("\r\n","\n").replace('\r',"\n");
    let mut data=normalized.into_bytes();
    data.retain(|b|*b==9||*b==10||(*b>=32&&*b!=127));
    if data.len()>PASTE_CAP { data.truncate(PASTE_CAP); }
    data
}
fn base64(b:&[u8])->String{const T:&[u8]=b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";let mut o=String::new();for c in b.chunks(3){let a=c[0] as usize;let bb=*c.get(1).unwrap_or(&0) as usize;let cc=*c.get(2).unwrap_or(&0) as usize;let v=(a<<16)|(bb<<8)|cc;o.push(T[(v>>18)&63]as char);o.push(T[(v>>12)&63]as char);o.push(if c.len()>1{T[(v>>6)&63]as char}else{'='});o.push(if c.len()>2{T[v&63]as char}else{'='});}o}
#[cfg(unix)]
fn open_for_save(path:&Path)->io::Result<File>{
    use std::os::unix::fs::OpenOptionsExt;
    std::fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o644).open(path)
}
#[cfg(not(unix))]
fn open_for_save(path:&Path)->io::Result<File>{
    std::fs::OpenOptions::new().write(true).create(true).truncate(true).open(path)
}
#[cfg(unix)]
fn close_saved_file(file:File)->io::Result<()> {
    use std::os::fd::IntoRawFd;
    let fd=file.into_raw_fd();
    let result=unsafe { libc::close(fd) };
    if result==0 { Ok(()) } else { Err(io::Error::last_os_error()) }
}
#[cfg(not(unix))]
fn close_saved_file(file:File)->io::Result<()> { drop(file); Ok(()) }
struct TerminalGuard;
impl Drop for TerminalGuard {
    fn drop(&mut self) {
        let mut out=io::stdout();
        let _=write!(out,"\x1b[?7h");
        let _=execute!(out,ResetColor,Show,DisableBracketedPaste,LeaveAlternateScreen);
        let _=terminal::disable_raw_mode();
    }
}
fn atty()->bool{use std::io::IsTerminal;io::stdin().is_terminal()&&io::stdout().is_terminal()}
fn main(){let mut args=env::args_os();let _=args.next();let Some(p)=args.next()else{eprintln!("Uso: edite <archivo>");std::process::exit(1)};let mut e=Editor::new(Path::new(&p).to_path_buf());if let Err(err)=e.run(){eprintln!("{}",err);std::process::exit(1)}}

#[cfg(test)] mod tests {
    use super::*;
    fn editor_with(bytes:&[u8])->Editor {
        let mut e=Editor::new(PathBuf::from("/nonexistent/edite-test-file"));
        e.buf=bytes.to_vec(); e.status.clear(); e
    }
    #[test] fn utf8_positions_are_byte_based(){let b="año".as_bytes();assert_eq!(utf_len(b,1),2);assert_eq!(prev_utf(b,3),1);}
    #[test] fn utf8_length_matches_asm_even_for_noncanonical_bytes(){
        assert_eq!(utf_len(&[0xC0,0x80],0),2);
        assert_eq!(utf_len(&[0xF5,0x80,0x80,0x80,0x80],0),4);
        assert_eq!(utf_len(&[0x80,0x80],0),1);
    }
    #[test] fn tab_columns(){assert_eq!(visual_col(b"a\tX"),5);}
    #[test] fn visual_columns_ignore_utf8_continuation_bytes(){
        assert_eq!(visual_col("ñx".as_bytes()),2);
        assert_eq!(visual_col(&[0x80,0x80,b'x']),1);
    }
    #[test] fn vertical_target_matches_asm_tab_and_utf8_rules(){
        let b=b"a\tX\n\xc3\xb1\tZ";
        assert_eq!(pos_at_vcol(b,4,1),6);
        assert_eq!(pos_at_vcol(b,4,2),7);
    }
    #[test] fn base64_known(){assert_eq!(base64(b"abc"),"YWJj");}
    #[test] fn byte_class(){assert_eq!(class(b'_'),1);assert_eq!(class(b'!'),2);assert_eq!(class(b' '),0);}
    #[test] fn mark_mode_survives_unshifted_motion(){
        let mut e=editor_with(b"abcd"); e.pos=1; e.anchor=1; e.selected=true; e.mark=true;
        e.move_to(3,false); assert!(e.mark); assert!(e.selected); assert_eq!(e.bounds(),(1,3));
    }
    #[test] fn shift_selection_collapses_when_returning_to_anchor(){
        let mut e=editor_with(b"abcd"); e.pos=1; e.anchor=1; e.selected=true;
        e.move_to(1,true); assert!(!e.selected);
    }
    #[test] fn enter_inserts_newline_and_indent_as_one_edit(){
        let mut e=editor_with(b"    abc"); e.pos=7; e.enter(false);
        assert_eq!(e.buf,b"    abc\n    "); assert_eq!(e.pos,e.buf.len());
        assert_eq!(e.undo.len(),1); assert_eq!(e.undo[0].ops.len(),1);
    }
    #[test] fn replacement_undo_redo_restores_exact_bytes(){
        let mut e=editor_with(b"abcdef"); e.pos=4; e.anchor=1; e.selected=true;
        e.insert(b"XY"); assert_eq!(e.buf,b"aXYef");
        e.undo_redo(false); assert_eq!(e.buf,b"abcdef");
        e.undo_redo(true); assert_eq!(e.buf,b"aXYef");
    }
    #[test] fn grouped_edits_undo_as_one_action(){
        let mut e=editor_with(b"abc"); e.begin_group();
        e.replace(1,1,b"X"); e.replace(2,2,b"Y"); e.end_group();
        assert_eq!(e.buf,b"aXYbc"); assert_eq!(e.undo.len(),1);
        e.undo_redo(false); assert_eq!(e.buf,b"abc");
    }
    #[test] fn selected_tab_includes_line_start_before_selection_anchor(){
        let mut e=editor_with(b"abc\ndef"); e.anchor=1; e.pos=6; e.selected=true;
        e.indent(false);
        assert_eq!(e.buf,b"    abc\n    def");
        assert!(e.selected);
    }
    #[test] fn selected_tab_preserves_alt_mark_mode(){
        let mut e=editor_with(b"abc\ndef"); e.anchor=1; e.pos=6; e.selected=true; e.mark=true;
        e.indent(false); assert!(e.mark); assert!(e.selected);
    }
    #[test] fn single_shift_tab_keeps_cursor_column_relative_to_removed_indent(){
        let mut e=editor_with(b"    abc"); e.pos=6; e.indent(true);
        assert_eq!(e.buf,b"abc"); assert_eq!(e.pos,2);
    }
    #[test] fn single_tab_in_mark_mode_keeps_anchor(){
        let mut e=editor_with(b"abc"); e.pos=1; e.anchor=1; e.selected=true; e.mark=true;
        e.indent(false); assert_eq!(e.buf,b"a   bc");
        assert_eq!(e.anchor,1); assert!(e.mark); assert!(e.selected);
    }
    #[test] fn duplicate_keeps_newline_on_terminated_line(){
        let mut e=editor_with(b"abc\nnext"); e.pos=1; e.duplicate();
        assert_eq!(e.buf,b"abc\nabc\nnext");
    }
    #[test] fn duplicate_adds_separator_for_final_unterminated_line(){
        let mut e=editor_with(b"abc"); e.pos=1; e.duplicate();
        assert_eq!(e.buf,b"abc\nabc");
    }
    #[test] fn duplicate_empty_final_line_inserts_newline(){
        let mut e=editor_with(b""); e.duplicate(); assert_eq!(e.buf,b"\n");
    }
    #[test] fn delete_last_unterminated_line_also_removes_previous_lf(){
        let mut e=editor_with(b"one\ntwo"); e.pos=5; e.line_delete(); assert_eq!(e.buf,b"one");
    }
    #[test] fn delete_empty_final_line_does_not_remove_previous_lf(){
        let mut e=editor_with(b"one\n"); e.pos=4; e.line_delete(); assert_eq!(e.buf,b"one\n");
    }
    #[test] fn move_final_unterminated_line_up_keeps_no_final_lf(){
        let mut e=editor_with(b"first\nsecond"); e.pos=8; e.move_line(-1);
        assert_eq!(e.buf,b"second\nfirst");
    }
    #[test] fn move_line_down_preserves_unterminated_final_line(){
        let mut e=editor_with(b"first\nsecond"); e.pos=2; e.move_line(1);
        assert_eq!(e.buf,b"second\nfirst");
    }
    #[test] fn bracketed_paste_filters_and_normalizes(){
        assert_eq!(filter_paste("a\r\nb\rc\t\x01"),b"a\nb\nc\t");
    }
}

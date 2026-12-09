# EDITE — Rust

Reimplementación en Rust del editor de terminal EDITE, tomando `edite.asm` como referencia funcional principal.

## Archivos

- `EDITE.rs`: código fuente completo del programa en un único archivo.
- `Cargo.toml`: manifiesto de Cargo y dependencia Crossterm.
- `EDITE_RUST_AUDITORIA.md`: trazabilidad, estado real y trabajo pendiente.

## Compilar

Se necesita Rust/Cargo instalado:

```bash
cargo check
cargo test
cargo build --release
```

Ejecutar:

```bash
./target/release/edite archivo.txt
```

No pasar un archivo produce el mensaje de uso y termina con error. Si el archivo no existe, EDITE inicia un documento nuevo.

## Fuente única

Toda la implementación está en `EDITE.rs`; no se divide el programa en módulos `.rs` adicionales. `Cargo.toml` es el único archivo de configuración necesario para Cargo. En Unix se usa `libc` para comprobar el resultado del cierre del archivo guardado.

## Estado

Esta versión es una revisión parcial del prototipo, no una versión declarada equivalente al ASM. Consulta `EDITE_RUST_AUDITORIA.md` antes de distribuirla. En el entorno donde se preparó este archivo no había toolchain Rust, por lo que no se pudo ejecutar `cargo check` ni `cargo test`.

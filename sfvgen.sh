#!/usr/bin/env bash
# Genera archivos <nombre_directorio>.sfv con "nombre_de_archivo.extension CRC32SUM"
# - Si se pasa un directorio padre con subdirectorios, crea el .sfv en cada subdirectorio inmediato.
# - Si se pasa un directorio que contiene solo archivos (sin subdirs), crea el .sfv en ese mismo directorio.
set -euo pipefail

PARENT_DIR="${1:-.}"

if [ ! -d "$PARENT_DIR" ]; then
  echo "Error: '$PARENT_DIR' no es un directorio válido." >&2
  exit 2
fi

# Calcula CRC32 en mayúsculas 8 dígitos; usa crc32, python3 o perl según disponibilidad.
crc32_of_file() {
  local file="$1"
  if command -v crc32 >/dev/null 2>&1; then
    crc32 "$file" | awk '{print toupper($0)}'
    return
  fi
  if command -v python3 >/dev/null 2>&1; then
    python3 - <<PYEOF
import sys,zlib
with open("$file","rb") as f:
    crc = zlib.crc32(f.read()) & 0xffffffff
print("{:08X}".format(crc))
PYEOF
    return
  fi
  if command -v perl >/dev/null 2>&1; then
    perl -MCrypt::CRC::CRC32=crc32 -e 'open(F,"<","'"$file"'") or die $!; binmode(F); local $/; $_=<F>; printf "%08X\n", crc32($_);'
    return
  fi
  echo "ERROR_NO_CRC_TOOL" >&2
  return 1
}

# Procesa un directorio: crea DIR/DIR.sfv con archivos regulares en ese directorio (no recursivo)
process_dir() {
  local dir="$1"
  local base="$(basename "$dir")"
  local sfv_file="$dir/00_$base.sfv"
  : > "$sfv_file"
  local found=0
  while IFS= read -r -d '' f; do
    found=1
    local filename="$(basename "$f")"
    # omitir el .sfv que estamos creando
    if [ "$filename" = "00_$base.sfv" ]; then
      continue
    fi
    local crc
    crc="$(crc32_of_file "$f")" || { echo "Fallo al calcular CRC32 de '$f'" >&2; exit 3; }
    printf "%s %s\n" "$filename" "$crc" >> "$sfv_file"
  done < <(find "$dir" -maxdepth 1 -type f -print0 | sort -z)
  # Si no había archivos (solo quedó vacío), eliminar el .sfv creado
  if [ "$found" -eq 0 ]; then
    rm -f "$sfv_file"
  else
    echo "Generado: $sfv_file"
  fi
}

# Buscar subdirectorios directos
mapfile -d '' subdirs < <(find "$PARENT_DIR" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)

if [ "${#subdirs[@]}" -gt 0 ]; then
  # Hay subdirectorios: procesarlos uno por uno
  for d in "${subdirs[@]}"; do
    process_dir "$d"
  done
else
  # No hay subdirectorios: procesar el directorio pasado
  process_dir "$PARENT_DIR"
fi

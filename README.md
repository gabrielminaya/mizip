# MiZip

Descompresor para macOS sin publicidad, alternativa a The Unarchiver. Doble clic en el archivo, se descomprime al lado y la app se cierra sola.

## Funciones

- RAR (RAR4, RAR5, con contraseña y en partes), ZIP, 7Z, TAR, GZ, BZ2, XZ, ZST, CAB, LZH y otros.
- Si dentro hay un solo elemento, sale tal cual; si hay varios, van en una carpeta con el nombre del archivo.
- Nunca sobrescribe: usa «Nombre 2», «Nombre 3»… El archivo original no se toca.
- Archivos en partes: se puede abrir cualquier parte.
- La ventana de progreso solo aparece si tarda más de medio segundo.
- Al abrir MiZip sin archivos sale una ventana para arrastrar y para elegir qué formatos abre.

## Compilar, instalar y probar

```sh
./build.sh
tests/run.sh
```

## Cómo funciona

- El motor es `vendor/7zz`, el binario oficial de 7-Zip 26.06 (arm64, 7-zip.org), incluido dentro de la app. No usar el de Homebrew: su licencia excluye el código unRAR.
- Los TAR van por `bsdtar`, del sistema.
- Se extrae en una carpeta oculta `.MiZip-…` junto al destino y se renombra al terminar. Si falla o se cancela, se borra.
- La contraseña va por stdin, no como argumento.
- Los archivos extraídos heredan la marca de cuarentena del original, para que Gatekeeper los siga revisando.
- `Info.plist` se genera con `python3 tools/make_plist.py`.

## Requisitos

- macOS 14 o posterior (Apple Silicon)

## Licencia

El código de MiZip es MIT, ver [LICENSE](LICENSE). El binario `vendor/7zz` es de 7-Zip y tiene su propia licencia (LGPL, BSD y restricción unRAR), ver [vendor/License.txt](vendor/License.txt).

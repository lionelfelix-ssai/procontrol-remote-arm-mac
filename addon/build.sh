#!/bin/sh
# Rebuilds winusb.dll. Needs LLVM (clang, llvm-dlltool) and lld-link; set the paths if they are not on PATH.
set -e
cd "$(dirname "$0")"
: "${CLANG:=clang}" "${DLLTOOL:=llvm-dlltool}" "${LLD_LINK:=lld-link}"
"$DLLTOOL" -m i386 -k -d kernel32.def -l kernel32.lib
"$CLANG" --target=i686-pc-windows-msvc -Os -ffreestanding -fno-stack-protector -Wno-incompatible-pointer-types -c winusb.c -o winusb.obj
"$LLD_LINK" /dll /machine:x86 /nodefaultlib /entry:DllMain /def:winusb.def /out:winusb.dll /Brepro winusb.obj kernel32.lib
rm -f winusb.obj kernel32.lib winusb.lib

#!/bin/sh
# Opt-in, one-time AdaWebPack 24 install into ~/toolchains/adawebpack-24
# (D-016, recipe from ada-bot-brain PRACTICES.md). Downloads ~150 MB.
# Run only after Robert agrees. Needs once (with agreement):
#   sudo apt install rpm2cpio cpio lld libedit2
set -e
A=${ADAWEBPACK:-$HOME/toolchains/adawebpack-24}
if [ -x "$A/usr/bin/llvm-gcc" ]; then
  echo "AdaWebPack already present at $A"
  exit 0
fi
printf 'Download AdaWebPack 24 (~150 MB) into %s? [y/N] ' "$A"
read -r ANSWER
[ "$ANSWER" = y ] || [ "$ANSWER" = Y ] || { echo "Nothing downloaded."; exit 1; }
mkdir -p "$A/lib" && cd "$A"
F=https://archives.fedoraproject.org/pub/archive/fedora/linux/releases/40/Everything/x86_64/os/Packages
for U in https://github.com/godunko/adawebpack/releases/download/24.0.0/adawebpack-24.0.0-git.fc40.x86_64.rpm \
         $F/l/llvm16-libs-16.0.6-7.fc40.x86_64.rpm $F/c/clang16-libs-16.0.6-5.fc40.x86_64.rpm; do
  curl -sSL "$U" | rpm2cpio | cpio -idm --quiet
done
cp usr/lib64/llvm16/lib/libLLVM-16.so usr/lib64/llvm16/lib/libclang-cpp.so.16 lib/
[ -e /usr/lib/x86_64-linux-gnu/libedit.so.0 ] || ln -sf /usr/lib/x86_64-linux-gnu/libedit.so.2 lib/libedit.so.0
# llvm-gcc needs the GNAT 14 runtime library
ldconfig -p | grep -q libgnat-14.so || { alr -n install --prefix="$PWD/gnat14" gnat_native=14.2.1 &&
  cp "$(find gnat14 -name libgnat-14.so | head -1)" lib/; }
rm -rf usr/lib64 gnat14
echo "AdaWebPack installed at $A"

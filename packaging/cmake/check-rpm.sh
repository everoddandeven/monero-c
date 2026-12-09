#!/usr/bin/env bash
# Installs the .rpm of the library on the system that this runs on (Fedora, AlmaLinux and the like), as a user of that system does, and uses it: a
# program finds the library with CMake and with pkg-config, and prints its ABI version, which is compared with the header. Then it checks the files
# of the package with rpm -V and removes the package, which leaves nothing of it.
#
# It installs the compiler and CMake with dnf and removes the package, so run it as root on a system that can be changed, such as a container.
#
# usage: check-rpm.sh <rpm>
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: $0 <rpm>" >&2
  exit 2
fi
package=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")

here=$(cd "$(dirname "$0")" && pwd)
root=$here/../..
abi=$(awk '/#define MONERO_C_ABI_VERSION_(MAJOR|MINOR|PATCH)/ {printf "%s%s", sep, $3; sep="."}' "$root/src/utils/monero_c_utils.h")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0
fail() { echo "FAIL  $*"; failures=$((failures + 1)); }

dnf -y install gcc cmake make pkgconf-pkg-config
# dnf resolves what the package requires from the system, which is how a user gets libusb. The images of Fedora ask dnf not to install documentation
# (tsflags=nodocs), and a system does
dnf -y --setopt=tsflags= install "$package"
rpm -qi monero-c
rpm -ql monero-c | grep -v '/include/\|/licenses/'
rpm -q --requires monero-c | grep -v '(GLIBC\|(GLIBCXX\|(CXXABI\|(GCC_'
rpm -q libusb1 || fail "the package did not bring libusb"

# 64-bit libraries are in lib64 on these systems, which the linker finds without a path
for file in /usr/lib64/libmonero_c.so /usr/lib64/pkgconfig/monero_c.pc /usr/lib64/cmake/monero_c/monero_cConfig.cmake /usr/include/monero_c/monero_c.h \
  /usr/share/doc/monero_c/LICENSE /usr/share/doc/monero_c/THIRD-PARTY-NOTICES.md; do
  [ -e "$file" ] || fail "no $file"
done
# not grep -q: it ends the pipe early, which pipefail counts as a failure of ldconfig
ldconfig -p | grep 'libmonero_c\.so' > /dev/null || fail "libmonero_c.so is not in the cache of the linker"

# only the version of the ABI is read, so the check says that the library loads with what it needs and that the install paths are the right ones
cmake -S "$here/test" -B "$work/cmake" > /dev/null
cmake --build "$work/cmake" > /dev/null
"$work/cmake/consumer" "$abi" || fail "the program found with find_package() does not report the ABI version $abi"
# shellcheck disable=SC2046
cc "$here/test/main.c" $(pkg-config --cflags --libs monero_c) -o "$work/consumer-pc"
"$work/consumer-pc" "$abi" || fail "the program found with pkg-config does not report the ABI version $abi"

rpm -V monero-c || fail "rpm -V says that a file of the package is not as it was installed"

dnf -y remove monero-c
if rpm -q monero-c > /dev/null; then fail "the package is still installed"; fi
for file in /usr/lib64/libmonero_c.so /usr/lib64/pkgconfig/monero_c.pc /usr/lib64/cmake/monero_c /usr/include/monero_c /usr/share/doc/monero_c; do
  [ ! -e "$file" ] || fail "$file is still there after the removal"
done

if [ "$failures" -ne 0 ]; then
  echo "$failures check(s) failed"
  exit 1
fi
system=$(grep '^PRETTY_NAME=' /etc/os-release | cut -d '=' -f 2- | tr -d '"')
echo "ok    $(basename "$package") installs, works and is removed on $system"

#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

suite=${1:?Debian suite required}
arch=${2:?Debian architecture required}
directory=$(realpath "${3:?artifact directory required}")
. /etc/os-release
test "$ID" = debian
test "$VERSION_CODENAME" = "$suite"
test "$(dpkg --print-architecture)" = "$arch"

shopt -s nullglob
packages=("$directory"/kplex_*_"$arch".deb)
test "${#packages[@]}" -eq 1
runtime=${packages[0]}
test "$(dpkg-deb -f "$runtime" Package)" = kplex
test "$(dpkg-deb -f "$runtime" Architecture)" = "$arch"
version=$(dpkg-deb -f "$runtime" Version)

apt-get update
apt-get install -y --no-install-recommends "$runtime"
test "$(dpkg-query -W -f='${Version}' kplex)" = "$version"
test "$(kplex -V)" = "${version%%+*}"
test -x /etc/init.d/kplex
test -s /etc/kplex.conf
test -s /usr/share/kplex/kplex.service
test -s /usr/share/man/man1/kplex.1.gz

# Keep stdin open until an actual NMEA sentence has reached stdout.
timeout 30 bash -euo pipefail -c '
    sentence="\$GPGLL,4916.45,N,12311.12,W,225444,A,*1D"
    coproc STREAM { exec kplex -f- file:direction=in file:direction=out; }
    pid=$STREAM_PID
    input=${STREAM[1]}
    printf "%s\r\n" "$sentence" >&"$input"
    IFS= read -r -t 15 received <&"${STREAM[0]}"
    test "$received" = "$sentence"
    exec {input}>&-
    wait "$pid"
'

if [[ "$arch" = amd64 ]]; then
    source_package="$directory/kplex-src_${version}_all.deb"
    apt-get install -y --no-install-recommends dpkg-dev "$source_package"
    test "$(dpkg-query -W -f='${Architecture} ${Version}' kplex-src)" = "all $version"
    source_dir=/usr/src/kplex
    cmp "$source_dir/kplex_$version.dsc" "$directory/kplex_$version.dsc"
    cmp "$source_dir/kplex_$version.tar.xz" "$directory/kplex_$version.tar.xz"
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    dpkg-source --require-strong-checksums -x "$source_dir/kplex_$version.dsc" "$work/kplex"
    test -s "$work/kplex/kplex.c"
    test "$(dpkg-parsechangelog -l "$work/kplex/debian/changelog" -S Version)" = "$version"
fi

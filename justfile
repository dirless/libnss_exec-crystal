# libnss_exec-crystal - developer task runner
# `just` with no arguments lists all recipes.

PREFIX  := env_var_or_default('PREFIX', '/usr')
DESTDIR := env_var_or_default('DESTDIR', '')
LIBDIR  := env_var_or_default('LIBDIR', '')

default:
    @just --list

deps:
    shards install

build:
    #!/usr/bin/env bash
    set -euo pipefail
    crystal build --release --no-debug \
        --link-flags "-shared -Wl,-soname,libnss_exec.so.2" \
        -o libnss_exec.so.2 \
        src/libnss_exec.cr

symbols: build
    #!/usr/bin/env bash
    set -euo pipefail
    echo "==> Exported NSS symbols:"
    nm -D libnss_exec.so.2 | grep ' T _nss_exec' | sort
    count=$(nm -D libnss_exec.so.2 | grep -c ' T _nss_exec')
    echo "==> $count symbols exported (expected: 15)"
    test "$count" -eq 15

install: build
    #!/usr/bin/env bash
    set -euo pipefail
    libdir="{{LIBDIR}}"
    if [ -z "$libdir" ]; then
        libdir="$(pkg-config --variable=libdir libc 2>/dev/null || echo '{{PREFIX}}/lib')"
    fi
    echo "==> Installing libnss_exec.so.2 to {{DESTDIR}}${libdir} ..."
    install -D -m 0755 libnss_exec.so.2 "{{DESTDIR}}${libdir}/libnss_exec.so.2"
    if [ -z "{{DESTDIR}}" ] && command -v ldconfig >/dev/null 2>&1; then
        echo "==> Running ldconfig ..."
        ldconfig
    fi
    echo ""
    echo "Installation complete. Next steps:"
    echo "  1. Create /sbin/nss_exec  (see examples/nss_exec.sh)"
    echo "  2. chmod +x /sbin/nss_exec"
    echo "  3. Add 'exec' to /etc/nsswitch.conf (AFTER files)"
    echo "  4. Test: getent passwd testuser"

uninstall:
    #!/usr/bin/env bash
    set -euo pipefail
    libdir="{{LIBDIR}}"
    if [ -z "$libdir" ]; then
        libdir="$(pkg-config --variable=libdir libc 2>/dev/null || echo '{{PREFIX}}/lib')"
    fi
    echo "==> Removing {{DESTDIR}}${libdir}/libnss_exec.so.2 ..."
    rm -f "{{DESTDIR}}${libdir}/libnss_exec.so.2"
    if [ -z "{{DESTDIR}}" ] && command -v ldconfig >/dev/null 2>&1; then
        ldconfig
    fi
    echo "==> Uninstalled. Remember to remove 'exec' from /etc/nsswitch.conf."

check:
    crystal tool format --check src/ spec/

format:
    crystal tool format src/ spec/

lint: deps
    #!/usr/bin/env bash
    set -euo pipefail
    if [ ! -x lib/ameba/bin/ameba ]; then
        echo "==> Building Ameba ..."
        crystal build lib/ameba/bin/ameba.cr -o lib/ameba/bin/ameba
    fi
    lib/ameba/bin/ameba

spec:
    crystal spec

hooks:
    git config core.hooksPath .githooks

clean:
    rm -f libnss_exec.so.2 *.o *.dwarf

distclean: clean
    rm -rf lib bin .shards

ci: deps build symbols spec lint check

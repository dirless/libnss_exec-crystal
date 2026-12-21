# libnss_exec-crystal

A glibc NSS module written in Crystal that delegates passwd, group, shadow, and initgroups lookups to an external script (`/sbin/nss_exec`, overridable via `NSS_EXEC_SCRIPT`). Crystal port of [tests-always-included/libnss_exec](https://github.com/tests-always-included/libnss_exec).

## Critical architecture note: no GC, no Crystal runtime

The module is a v3.0.0 no-GC rewrite using **only raw C library calls**. No Crystal GC, no stdlib, no hidden allocations. glibc loads NSS modules with `dlopen()`, so Crystal's runtime initializers (GC, fiber scheduler, signal handlers) never run; using stdlib triggers segfaults on the first allocation.

Everything lives in a single file, `src/libnss_exec.cr` (~790 lines), which:

- Parses colon-delimited NSS entries using `strtoul`/`strtol` and manual field splitting
- Writes all output into glibc's caller-provided buffer and requires zero heap allocations except `realloc` for `initgroups` group arrays
- Runs the helper via `fork`/`execve` (no shell, no injection risk) with close-on-exec pipe FDs
- Retries `waitpid` and pipe reads on `EINTR`
- Uses wrapping arithmetic (`&+`, `&-`) throughout to prevent overflow traps
- Reads up to `READ_BUF_SIZE` (4096 bytes) of helper output
- Resolves the helper path once from `NSS_EXEC_SCRIPT`, falling back to `/sbin/nss_exec`
- Exports 15 NSS entry points: set/end/get_r for passwd, group, and shadow (14) plus `_nss_exec_initgroups_dyn`

**Never add Crystal stdlib usage to `src/libnss_exec.cr`.**

## Language and stack

- Crystal `>= 1.20.0` per `shard.yml` (README/TEST_PLAN still say `>= 1.0.0`)
- Linux with glibc only; x86_64 and aarch64 release builds
- Builds `libnss_exec.so.2` with SONAME `libnss_exec.so.2`
- `shard.yml` version is `1.1.0`; `CHANGELOG.md` and `README.md` still label the rewrite v3.0.0
- Specs use the `weirdbricks/minitest.cr` fork (`v1.8.2-weirdbricks.1`) and run with `crystal spec`; they may use Crystal stdlib, unlike the module source

## Key files

| File | Purpose |
|------|---------|
| `src/libnss_exec.cr` | Entire module: all 15 NSS entry points and helpers |
| `justfile` | Developer tasks: build, install, symbols, format/check, deps/lint, spec, hooks, clean |
| `shard.yml` | Shard metadata, Ameba 1.7, and weirdbricks Minitest dev dependencies |
| `.githooks/pre-commit` | Secret scan, ameba, format check, and compiler warning gate |
| `spec/support/minitest_helper.cr` | Minitest setup and fake `nss_exec` dispatcher |
| `spec/*_spec.cr` | Full coverage of all 15 NSS entry points and parser edge cases |
| `examples/nss_exec.sh` | Minimal example helper script (supports `/sbin/nss_exec` protocol) |
| `test/generate_test_data.sh` | Generates random passwd/group/shadow flat files and helper script |
| `test/stress_test.sh` | Stress/integration test suite (script-only or full NSS) |
| `TEST_PLAN.md` | Installation and test walkthrough |
| `.github/workflows/release.yml` | Tag-triggered release builds for x86_64 and aarch64 |

## Build, check, and install

```sh
just build              # build libnss_exec.so.2
just symbols            # list exported _nss_exec symbols
just format             # crystal tool format
just check              # verify formatting of src/ and spec/
just deps               # shards install
just lint               # build ameba if needed and run it over the repo
just spec               # run the minitest suite
just hooks              # enable tracked pre-commit hook (core.hooksPath .githooks)
just ci                 # deps + build + symbols + spec + lint + check
sudo just install       # install to LIBDIR (auto-detected via libc pkg-config, fallback /usr/lib) and run ldconfig
sudo just uninstall
```

Enable the tracked hook once per clone with `just hooks`. On Crystal/shard changes it runs ameba, `crystal tool format --check src/ spec/`, and warning-as-error `crystal build --no-codegen` checks for the module and every spec file; every commit scans staged added lines for credential-shaped strings.

Install helper and enable NSS:

```sh
sudo cp examples/nss_exec.sh /sbin/nss_exec && sudo chmod 755 /sbin/nss_exec
# Add 'exec' after 'files' in passwd, group, and shadow lines of /etc/nsswitch.conf
getent passwd testuser
```

Use `NSS_EXEC_SCRIPT=/path/to/helper` to test without installing to `/sbin/nss_exec`. `just install` reads `PREFIX`, `LIBDIR`, and `DESTDIR` from the environment.

## Script interface

Helper receives a command and optional argument:

```
/sbin/nss_exec getpwnam <username>
/sbin/nss_exec getpwuid <uid>
/sbin/nss_exec getgrnam <groupname>
/sbin/nss_exec getgrgid <gid>
/sbin/nss_exec getspnam <username>
/sbin/nss_exec getpwent <index>     # 0-based enumeration
/sbin/nss_exec getgrent <index>
/sbin/nss_exec getspent <index>
/sbin/nss_exec setpwent | endpwent
/sbin/nss_exec setgrent | endgrent
/sbin/nss_exec setspent | endspent
/sbin/nss_exec initgroups <username> # space-separated GIDs, used by _nss_exec_initgroups_dyn
```

Exit codes: `0` = found, `1` = not found, `2` = try again, other = unavailable. On success, output is one line on stdout:

```
passwd: name:passwd:uid:gid:gecos:dir:shell
group:  name:passwd:gid:member1,member2,...
shadow: name:passwd:lastchg:min:max:warn:inact:expire:flag
```

Note: generated test helpers and `examples/nss_exec.sh` do not implement `initgroups`; unknown commands return non-zero, which `_nss_exec_initgroups_dyn` treats as no supplementary groups.

## Testing

```sh
# Minitest suite (no root needed; uses temporary fake nss_exec scripts)
crystal spec
# or: just spec

# Generate test data (defaults: 1000 users, 100 groups, 20 members, ./test_data)
./test/generate_test_data.sh -u 1000 -g 100 -m 20 -o ./test_data
# Add -i to install generated script to /sbin/nss_exec (requires root)

# Script-only stress test, no root needed
./test/stress_test.sh -d ./test_data -N

# Full NSS integration test (requires root, installed library and nsswitch.conf)
./test/stress_test.sh -d ./test_data -n 1000 -c 20
```

`spec/` covers all 15 exported NSS entry points, passwd/group/shadow parsing and overflow handling, helper exit-code mapping and argument passing, enumeration state, initgroups parsing/limits/array growth, and script-path caching. `test/stress_test.sh` options: `-d DATA_DIR`, `-n NUM_LOOKUPS`, `-c CONCURRENCY`, `-N` (skip NSS tests), `-h`. It covers sequential and concurrent passwd/group lookups, enumeration, not-found behavior, and set/get/end cycles. The test helper reads `NSS_EXEC_DATA_DIR` to override its flat-file data directory.

## Conventions

- Keep all NSS code in `src/libnss_exec.cr`; do not introduce Crystal runtime objects or stdlib calls
- Maintain C ABI signatures with `LibC` types and return NSS status constants (`-2`, `-1`, `0`, `1`)
- Keep helper invocations shell-free via `fork`/`execve`
- Run `just check`, `just lint`, and `just spec` after changes; run relevant stress tests when behavior changes
- Keep `test/*.sh` shellcheck-clean and POSIX-conscious

## Used by

`dirless-agent` implements the `/sbin/nss_exec` interface in its `nss_exec.cr`, serving lookups from the local SQLite database; `_nss_exec_initgroups_dyn` was added to support efficient supplementary group resolution.

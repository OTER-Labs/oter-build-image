#!/bin/sh
# RUSTC_WRAPPER of the reproducible build image: cargo calls it as `wrapper rustc <args>`.
# Cargo hashes what rustc says about its host into every crate's -C metadata and chooses the host
# units' target-specific dependencies by the host's cfg, and both change the order of the wasm's
# functions and data. So that every host builds the same wasm, the answers a host rustc gives about
# itself are fixed:
#  1. `rustc -vV` reports the locked host line (LOCK_HOST).
#  2. `rustc --print=cfg` for an x86_64 host reports the cfg of an aarch64 Linux host (target_arch,
#     the target features and the 128-bit atomics). An aarch64 host prints its own, unchanged, and
#     the wasm32 target's cfg is never touched.
# Compilation itself is untouched: every other call is passed through to the real rustc.
rustc="$1"; shift
if [ "$1" = "-vV" ]; then
    "$rustc" -vV | sed "s/^host: .*/host: $LOCK_HOST/"
    exit
fi
case " $* " in
*" --print=cfg "*)
    out=$("$rustc" "$@") || exit $?
    printf '%s\n' "$out" | awk '
        /^target_arch="x86_64"$/ { x86 = 1 }
        { line[NR] = $0 }
        END {
            for (i = 1; i <= NR; i++) {
                l = line[i]
                if (x86) {
                    if (l == "target_arch=\"x86_64\"") l = "target_arch=\"aarch64\""
                    if (l ~ /^target_feature="(fxsr|sse|sse2|x87)"$/) continue
                }
                print l
            }
            if (x86) {
                print "target_feature=\"neon\""
                print "target_feature=\"outline-atomics\""
                print "target_has_atomic=\"128\""
                print "target_has_atomic_equal_alignment=\"128\""
                print "target_has_atomic_load_store=\"128\""
                print "target_has_reliable_f128_math"
            }
        }'
    ;;
*)
    exec "$rustc" "$@"
    ;;
esac
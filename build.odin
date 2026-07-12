package build

import "core:log"
import "core:flags"
import "core:os"
import "core:fmt"

Platform :: enum {
    wasm,
    linux,
    dev,
}

Build_Mode :: enum {
    debug,
    release,
}

Options :: struct {
    platform: Platform,
    mode: Build_Mode,
    metagen: bool,
}

BUILD_DIR :: "build/"
DATA_DIR  :: "data/"
SRC_DIR   :: "src/"
LIB_DIR   :: "lib/"

WASM_STACK_SIZE :: 1048576
WASM_HEAP_SIZE  :: 67108864

main :: proc() {
    context.logger = log.create_console_logger(lowest = .Info)
    go_rebuild_urself()

    opts: Options
    flags.parse_or_exit(&opts, os.args)

    mkdir_if_not_exist(BUILD_DIR)

    cmd := new_command()
    if opts.metagen {
        METAGEN_BIN :: "fusemage_metagen"
        append(&cmd, "odin")
        append(&cmd, "build", "src/meta")
        append(&cmd, "-out:" + BUILD_DIR + METAGEN_BIN)
        append(&cmd, "-debug")

        // Build metagen
        if !run_cmd(&cmd).success do os.exit(1)

        // Run metagen
        append(&cmd, abs(BUILD_DIR + METAGEN_BIN))
        if !run_cmd(&cmd, working_dir = "src").success do os.exit(1)
    }

    switch opts.platform {
    case .wasm:
        append(&cmd, "odin")
        append(&cmd, "build", SRC_DIR + "wasm32")
        append(&cmd, "-target:freestanding_wasm32")
        append(&cmd, "-out:" + BUILD_DIR + "odin.wasm.o")
        append(&cmd, "-build-mode:obj")
        append(&cmd, "-show-system-calls")

        switch opts.mode {
        case .debug:
            append(&cmd, "-debug")
        case .release:
            append(&cmd, "-o:speed")
        }

        if !run_cmd(&cmd).success do os.exit(1)

        append(&cmd, "emcc")
        append(&cmd, "-o", BUILD_DIR + "index.html")
        append(&cmd, SRC_DIR + "main.c")
        append(&cmd, SRC_DIR + "box2d/lib/box2d_wasm_simd.o")
        append(&cmd, BUILD_DIR + "odin.wasm.o")
        append(&cmd, LIB_DIR + "libraylib.web.a")
        append(&cmd, "-s", "USE_GLFW=3")
        append(&cmd, "-s", "GL_ENABLE_GET_PROC_ADDRESS")
        append(&cmd, "-DWEB_BUILD")
        append(&cmd, fmt.tprintf("-sSTACK_SIZE={}", WASM_STACK_SIZE))
        append(&cmd, fmt.tprintf("-sTOTAL_MEMORY={}", WASM_HEAP_SIZE))
        append(&cmd, "-s", "ASSERTIONS=1")
        append(&cmd, "-s", "WASM=1")
        append(&cmd, "-s", "ASYNCIFY")
        append(&cmd, "-sERROR_ON_UNDEFINED_SYMBOLS=0")
        append(&cmd, "--shell-file", SRC_DIR + "minshell.html")
        append(&cmd, "--preload-file", DATA_DIR)

        switch opts.mode {
        case .debug:
            append(&cmd, "-g2")
            append(&cmd, "-gsource-map")
        case .release:
            append(&cmd, "-O2")
        }

        if !run_cmd(&cmd).success do os.exit(1)
    case .linux:
        append(&cmd, "odin")
        append(&cmd, "build", SRC_DIR + "linux")
        append(&cmd, "-target:linux_amd64")
        append(&cmd, "-out:" + BUILD_DIR + "fusemage")

        switch opts.mode {
        case .debug:
            append(&cmd, "-debug")
        case .release:
            append(&cmd, "-o:speed")
        }
        if !run_cmd(&cmd).success do os.exit(1)
    case .dev:
        GAMELIB_TMP :: GAMELIB + ".tmp"
        append(&cmd, "odin")
        append(&cmd, "build", SRC_DIR + "fusemage")
        append(&cmd, "-build-mode:dll")
        append(&cmd, "-out:" + BUILD_DIR + GAMELIB_TMP)
        append(&cmd, "-define:DEV_BUILD=true")
        append(&cmd, "-debug")
        if !run_cmd(&cmd).success do os.exit(1)

        GAMELIB :: "fusemage.so"
        err := os.rename(BUILD_DIR + GAMELIB_TMP, BUILD_DIR + GAMELIB)
        if err != nil {
            log.panicf("Failed to move '{}' to '{}': {}", BUILD_DIR + GAMELIB_TMP, BUILD_DIR + GAMELIB, os.error_string(err))
        }

        append(&cmd, "odin")
        append(&cmd, "build", SRC_DIR + "dev")
        append(&cmd, "-out:" + BUILD_DIR + "fusemage")
        append(&cmd, "-define:GAMELIB=" + GAMELIB)
        append(&cmd, "-define:DEV_BUILD=true")
        append(&cmd, "-debug")
        if !run_cmd(&cmd).success do os.exit(1)
    }
}

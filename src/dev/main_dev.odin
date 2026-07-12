package fusemage_dev

import "core:log"
import "core:os"
import "core:path/filepath"
import "core:dynlib"
import "core:time"
import "core:mem"
import "core:sys/linux"
import "core:slice"
import "core:flags"

@(private) LIBRARY :: #config(GAMELIB, "")

// NOTE: We need to use the shared library so hot reloading works.
@(require) foreign import "../raylib/linux/libraylib.so"
@(require) foreign import "../box2d/lib/box2d_dev.so"

import "../shared"

Game_Library :: struct {
    __handle: dynlib.Library,
    init:   proc([]u8, shared.Options),
    update: proc() -> bool,
    reload: proc(),
}

load_game_library :: proc(game: ^Game_Library, path: string) {
    count, ok := dynlib.initialize_symbols(game, path, symbol_prefix = "game_")
    if !ok {
        log.panicf("Failed to load game library at {}: {}", path, dynlib.last_error())
    }
}

get_file_time :: proc(path: string) -> time.Time {
    fi, err := os.stat(path, context.temp_allocator)
    if err != nil {
        log.panicf("Failed to get file time for {}", path)
    }

    return fi.modification_time
}

main :: proc() {
    context.logger = log.create_console_logger()
    defer log.destroy_console_logger(context.logger)

    opts: shared.Options
    flags.parse_or_exit(&opts, os.args)

    exe_dir, err1 := os.get_executable_directory(context.temp_allocator)
    if err1 != nil {
        log.panicf("os.get_executable_directory failed: {}", os.error_string(err1))
    }

    library_path, err2 := filepath.join({exe_dir, LIBRARY}, context.allocator)
    assert(err2 == nil)
    defer delete(library_path)

    game: Game_Library
    load_game_library(&game, library_path)

    log.debug("Hot reloading is active")

    last_file_time := get_file_time(library_path)

    ptr, errno := linux.mmap(
        0x7FEEFE000000,
        shared.PERSISTENT_MEMORY_SIZE,
        {.READ, .WRITE},
        {.FIXED, .PRIVATE, .ANONYMOUS}
    )
    if errno != .NONE {
        log.panicf("Failed to map memory: {}", errno)
    }
    log.debugf("Memory was mapped at {:p}", ptr)
    persistent_memory := slice.from_ptr(cast([^]u8)ptr, shared.PERSISTENT_MEMORY_SIZE)
    game.init(persistent_memory, opts)
    for game.update() {
        new_time := get_file_time(library_path)
        if time.diff(last_file_time, new_time) > 0 {
            last_file_time = new_time

            game.reload()
            load_game_library(&game, library_path)
            game.init(persistent_memory, opts)

            log.info("Reloaded!")
        }
    }
}

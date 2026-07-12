/*
Thanks to [this guy](https://github.com/Caedo/raylib_wasm_odin) for making a cool template for raylib + odin
*/

package fusemage_wasm

import "base:runtime"
import "core:log"
import "core:strings"
import "core:slice"
import "core:mem"
import rl "../raylib"
import fm "../fusemage"
import "../shared"
import "core:math/bits"

Em_Log_Flag :: enum {
    CONSOLE  = 0,
    WARN     = 1,
    ERROR    = 2,
    C_STACK  = 3,
    JS_STACK = 4,

    NO_PATHS = 6,

    DEBUG    = 8,
    INFO     = 9,
}

Em_Log_Flags :: distinct bit_set[Em_Log_Flag]

Wasm_Logger_Data :: struct {
    flags: Em_Log_Flags,
}

wasm_logger_data: Wasm_Logger_Data

@(default_calling_convention="c")
foreign {
    emscripten_set_main_loop :: proc(func: proc "c" (), fps: i32, simulate_infinite_loop: bool) ---
    emscripten_console_log   :: proc(utf8String: cstring) ---
    emscripten_log           :: proc(flags: Em_Log_Flags, format: cstring, #c_vararg args: ..any) ---
}

wasm_logger_proc :: proc(data: rawptr, level: runtime.Logger_Level, text: string, options: bit_set[runtime.Logger_Option], location := #caller_location) {
    data := cast(^Wasm_Logger_Data)data
    text_cstring := strings.clone_to_cstring(text, context.temp_allocator)

    em_level: Em_Log_Flags
    switch level {
    case .Debug:     em_level = {.DEBUG}
    case .Info:      em_level = {.INFO}
    case .Warning:   em_level = {.WARN}
    case .Error:     em_level = {.ERROR}
    case .Fatal:     em_level = {.ERROR}
    }

    flags := data.flags | em_level
    emscripten_log(flags, text_cstring)
}

wasm_logger :: proc() -> runtime.Logger {
    return runtime.Logger{wasm_logger_proc, &wasm_logger_data, .Debug, {}}
}

wasm_assertion_failure_proc :: proc(prefix, message: string, loc: runtime.Source_Code_Location) -> ! {
    log.fatalf("{}:{}:{} ({}) Assertion failed: {}", loc.file_path, loc.line, loc.column, loc.procedure, message)
    runtime.trap()
}

wasm_random_generator_proc :: proc(data: rawptr, mode: runtime.Random_Generator_Mode, p: []u8) {
    switch mode {
    case .Read:
        p_len := len(p)
        seq_ptr := rl.LoadRandomSequence(u32(p_len), bits.I32_MIN, bits.I32_MAX)
        defer rl.UnloadRandomSequence(seq_ptr)
        mem.copy(raw_data(p), seq_ptr, p_len)
    case .Reset:
        rl.SetRandomSeed(0)
    case .Query_Info:
        if len(p) != size_of(runtime.Random_Generator_Query_Info) {
            return
        }
        info := (^runtime.Random_Generator_Query_Info)(raw_data(p))
        info^ += {.Uniform, .Resettable}
    }
}

@(thread_local) temp_arena: mem.Arena

wasm_context :: proc() -> runtime.Context {
    return runtime.Context{
        allocator = rl.MemAllocator(),
        logger = wasm_logger(),
        temp_allocator = mem.arena_allocator(&temp_arena),
        assertion_failure_proc = wasm_assertion_failure_proc,
        random_generator = runtime.Random_Generator {
            data = nil,
            procedure = wasm_random_generator_proc,
        },
    }
}

@(export, link_name="_main")
wasm_main :: proc "c" () {
    wasm_logger_data = {
        flags = {.CONSOLE, .NO_PATHS}
    }

    temp_memory_size :: 16 * mem.Megabyte
    temp_memory := slice.from_ptr(cast([^]u8)rl.MemAlloc(temp_memory_size), temp_memory_size)
    temp_arena.data = temp_memory

    context = wasm_context()

    persistent_memory := make([]u8, shared.PERSISTENT_MEMORY_SIZE)
    fm.game_init(persistent_memory, {})
}

@(export)
wasm_step :: proc "c" () {
    context = wasm_context()
    fm.game_update()
}

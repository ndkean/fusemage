package fusemage_linux

import rl "../raylib"
@(require) foreign import "../raylib/linux/libraylib.a"
@(require) foreign import "system:X11"

import fm "../fusemage"
import "../shared"
import "core:log"

main :: proc() {
    context.logger = log.create_console_logger()
    defer log.destroy_console_logger(context.logger)

    persistent_memory := make([]u8, shared.PERSISTENT_MEMORY_SIZE)
    fm.game_init(persistent_memory, {})
    for fm.game_update() { }
}

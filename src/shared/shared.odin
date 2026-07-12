package fusemage_shared

import "core:mem"

DEV_BUILD :: #config(DEV_BUILD, false)
PERSISTENT_MEMORY_SIZE :: 32 * mem.Megabyte

Options :: struct {
    test_world: bool,
}

/*
    build.odin v0.1.1 - Public Domain
    written by Nathan Kean (@ndkean)
    inspired by nob.h (https://github.com/tsoding/nob.h)
*/

package build

import "core:os"
import "core:log"
import "core:time"
import "core:fmt"
import "core:path/filepath"

go_rebuild_urself :: proc(loc := #caller_location) {
    binary_path := os.args[0]
    src_path := loc.file_path

    binary_info, bin_info_err := os.stat(binary_path, context.temp_allocator)
    if bin_info_err != nil {
        log.errorf("Failed to get binary file info ({}): {}", binary_path, os.error_string(bin_info_err))
        os.exit(1)
    }

    src_info, src_info_err := os.stat(src_path, context.temp_allocator)
    if src_info_err != nil {
        log.errorf("Failed to get src file info ({}): {}", src_path, os.error_string(src_info_err))
        os.exit(1)
    }

    diff := time.diff(binary_info.modification_time, src_info.modification_time)
    if diff > 0 {
        REBUILDING_URSELF_ENV :: "REBUILDING_URSELF"
        if value, ok := os.lookup_env(REBUILDING_URSELF_ENV, context.temp_allocator); ok {
            log.error("You fucked up")
            os.exit(69)
        }

        log.infof("Src file '{}' newer than binary file '{}'. Rebuilding urself...", src_path, binary_path)

        old_binary_path := fmt.tprintf("{}.old", binary_path)
        os.rename(binary_path, old_binary_path)

        { // build
            path := os.dir(src_path)
            cmd := new_command()
            append(&cmd, "odin", "build")
            append(&cmd, path)
            append(&cmd, fmt.tprintf("-out:{}", binary_path))
            append(&cmd, "-debug")
            if !run_cmd(&cmd).success {
                log.errorf("Build command failed, exiting...")
                os.rename(old_binary_path, binary_path)
                os.exit(1)
            }
        }

        { // run
            cmd := new_command()
            append(&cmd, ..os.args)
            os.exit(run_cmd(&cmd).exit_code)
        }
    }
}

new_command :: proc() -> [dynamic]string {
    return make([dynamic]string, context.temp_allocator)
}

run_cmd :: proc(
    cmd: ^[dynamic]string,
    working_dir: string = "",
    reset := true,
    timer_name: string = "",
    location := #caller_location,
) -> (state: os.Process_State) {
    use_timer := len(timer_name) > 0
    sw: time.Stopwatch
    if use_timer {
        time.stopwatch_start(&sw)
    }
    log.debugf("Running command: {}", cmd)

    process, err := os.process_start({
        command = cmd[:],
        working_dir = working_dir,
        stdout = os.stdout,
        stderr = os.stderr,
    })
    if err != nil {
        log.errorf("Failed to run command '{}': {}", cmd, os.error_string(err), location = location)
        return
    }


    state, err = os.process_wait(process)
    if err != nil {
        log.errorf("Error while running command '{}': {}", cmd, os.error_string(err), location = location)
        return
    }

    if use_timer {
        time.stopwatch_stop(&sw)
        log.infof("'{}' took {}m {}s {}ms", timer_name, clock_convert(time.precise_clock(sw)))
    }

    if reset {
        resize(cmd, 0)
    }

    return
}

mkdir_if_not_exist :: proc(path: string) -> (err: os.Error) {
    err = os.make_directory_all(path)
    if err != nil && err != .Exist {
        return err
    } else {
        err = nil
    }
    return
}

clock_convert :: proc(hours, minutes_in, seconds_in, nanos: int) -> (minutes: int, seconds: int, milliseconds: int) {
    minutes = minutes_in + hours * 60
    seconds = seconds_in
    milliseconds = nanos / 1_000_000
    return
}

path_join :: proc(paths: ..string) -> string {
    result, err := filepath.join(paths, context.temp_allocator)
    assert(err == nil)
    return result
}

abs :: proc(path: string) -> string {
    result, err := filepath.abs(path, context.temp_allocator)
    assert(err == nil)
    return result
}

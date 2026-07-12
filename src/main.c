#include <emscripten/emscripten.h>

extern void _main();
extern void wasm_step();

int main() {
    _main();
    emscripten_set_main_loop(wasm_step, 0, 1);

    return 0;

}

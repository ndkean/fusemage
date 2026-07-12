package layout

import "core:fmt"
import "core:log"
import "core:strconv"
import "core:mem"

debug_layout: UI_Layout
debug_initialized: bool
debug_font: Font

layout_debugger_frame :: proc() {
    if !debug_initialized {
        layout_init(&debug_layout, active_layout.renderer, 100 * mem.Kilobyte)
        debug_initialized = true
    }

    renderer := active_layout.renderer
    screen_width, screen_height := renderer.screen_size(renderer.user_data)

    find_topmost_element :: proc(element: ^UI_Element) -> (result: ^UI_Element) {
        if is_mouse_inside(element) {
            result = element
            for child in element.children {
                child_result := find_topmost_element(child)
                if child_result != nil {
                    result = child_result
                    break
                }
            }
        }
        return
    }

    debug_layout.mouse_pos = active_layout.mouse_pos
    debug_layout.actions   = active_layout.actions
    debug_layout.renderer        = active_layout.renderer

    element := find_topmost_element(active_layout.old_tree.stack)
    if element != nil {
        old_layout := active_layout
        layout_set_active(&debug_layout)

        {
            color := COLOR_WHITE / element.background_color - COLOR_WHITE
            color.a = 0.5
            renderer.draw_rectangle(
                renderer.user_data,
                rect_pos_size(element.position, element.size),
                RECT_ZERO_INF,
                color,
            )
        }

        defer {
            layout_finish()
            layout_set_active(old_layout)
        }

        ui_next_width(size_fixed(screen_width))
        ui_next_height(size_fixed(screen_height))
        ui_elem()
        {
            menu_id := uiid_new("debug_menu")
            menu_position := active_layout.mouse_pos
            if menu := layout_get_old(menu_id); menu != nil {
                menu_end := menu_position + menu.size
                if menu_end.x > screen_width {
                    menu_position.x = max(menu_position.x - menu.size.x, 0)
                }

                if menu_end.y > screen_height {
                    menu_position.y = max(menu_position.y - menu.size.y, 0)
                }
            }

            ui_next_offset(menu_position)
            ui_background_color(Color{0.9, 0.9, 0.9, 0.5})
            ui_width(size_grow())
            ui_height(size_fit())
            ui_child_gap(5)
            ui_padding(padding_all(5))
            ui_text_color(COLOR_BLACK)
            ui_font(debug_font)

            { // Menu
                ui_next_width(size_fit(min = 250))
                ui_next_layout(.Top_To_Bottom)
                ui_elem(menu_id)

                entry :: proc(text: string) {
                    ui_next_background_color(Color{0.8, 0.8, 0.8, 0.5})
                    ui_elem()

                    ui_text(text)
                }

                entry(fmt.tprintf("Id: {}",           uiid_string(element.id)))
                if element.parent != nil {
                    entry(fmt.tprintf("Parent: {}",   uiid_string(element.parent.id)))
                }

                entry(fmt.tprintf("Position: {}", element.position))
                entry(fmt.tprintf("Size: {}",     element.size))
                entry(fmt.tprintf("Min Size: {}", element.min_size))

                entry(fmt.tprintf("Clip Rect: {}", element.clipping_rect))

                entry(fmt.tprintf("Width: {}",    element.width))
                entry(fmt.tprintf("Height: {}",   element.height))

                entry(fmt.tprintf("UI_Layout: {}", element.layout))
                entry(fmt.tprintf("Alignment: {}", element.alignment.by_direction))
                entry(fmt.tprintf("Padding: {}",   element.padding.components))
                entry(fmt.tprintf("Child Gap: {}", element.child_gap))

                entry(fmt.tprintf("Flags: {}", element.flags))
            }
        }
    }
}

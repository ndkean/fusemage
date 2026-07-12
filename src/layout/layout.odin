package layout

import "base:runtime"
import "core:log"
import "core:math"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import "core:mem"
import "core:fmt"
import "core:strconv"
import "core:math/bits"

Vec2f :: [2]f32
sum_axes :: #force_inline proc(v: Vec2f) -> f32 {
    return v.x + v.y
}

Rectf :: struct { x_min, y_min, x_max, y_max: f32 }
RECT_ZERO_INF :: Rectf { 0, 0, math.INF_F32, math.INF_F32 }

rect_pos_size :: #force_inline proc(pos: Vec2f, size: Vec2f) -> Rectf {
    return Rectf { pos.x, pos.y, pos.x + size.x, pos.y + size.y }
}

rects_intersect :: #force_inline proc(a, b: Rectf) -> bool {
    return a.x_min <= b.x_max && a.x_max >= b.x_min &&
           a.y_min <= b.y_max && a.y_max >= b.y_min
}

Color :: [4]f32
COLOR_TRANSPARENT   :: Color { 0.0, 0.0, 0.0, 0.0 }
COLOR_WHITE         :: Color { 1.0, 1.0, 1.0, 1.0 }
COLOR_BLACK         :: Color { 0.0, 0.0, 0.0, 1.0 }
COLOR_GRAY          :: Color { 0.5, 0.5, 0.5, 1.0 }
COLOR_RED           :: Color { 1.0, 0.3, 0.3, 1.0 }
COLOR_GREEN         :: Color { 0.3, 1.0, 0.3, 1.0 }
COLOR_BLUE          :: Color { 0.3, 0.3, 1.0, 1.0 }
COLOR_PURPLE        :: Color { 0.7, 0.2, 0.7, 1.0 }
COLOR_PINK          :: Color { 1.0, 0.5, 0.75, 1.0 }

color :: proc "contextless" (r: f32, g: f32, b: f32, a: f32 = 1.0) -> Color {
    return Color { r, g, b, a }
}

color_rgb8 :: proc "contextless" (r: u8, g: u8, b: u8, a: u8 = 255) -> Color {
    return Color { f32(r) / 255.0, f32(g) / 255.0, f32(b) / 255.0, f32(a) / 255.0 }
}

color_to_argb :: proc "contextless" (color: Color) -> u32 {
    return (cast(u32)(color.a * 255.0) << 24 |
            cast(u32)(color.r * 255.0) << 16 |
            cast(u32)(color.g * 255.0) <<  8 |
            cast(u32)(color.b * 255.0) <<  0)
}

Layout :: enum {
    Left_To_Right,
    Top_To_Bottom,
}

get_layout_direction :: proc "contextless" (layout: Layout) -> Direction {
    result: Direction
    switch layout {
    case .Left_To_Right: result = .Horizontal
    case .Top_To_Bottom: result = .Vertical
    }
    return result
}

Padding :: struct #raw_union {
    using _padding: struct {
        left: f32,
        right: f32,
        top: f32,
        bottom: f32,
    },

    using by_direction: struct {
        horizontal: Vec2f,
        vertical:   Vec2f,
    },

    components: [2]Vec2f,
}

padding_all :: proc "contextless" (value: f32) -> Padding {
    return Padding { _padding = { value, value, value, value } }
}

padding :: proc "contextless" (left: f32 = 0, right: f32 = 0, top: f32 = 0, bottom: f32 = 0) -> Padding {
    return Padding { _padding = { left, right, top, bottom } }
}

Direction :: enum {
    Horizontal,
    Vertical,
}

opposite :: proc "contextless" (direction: Direction) -> Direction {
    return Direction(1 - int(direction))
}

Sizing :: struct {
    mode: enum {
        Grow,
        Fit,
        Fixed,
    },
    min: f32,
    max: f32,

    // NOTE: I'm not sure what to call this, or if this is even necessary; if set to true,
    // it will not use the layout algorithm (see get_minimum_size_along_layout/
    // get_minimum_size_across_layout) to determine its minimum size, but will instead use 
    // the `min` value as defined above. It's useful for scrollable elements, or elements 
    // that should otherwise clip their contents.
    clip: bool,
}

size_fixed :: #force_inline proc(size: f32) -> Sizing {
    return Sizing { .Fixed, size, size, false }
}

size_fit :: #force_inline proc(min: f32 = 0, max: f32 = math.INF_F32, clip: bool = false) -> Sizing {
    return Sizing { .Fit, min, max, clip }
}

size_grow :: #force_inline proc(min: f32 = 0, max: f32 = math.INF_F32, clip: bool = false) -> Sizing {
    return Sizing { .Grow, min, max, clip }
}

Align :: enum {
    Start,
    Center,
    End,
}

Alignment :: struct #raw_union {
    using _alignment: struct {
        horizontal: Align,
        vertical:   Align,
    },
    by_direction: [2]Align,
}

alignment :: #force_inline proc(horizontal: Align, vertical: Align) -> Alignment {
    return Alignment { by_direction = { horizontal, vertical } }
}

UIID :: u64

UIID_NONE :: 0

// When enabled, tries to create friendly strings for every UIID; viewable by the layout debugger
UIID_STRINGS :: #config(UIID_STRINGS, ODIN_DEBUG)

uiid_new_ptr :: proc(ptr: rawptr) -> UIID {
    id := UIID(uintptr(ptr))
    when UIID_STRINGS {
        active_layout.uiid_strings[id] = fmt.tprintf("{:p}", ptr)
    }
    return id
}

uiid_new_string :: proc(str: string) -> UIID {
    hash := hash_code(str)
    id := UIID(hash | u64(hash == UIID_NONE))
    when UIID_STRINGS {
        active_layout.uiid_strings[id] = str
    }
    return id
}

uiid_new_fmt :: proc(format: string, args: ..any, allocator := context.temp_allocator) -> UIID {
    result := fmt.aprintf(format, ..args, allocator = allocator)
    return uiid_new_string(result)
}

uiid_new_string_literal :: #force_inline proc "contextless" ($str: string) -> UIID {
    HASHER :: "fnv64"
    result := #hash(str, HASHER)
    when UUID_STRINGS {
        uiid_strings[result] = str
    }
    return result
}

uiid_new :: proc {
uiid_new_ptr,
uiid_new_string,
uiid_new_fmt,
uiid_new_string_literal,
}

uiid_join :: proc(id_a, id_b: UIID) -> UIID {
    id := id_a + id_b * bits.U64_MAX
    when UIID_STRINGS {
        // NOTE: iff id_a = 0, id = id_b and vise versa; therefore we dont have to do anything if id_a = 0 or id_b = 0
        if id_a != 0 && id_b != 0 {
            uiid_string := fmt.aprintf("{}/{}", uiid_string(id_a), uiid_string(id_b), allocator = active_layout.allocator)
            active_layout.uiid_strings[id] = uiid_string
        }
    }
    return id
}

uiid_string :: proc(uiid: UIID) -> (result: string) {
    if uiid == UIID_NONE {
        result = "<unknown>"
    } else {
        has_string: bool
        when UIID_STRINGS {
            from_map, ok := active_layout.uiid_strings[uiid]
            if ok {
                has_string = true
                result = from_map
            }
        } else {
            has_string = false
        }
        if !has_string {
            buf := make([]u8, 20, context.temp_allocator)
            result = strconv.write_uint(buf, uiid, 10)
        }
    }
    return result
}

UI_Flag :: enum {
    Hoverable,
    Left_Clickable,
    Middle_Clickable,
    Right_Clickable,

    Float_Horizontal,
    Float_Vertical,
}

UI_Flags :: distinct bit_set[UI_Flag]

UI_FLAGS_ALL_MOUSE_EVENTS: UI_Flags : {.Hoverable, .Left_Clickable, .Middle_Clickable, .Right_Clickable}

UI_Event :: struct {
    element:           ^UI_Element,
    mouse_pos:          Vec2f,
    mouse_delta:        Vec2f, // TODO
    mouse_wheel_delta:  Vec2f,

    clicked:            bool,
    double_clicked:     bool, // TODO
    right_clicked:      bool,
    pressed:            bool,
    released:           bool,
    dragging:           bool, // TODO
    hovering:           bool,
}

ui_elem_event :: proc(id: UIID) -> (result: UI_Event) {
    assert(id != UIID_NONE)

    element := layout_get_old(id)
    if element == nil do return

    result.element = element
    result.mouse_pos = active_layout.mouse_pos

    hot := is_element_hot(id)
    active := is_element_active(id)
    hovering := .Hoverable in element.flags && is_mouse_inside(element)
    result.hovering = hovering

    if !hot && hovering {
        hot = set_element_hot(id, true)
    }

    if hot {
        if !hovering {
            hot = set_element_hot(id, false)
        } else if .Left_Click in active_layout.actions {
            active = set_element_active(id, true)
            result.pressed = true
        }
    }

    if active && .Left_Click not_in active_layout.actions {
        active = set_element_active(id, false)
        if hot {
            result.clicked = true
            result.released = true
        }
    }

    return
}

UI_Element :: struct {
    // ------- Computed Values -------
    position:           Vec2f,
    size:               Vec2f,
    min_size:           Vec2f,
    clipping_rect:      Rectf,
    parent:            ^UI_Element,
    children: [dynamic]^UI_Element,
    // -------------------------------

    using style: UI_Style,

    id: UIID,
    flags: UI_Flags,
    scroll_position: Vec2f,
    z_pos: f32,

    text: string,
}

UI_Tree :: struct {
    arena: mem.Arena,
    allocator: runtime.Allocator,
    stack: ^UI_Element,
    elements_by_id: map[UIID]^UI_Element,
    uiid_strings: map[UIID]string,

    num_elements: int,
}

UI_Action :: enum {
    Left_Click,
    Middle_Click,
    Right_Click,
}

UI_Actions :: distinct bit_set[UI_Action; u64]

PROP_STACK_SMALL :: 32
PROP_STACK_MED   :: 64
PROP_STACK_LARGE :: 128

UI_Style_Stack :: struct($T: typeid, $MAX_COUNT: uint) {
    props: [MAX_COUNT]T,
    count: int,
    autopop: bool,
}

UI_Style :: struct {
    offset:             Vec2f,
    text_color:         Color,
    text_highlight:     Color,
    font:               Font,
    text_align:         Align,

    using _sizing: struct #raw_union {
        sizing: [2]Sizing,
        using _individual: struct {
            width:  Sizing,
            height: Sizing,
        },
    },

    layout:             Layout,
    alignment:          Alignment,
    padding:            Padding,
    child_gap:          f32,
    background_color:   Color,
    hot_color:          Color,
    active_color:       Color,
    texture:            Texture,
}

style_stack_push :: proc(stack: ^UI_Style_Stack($T, $MAX_COUNT), value: T) {
    assert(stack.count < int(MAX_COUNT), "Exceeded MAX_COUNT")
    stack.props[stack.count] = value
    stack.count += 1
}

style_stack_pop :: proc(stack: ^UI_Style_Stack($T, $MAX_COUNT)) -> (result: T) {
    assert(stack.count >= 1, "Popped too many styles")
    stack.count -= 1
    result = stack.props[stack.count]
    stack.autopop = false
    return
}

style_stack_peek :: proc(stack: ^UI_Style_Stack($T, $MAX_COUNT)) -> (result: T) {
    if stack.autopop {
        return style_stack_pop(stack)
    } else if stack.count >= 1{
        result = stack.props[stack.count - 1]
    }
    return
}

style_stack_next :: proc(stack: ^UI_Style_Stack($T, $MAX_COUNT), value: T) {
    style_stack_push(stack, value)
    assert(!stack.autopop, "Trying to autopop the same style more than once!")
    stack.autopop = true
}

ui_next_sizing :: #force_inline proc(width: Sizing, height: Sizing) {
    ui_next_width(width)
    ui_next_height(height)
}

UI_Layout :: struct {
    old_tree: UI_Tree,

    using new_tree: UI_Tree,

    renderer: ^Renderer,
    mouse_pos: Vec2f,
    actions: UI_Actions,

    hot_element:    UIID,
    active_element: UIID,

    styles: UI_Style_Stacks,
}

@(thread_local) active_layout: ^UI_Layout

layout_set_active :: proc(layout: ^UI_Layout) {
    active_layout = layout
}

layout_set_mouse_position :: proc(x: f32, y: f32) {
    active_layout.mouse_pos = { x, y }
}

layout_set_actions :: proc(actions: UI_Actions) {
    active_layout.actions = actions
}

layout_init :: proc(
    layout: ^UI_Layout,
    renderer: ^Renderer,
    arena_size_bytes: uintptr,
    memory_allocator: runtime.Allocator = context.allocator,
) {
    memory := make([]u8, arena_size_bytes, memory_allocator)
    tree_mem_size := arena_size_bytes / 2
    mem.arena_init(&layout.old_tree.arena, memory[:tree_mem_size])
    mem.arena_init(&layout.new_tree.arena, memory[tree_mem_size:])
    layout.old_tree.allocator = mem.arena_allocator(&layout.old_tree.arena)
    layout.new_tree.allocator = mem.arena_allocator(&layout.new_tree.arena)

    tree__init(&layout.new_tree)

    layout.renderer = renderer
}

tree__init :: proc(tree: ^UI_Tree) {
    tree.elements_by_id = make(map[UIID]^UI_Element, tree.allocator)
    when UIID_STRINGS {
        tree.uiid_strings = make(map[UIID]string, tree.allocator)
    }
    tree.stack = new(UI_Element, tree.allocator)
    tree.stack.children = make([dynamic]^UI_Element, tree.allocator)
    tree.stack.sizing = { size_fixed(math.F32_MAX), size_fixed(math.F32_MAX) }
    tree.num_elements = 0
}

layout_get_old :: proc(id: UIID) -> ^UI_Element {
    result := active_layout.old_tree.elements_by_id[id]
    return result
}

@(deferred_none=ui_elem_pop)
ui_elem :: proc (id: UIID = UIID_NONE, flags: UI_Flags = nil) -> ^UI_Element {
    return ui_elem_push(id, flags)
}

ui_elem_push :: proc(id: UIID = UIID_NONE, flags: UI_Flags = nil) -> ^UI_Element {
    element, err := new(UI_Element, active_layout.allocator)
    if err != nil {
        panic("Out of memory")
    }

    element.children, err = make([dynamic]^UI_Element, active_layout.allocator)
    if err != nil {
        panic("Out of memory")
    }

    element.id = id
    if element.id != UIID_NONE {
        assert(element.id not_in active_layout.elements_by_id, "Duplicate UIID")
        active_layout.elements_by_id[element.id] = element
    }
    element.flags = flags

    stack := active_layout.stack
    assert(stack != nil, "UI_Layout is uninitialized")

    element.parent = stack
    append(&stack.children, element)
    active_layout.stack = element

    element.style = style_stacks_collect()
    element.z_pos = element.parent.z_pos + 1.0

    active_layout.num_elements += 1
    return element
}

ui_elem_pop :: proc() {
    assert(active_layout.stack.parent != nil, "Closed too many elements")
    active_layout.stack = active_layout.stack.parent
}

ui_elem_leaf :: proc(id: UIID = UIID_NONE, flags: UI_Flags = nil) -> ^UI_Element {
    result := ui_elem_push(id, flags)
    ui_elem_pop()
    return result
}

ui_text :: proc(text: string, id: UIID = UIID_NONE) -> (result: ^UI_Element) {
    result = ui_elem_leaf(id)
    result.text = strings.clone(text, active_layout.allocator)
    result.background_color = COLOR_TRANSPARENT
    return
}

layout_finish :: proc() {
    get_minimum_size_along_layout :: proc(element: ^UI_Element) -> f32 {
        axis := get_layout_direction(element.layout)
        if element.sizing[axis].clip {
            return element.sizing[axis].min
        }

        result := (element.child_gap * f32(len(element.children) - 1)
                     + sum_axes(element.padding.components[axis]))
        for child in element.children {
            result += child.min_size[axis]
        }
        return result
    }

    get_minimum_size_across_layout ::proc(element: ^UI_Element) -> f32 {
        axis := opposite(get_layout_direction(element.layout))
        if element.sizing[axis].clip {
            return element.sizing[axis].min
        }

        result := sum_axes(element.padding.components[axis])
        max_child_size: f32 = 0
        for child in element.children {
            max_child_size = max(max_child_size, child.size[axis])
        }
        result += max_child_size
        return result
    }

    get_preferred_size_along_layout :: proc(element: ^UI_Element) -> f32 {
        layout_axis := get_layout_direction(element.layout)
        min_size := (element.child_gap * f32(len(element.children) - 1)
                     + sum_axes(element.padding.components[layout_axis]))
        for child in element.children {
            min_size += child.size[layout_axis]
        }
        return min_size
    }

    remaining_space_along_layout :: proc(element: ^UI_Element) -> f32 {
        axis := get_layout_direction(element.layout)
        return element.size[axis] - get_preferred_size_along_layout(element)
    }

    remaining_space_across_layout :: proc(element: ^UI_Element, child: ^UI_Element) -> f32 {
        axis := opposite(get_layout_direction(element.layout))
        padding := sum_axes(element.padding.components[axis])
        return element.size[axis] - child.size[axis] - padding
    }

    text_min_width :: proc(renderer: ^Renderer, element: ^UI_Element) -> f32 {
        assert(len(element.text) > 0)
        // assert(element.font != nil)

        max_width: f32 = 0
        text := element.text
        for len(text) > 0 {
            text = strings.trim_left_space(text)
            length := 0
            for length < len(text) {
                rune, inc := utf8.decode_rune(text[length:])
                if strings.is_space(rune) do break
                length += inc
            }
            word := text[:length]
            width, _ := renderer.font_measure(renderer.user_data, element.font, word)
            max_width = max(max_width, width)

            text = text[length:]
        }

        return max_width
    }

    fit_size :: proc(renderer: ^Renderer, element: ^UI_Element, axis: Direction) {
        for child in element.children {
            fit_size(renderer, child, axis)
        }

        if len(element.text) > 0 {
            if axis == .Horizontal {
                // assert(element.font != nil)
                element.width.mode = .Grow
                element.min_size.x = text_min_width(renderer, element)
                text_width, _ := renderer.font_measure(renderer.user_data, element.font, element.text)
                element.size.x = text_width
                element.width.max = text_width
            } else {
                element.height.mode = .Fit
                element.size.y = element.min_size.y
            }
        } else {
            along_layout := get_layout_direction(element.layout) == axis
            sizing := element.sizing[axis]

            min_size := (along_layout ?
                      get_minimum_size_along_layout(element)
                    : get_minimum_size_across_layout(element))
            min_size = clamp(min_size, sizing.min, sizing.max)

            element.min_size[axis] = min_size
            element.size[axis] = min_size
        }

    }

    grow_children_across_layout :: proc(element: ^UI_Element, growable: []^UI_Element) {
        axis := opposite(get_layout_direction(element.layout))
        for child in growable {
            size := child.size[axis]
            sizing := child.sizing[axis]
            remaining_size := remaining_space_across_layout(element, child)
            child.size[axis] = clamp(size + remaining_size, sizing.min, sizing.max)
        }
    }

    grow_children_along_layout :: proc(
        element: ^UI_Element,
        growable: []^UI_Element,
    ) {
        if len(growable) == 0 do return

        axis := get_layout_direction(element.layout)
        remaining_size := remaining_space_along_layout(element)
        remaining := len(growable)
        for abs(remaining_size) > math.F32_EPSILON && remaining > 0 {
            fixed_size := growable[0].size[axis]
            target_size: f32 = remaining_size > 0 ? math.F32_MAX : 0

            size_to_add := remaining_size
            for child in growable[:remaining] {
                size := child.size[axis]
                if remaining_size > 0 {
                    if size < fixed_size {
                        target_size = fixed_size
                        fixed_size = size
                    } else if size > fixed_size {
                        target_size = min(target_size, size)
                        size_to_add = target_size - fixed_size
                    }
                } else {
                    if size > fixed_size {
                        target_size = fixed_size
                        fixed_size = size
                    } else if size < fixed_size {
                        target_size = max(target_size, size)
                        size_to_add = target_size - fixed_size
                    }
                }
            }

            size_to_add = (remaining_size > 0
                ? min(size_to_add, remaining_size / f32(remaining))
                : max(size_to_add, remaining_size / f32(remaining)))

            for i := 0; i < remaining; i += 1 {
                child := growable[i]
                size := child.size[axis]
                if size == fixed_size {
                    min_size := child.min_size[axis]
                    max_size := child.sizing[axis].max
                    new_size := size + size_to_add
                    if new_size >= max_size {
                        child.size[axis] = max_size
                        slice.swap(growable[:remaining], i, remaining - 1)
                        i -= 1

                        remaining_size -= max_size - size
                        remaining -= 1
                    } else if new_size <= min_size {
                        child.size[axis] = min_size
                        slice.swap(growable[:remaining], i, remaining - 1)
                        i -= 1

                        remaining_size -= min_size - size
                        remaining -= 1
                    } else {
                        child.size[axis] = new_size
                        remaining_size -= size_to_add
                    }
                }
            }
        }
    }

    grow_children :: proc(element: ^UI_Element, axis: Direction, allocator: runtime.Allocator) {
        growable := make([dynamic]^UI_Element, 0, len(element.children), allocator)
        for child in element.children {
            if child.sizing[axis].mode == .Grow {
                append(&growable, child)
            }
        }

        if get_layout_direction(element.layout) == axis {
            grow_children_along_layout(element, growable[:])
        } else {
            grow_children_across_layout(element, growable[:])
        }

        for child in element.children {
            grow_children(child, axis, allocator)
        }
    }

    wrap_text :: proc(renderer: ^Renderer, element: ^UI_Element) {
        for child in element.children {
            wrap_text(renderer, child)
        }

        if len(element.text) == 0 do return

        text := transmute([]u8)element.text
        // assert(element.font != nil)

        lines := 1
        for len(text) > 0 {
            width, length := renderer.font_measure(renderer.user_data, element.font, string(text), element.size.x)
            if length == len(text) { // the entire text fits
                break
            }

            // Assume we have multiple words and we are at the end:
            // [Lorem ipsum dolor sit amet, consecte]tur

            // First look backwards for a wrapping point:
            // [Lorem ipsum dolor sit amet, consecte]tur
            //                             ^
            found := false
            for i := int(length) - 1; i >= 0; {
                rune, rune_length := utf8.decode_rune(text[i:])
                if strings.is_space(rune) {
                    text[i] = '\n'
                    lines += 1
                    text = text[i+1:]
                    found = true
                    break
                }
                i -= rune_length
            }

            if found do continue

            // If there was no space, we must be at the largest word
            // (if we aren't, our text_min_width function is broken)
            // [consectetur] ...
            //             ^
            // So the next character should be a space.

            rune, rune_length := utf8.decode_rune(text[length:])
            assert(strings.is_space(rune))

            i := int(length) + rune_length
            text[i] = '\n'
            text = text[i:]
            lines += 1
        }

        element.min_size.y = f32(lines) * renderer.font_line_spacing(renderer.user_data, element.font)
    }

    floating_along_axis :: proc(element: ^UI_Element, axis: Direction) -> bool {
        result: bool
        switch axis {
        case .Horizontal: result = .Float_Horizontal in element.flags
        case .Vertical:   result = .Float_Vertical   in element.flags
        }
        return result
    }

    set_positions :: proc(element: ^UI_Element) {
        layout_axis := get_layout_direction(element.layout)
        padding := element.padding

        offset_along_layout: f32
        switch element.alignment.by_direction[layout_axis] {
        case .Start:  offset_along_layout = 0
        case .Center: offset_along_layout = remaining_space_along_layout(element) / 2
        case .End:    offset_along_layout = remaining_space_along_layout(element)
        }

        for child in element.children {
            child.position = child.offset + element.position - element.scroll_position
            if !floating_along_axis(child, layout_axis) {
                child.position[layout_axis] += offset_along_layout + padding.components[layout_axis][0]
                offset_along_layout += child.size[layout_axis] + element.child_gap
            }

            if !floating_along_axis(child, opposite(layout_axis)) {
                offset_across_layout: f32
                switch element.alignment.by_direction[opposite(layout_axis)] {
                case .Start:  offset_across_layout = 0
                case .Center: offset_across_layout = remaining_space_across_layout(element, child) / 2
                case .End:    offset_across_layout = remaining_space_across_layout(element, child)
                }

                child.position[opposite(layout_axis)] += offset_across_layout + padding.components[opposite(layout_axis)][0]
            }

            set_positions(child)
        }
    }

    draw_tree :: proc(renderer: ^Renderer, tree: UI_Tree, allocator: runtime.Allocator) {
        elements := make([dynamic]^UI_Element, 0, tree.num_elements, allocator)
        append_with_children :: proc(elements: ^[dynamic]^UI_Element, element: ^UI_Element) {
            parent := element.parent
            parent_clipping_rect: Rectf
            if parent != nil {
                parent_clipping_rect = parent.clipping_rect
            } else {
                parent_clipping_rect = Rectf { 0, 0, math.INF_F32, math.INF_F32 }
            }
            element.clipping_rect = Rectf {
                max(parent_clipping_rect.x_min, element.position.x),
                max(parent_clipping_rect.y_min, element.position.y),
                min(parent_clipping_rect.x_max, element.position.x + element.size.x),
                min(parent_clipping_rect.y_max, element.position.y + element.size.y),
            }

            append(elements, element)
            for child in element.children {
                append_with_children(elements, child)
            }
        }
        append_with_children(&elements, tree.stack)

        element_draw_cmp :: proc(a: ^UI_Element, b: ^UI_Element) -> slice.Ordering {
            if a.z_pos > b.z_pos {
                return .Greater
            } else if a.z_pos < b.z_pos {
                return .Less
            } else {
                return .Equal
            }
        }
        slice.sort_by_cmp(elements[:], element_draw_cmp)

        for element in elements {
            color: Color = ---
            if element.id != UIID_NONE {
                if is_element_active(element.id) {
                    color = element.active_color
                } else if is_element_hot(element.id) {
                    color = element.hot_color
                } else {
                    color = element.background_color
                }
            } else {
                color = element.background_color
            }

            parent := element.parent
            clipping_rect: Rectf
            if parent != nil {
                clipping_rect = parent.clipping_rect
            } else {
                clipping_rect = Rectf { 0, 0, math.INF_F32, math.INF_F32 }
            }

            element_rect := rect_pos_size(element.position, element.size)
            if rects_intersect(element_rect, clipping_rect) {
                if element.texture != nil {
                    renderer.draw_texture(
                        renderer.user_data,
                        element.texture,
                        element.position,
                        clipping_rect,
                        color,
                    )
                } else if element.background_color.a > 0 {
                    renderer.draw_rectangle(
                        renderer.user_data,
                        element_rect,
                        clipping_rect,
                        color,
                    )
                }

                text := element.text
                lines := 0
                for len(text) > 0 {
                    line_spacing := renderer.font_line_spacing(renderer.user_data, element.font)
                    index := strings.index_rune(text, '\n')
                    found := index != -1

                    if !found do index = len(text)
                    line := text[:index]

                    remaining_text_width :: proc(renderer: ^Renderer, element: ^UI_Element, line: string) -> f32 {
                        width, _ := renderer.font_measure(renderer.user_data, element.font, line)
                        return element.size.x - width
                    }

                    offset: f32
                    switch element.text_align {
                    case .Start:    offset = 0
                    case .Center:   offset = remaining_text_width(renderer, element, line) / 2
                    case .End:      offset = remaining_text_width(renderer, element, line)
                    }

                    renderer.draw_text(
                        renderer.user_data,
                        element.font,
                        line,
                        Vec2f {
                            element.position.x + offset,
                            element.position.y + f32(lines) * line_spacing,
                        },
                        clipping_rect,
                        element.text_color,
                    )

                    if !found do break

                    text = text[index+1:]
                    lines += 1
                }
            }
        }
    }

    start := active_layout.stack
    allocator := active_layout.allocator

    renderer := active_layout.renderer
    {
        fit_size(renderer, start, .Horizontal)
    }

    {
        grow_children(start, .Horizontal, allocator)
    }

    {
        wrap_text(renderer, start)
    }

    {
        fit_size(renderer, start, .Vertical)
    }

    {
        grow_children(start, .Vertical, allocator)
    }

    {
        set_positions(start)
    }

    {
        draw_tree(active_layout.renderer, active_layout, allocator)
    }

    free_all(active_layout.old_tree.allocator)
    temp := active_layout.old_tree
    active_layout.old_tree = active_layout.new_tree
    active_layout.new_tree = temp

    active_layout.old_tree.allocator = mem.arena_allocator(&active_layout.old_tree.arena)
    active_layout.new_tree.allocator = mem.arena_allocator(&active_layout.new_tree.arena)

    tree__init(&active_layout.new_tree)

    active_layout.actions = {}
}

is_element_hot :: proc(id: UIID) -> bool {
    return active_layout.hot_element == id
}

is_element_active :: proc(id: UIID) -> bool {
    return active_layout.active_element == id
}

set_element_hot :: proc(id: UIID, hot: bool) -> bool {
    if hot {
        active_layout.hot_element = id
        return true
    } else if active_layout.hot_element == id {
        active_layout.hot_element = UIID_NONE
    }
    return false
}

set_element_active :: proc(id: UIID, active: bool) -> bool {
    if active {
        active_layout.active_element = id
        return true
    } else if active_layout.active_element == id {
        active_layout.active_element = UIID_NONE
    }
    return false
}

button :: proc(id: UIID, label: string, flags: UI_Flags = UI_FLAGS_ALL_MOUSE_EVENTS) -> UI_Event {
    assert(id != UIID_NONE, "Button must have an id")

    result := ui_elem_event(id)
    ui_elem(id, flags)
    {
        if len(label) > 0 {
            ui_text(label)
        }
    }

    return result
}

is_mouse_inside :: proc {
    is_mouse_inside_id,
    is_mouse_inside_element,
}

is_mouse_inside_element :: proc(element: ^UI_Element) -> bool {
    result := false
    if element != nil {
        min := element.position
        max := element.position + element.size
        result = (active_layout.mouse_pos.x >= min.x
               && active_layout.mouse_pos.y >= min.y
               && active_layout.mouse_pos.x <= max.x
               && active_layout.mouse_pos.y <= max.y)
    }
    return result
}

is_mouse_inside_id :: proc(id: UIID) -> bool {
    old := layout_get_old(id)
    return is_mouse_inside_element(old)
}



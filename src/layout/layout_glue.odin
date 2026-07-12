package layout

Font :: rawptr
Texture :: rawptr

Renderer :: struct {
    user_data: rawptr,
    font_measure: proc(data: rawptr, font: Font, text: string, max_size: f32 = 0) -> (width: f32, length: int),
    font_line_spacing: proc(data: rawptr, font: Font) -> f32,
    draw_rectangle: proc(data: rawptr, element_rect: Rectf, clipping_rect: Rectf, color: Color),
    draw_text: proc(data: rawptr, font: Font, text: string, pos: Vec2f, clipping_rect: Rectf, color: Color),
    screen_size: proc(data: rawptr) -> (width: f32, height: f32),
    draw_texture: proc(data: rawptr, texture: Texture, pos: Vec2f, clipping_rect: Rectf, tint: Color),
}

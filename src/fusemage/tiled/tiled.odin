package tiled

import "base:runtime"
import "core:reflect"
import "core:log"
import "core:mem"
import "core:strings"
import "core:strconv"
import rl "../../raylib"
import "../../xml"
import "core:slice"

Tile_Set :: struct {
    version: string,
    tiledversion: string,
    name: string,
    tilewidth: int,
    tileheight: int,
    tilecount: int,
    columns: int,

    image: Image `xml:"value"`,
}

Image :: struct {
    source: string,
    width: int,
    height: int,
}

get_subtag :: proc(tag, id: string) -> (value: string, ok: bool) {
    tag := tag
    for subtag in strings.split_iterator(&tag, ",") {
        if equals := strings.index_byte(subtag, '='); equals != -1 && id == subtag[:equals] {
            return subtag[1 + equals:], true
        } else if id == subtag {
            return "", true
        }
    }

    return
}

load_from_file :: proc(filename: string, options := xml.DEFAULT_OPTIONS, error_handler := xml.default_error_handler, allocator := context.allocator) -> (doc: ^xml.Document, err: xml.Error) {
    context.allocator = allocator
    options := options

    cfilename := strings.clone_to_cstring(filename, context.temp_allocator)
    data_size: i32
    data_ptr := rl.LoadFileData(cfilename, &data_size)
    if data_ptr == nil { return {}, .File_Error }
    defer rl.UnloadFileData(data_ptr)

    data := make([]u8, int(data_size), allocator)
    mem.copy(raw_data(data), data_ptr, len(data))

    options.flags += { .Input_May_Be_Modified }

    return xml.parse_bytes(data, options, filename, error_handler, allocator)
}

parse_tsx :: proc(file_name: string, doc_allocator: runtime.Allocator, result_allocator: runtime.Allocator) -> (result: ^Tile_Set, ok: bool) {
    doc, err := load_from_file(file_name, allocator = doc_allocator)
    if err != nil {
        return
    }
    defer xml.destroy(doc, doc_allocator)

    result = new(Tile_Set)
    el_tileset_id :: 0
    if len(doc.elements) < 1 || doc.elements[el_tileset_id].ident != "tileset" {
        log.errorf("No tileset element in '{}'!", file_name)
        return
    }

    deserialize_struct(Tile_Set, cast(rawptr)result, doc, el_tileset_id, result_allocator)

    ok = true
    return
}

Tile_Map :: struct {
    version: string,
    tiledversion: string,
    orientation: string,
    renderorder: string,
    width: int,
    height: int,
    tilewidth: int,
    tileheight: int,
    infinite: bool,
    nextlayerid: int,
    nextobjectid: int,

    // TODO: there are probably actually multiple of these allowed.
    tileset: struct { firstgid: int, source: string } `xml:"value"`,
    layer: Tile_Layer `xml:"value"`,
}

Tile_Layer :: struct {
    id: int,
    name: string,
    width: int,
    height: int,
    data: struct {
        encoding: string,
        value: string `xml:"value"`,
    } `xml:"value"`
}

log_error :: proc(file_name: string, err: xml.Error) {
    #partial switch err {
    case .File_Error:
        log.errorf("Couldn't open or read tilemap file '{}'", file_name)
    }
}

parse_tmx :: proc(file_name: string, doc_allocator: runtime.Allocator, result_allocator: runtime.Allocator) -> (result: ^Tile_Map, ok: bool) {
    doc, err := load_from_file(file_name, allocator = doc_allocator)
    if err != nil {
        log_error(file_name, err)
        return
    }
    defer xml.destroy(doc, doc_allocator)

    result = new(Tile_Map)
    el_map_id :: 0
    if len(doc.elements) < 1 || doc.elements[el_map_id].ident != "map" {
        log.errorf("No map element in '{}'!", file_name)
        return
    }

    deserialize_struct(Tile_Map, cast(rawptr)result, doc, el_map_id, result_allocator)

    ok = true
    return
}

deserialize_struct :: proc(model_type: typeid, model: rawptr, doc: ^xml.Document, element_id: xml.Element_ID, allocator: runtime.Allocator) -> (ok: bool) {
    element := doc.elements[element_id]
    for field in reflect.struct_fields_zipped(model_type) {
        field_ptr := cast(rawptr)mem.ptr_offset(cast(^u8)model, field.offset)
        if tag, found_tag := reflect.struct_tag_lookup(field.tag, "xml"); found_tag {
            if value, found_subtag := get_subtag(tag, "value"); found_subtag {
                type := field.type

                // TODO: handle array types
                #partial switch v in type.variant {
                case runtime.Type_Info_String:
                    for child in element.value {
                        switch v in child {
                        case string: (^string)(field_ptr)^ = strings.clone(v, allocator)
                        case u32: continue
                        }
                    }
                case runtime.Type_Info_Struct, runtime.Type_Info_Named:
                    value := len(value) > 0 ? value : field.name
                    if el_value_id, found := xml.find_child_by_ident(doc, element_id, value); found {
                        deserialize_struct(type.id, field_ptr, doc, el_value_id, allocator)
                    } else {
                        log.warnf("Value not found in '{}': {}", element.ident, field.name)
                    }
                case:
                    log.warnf("XML values must be strings or structs, got: '{}' for field '{}' of '{}'", type, field.name, model_type)
                }

                continue
            }
        }

        if val, found := xml.find_attribute_val_by_key(doc, element_id, field.name); found {
            type := field.type

            handled := true
            #partial switch v in type.variant {
            case runtime.Type_Info_String:
                if !v.is_cstring {
                    (^string)(field_ptr)^ = strings.clone(val, allocator)
                } else {
                    handled = false
                }
            case runtime.Type_Info_Integer:
                if res, ok := strconv.parse_int(val, 10); ok {
                    switch type.size {
                    case 8: if v.signed { (^i64)(field_ptr)^ = i64(res) } else { (^u64)(field_ptr)^ = u64(res) }
                    case 4: if v.signed { (^i32)(field_ptr)^ = i32(res) } else { (^u32)(field_ptr)^ = u32(res) }
                    case: handled = false
                    }
                } else {
                    log.warnf("Expected int for field '{}' of '{}', got: '{}'", field.name, model_type, val)
                    handled = false
                }
            case runtime.Type_Info_Boolean:
                if res, ok := strconv.parse_int(val, 10); ok {
                    switch type.size {
                    case 1: (^bool)(field_ptr)^ = res != 0
                    case: handled = false
                    }
                } else {
                    log.warnf("Expected integer for boolean value for field '{}' of '{}', got: '{}'", field.name, model_type, res)
                    handled = false
                }
            case: handled = false
            }

            if !handled {
                log.warnf("Unhandled type for field '{}' of '{}': {}", field.name, model_type, type)
            }
            continue
        }
    }
    ok = true
    return
}

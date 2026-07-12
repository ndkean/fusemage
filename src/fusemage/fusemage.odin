package fusemage

import "base:intrinsics"
import "base:runtime"
import rl "../raylib"
import "../raylib/rlgl"
import "core:log"
import "core:mem"
import "core:math"
import "core:math/linalg"
import "core:math/bits"
import "../shared"
import b2 "../box2d"
import "core:container/bit_array"
import "core:fmt"
import "tiled"
import "core:unicode/utf8"
import "core:strconv"
import "core:slice"
import lt "../layout"
import "core:strings"
import "core:time"

rand_normalized :: #force_inline proc() -> f32 {
    max :: bits.I32_MAX
    value := rl.GetRandomValue(0, max)
    return f32(value) / bits.I32_MAX
}

rand_choice_bit_set :: proc(set: $T/bit_set[$E]) -> (element: E, ok: bool) #optional_ok {
    target := rl.GetRandomValue(0, i32(card(set)-1))
    for value in set {
        if target == 0 {
            return value, true
        }
        target -= 1
    }
    return nil, false
}

Font :: struct {
    rl: rl.Font,
    size: f32,
}

ui_next_sprite :: proc(type: Sprite_Type) {
    sprite := get_sprite(type)
    lt.ui_next_background_color(lt.COLOR_WHITE)
    lt.ui_next_width(lt.size_fixed(sprite.region.width))
    lt.ui_next_height(lt.size_fixed(sprite.region.height))
    lt.ui_next_texture(transmute(lt.Texture)type)
}

Vec2f :: rl.Vector2
Color :: rl.Color

color_with_a :: #force_inline proc(color: Color, a: u8) -> Color {
    return Color { color.r, color.g, color.b, a }
}

Vec2i :: [2]int

Room_Pos :: Vec2i

ENTITIES_MAX :: 100

Entity_Id :: distinct u32

ENTITY_NULL :: Entity_Id{}
ENTITY_ID_MIN :: Entity_Id(1)

entity_null :: #force_inline proc(id: Entity_Id) -> bool {
    return id == ENTITY_NULL
}

Collider :: struct {
    radius: f32,
    offset: Vec2f,
    groups: Colcat,
}

Colcat_Flag :: enum {
    World,

    Entity_Friendly,
    Entity_Enemy,

    Entity_Projectile,
    Entity_Item,

    Teleporter,
    Trigger,
}

Colcat :: distinct bit_set[Colcat_Flag; u64]

colcat_to_bits :: #force_inline proc(colcat: Colcat) -> u64 {
    return transmute(u64)colcat
}

Entity_Flag :: enum {
    Alive,
    To_Be_Killed,
    Active,
    Has_Health,
}

Entity_Flags :: distinct bit_set[Entity_Flag]

Team :: enum u8 {
    Neutral,
    Friendly,
    Enemy,
}

team_opposite :: proc(team: Team) -> Team {
    result: Team = ---
    switch team {
    case .Neutral:  result = .Neutral
    case .Friendly: result = .Enemy
    case .Enemy:    result = .Friendly
    }
    return result
}

Attribute :: enum u8 {
    Light,
    Dark,
    Fire,
    Ice,
    Lightning,
    Wind,
    Slash,
    Pierce,
    Force,

    Haste,
    Agility,
}

Attributes :: [Attribute]f16

Attribute_Group :: bit_set[Attribute]
ATTR_GRP_ELEMENTAL : Attribute_Group : {.Light, .Dark, .Fire, .Ice, .Lightning, .Wind}
ATTR_GRP_PHYSICAL  : Attribute_Group : {.Slash, .Pierce, .Force}
ATTR_GRP_UTILITY   : Attribute_Group : {.Haste, .Agility}

DEFAULT_ATTRIBUTES :: Attributes {
    .Light = 1,
    .Dark = 1,
    .Fire = 1,
    .Ice = 1,
    .Lightning = 1,
    .Wind = 1,

    .Slash = 1,
    .Pierce = 1,
    .Force = 1,

    .Agility = 1,
    .Haste = 1,
}

ATTRIBUTES_ZERO :: Attributes{}

Ability :: struct {
    id: Ability_Id,
    cooldown: f16,
}

Ability_Class :: struct {
    type: Ability_Type,
    sprite: Sprite_Type,
    attributes: Attributes,
    range: f32,
}

DEFAULT_ABILITY_CLASS :: Ability_Class {
    type = .None,
    sprite = .None,
    attributes = DEFAULT_ATTRIBUTES,
}

get_player_ability_class :: proc(slot: int) -> ^Ability_Class {
    id: Ability_Id
    switch slot {
    case 0: id = .Player_Ability_1
    case 1: id = .Player_Ability_2
    case 2: id = .Player_Ability_3
    case 3: id = .Player_Ability_4
    case 4: id = .Player_Ability_5
    case 5: id = .Player_Ability_6
    }
    return get_ability_class(id)
}

Ability_Type :: enum {
    None,
    Projectile,
    Melee,
}

Ability_Id :: enum u16 {
    None,

    Player_Ability_1,
    Player_Ability_2,
    Player_Ability_3,
    Player_Ability_4,
    Player_Ability_5,
    Player_Ability_6,

    Melee_Weak,
    Melee_Strong,
    Melee_Sword,

    Fireball,
    Icicle,
    Lightning_Ball,
    Boulder,
}

ENTITY_ABILITY_COUNT :: 6

Entity :: struct {
    id: Entity_Id,
    sprite: Sprite_Type,
    body_id: b2.BodyId,
    z: f32,
    type: Entity_Type,
    size: f32,
    health: f32,
    max_health: f32,
    flags: Entity_Flags,
    attributes: Attributes,
    team: Team,
    last_damaged_time: f64,
    abilities: [ENTITY_ABILITY_COUNT]Ability,
    interactable: Entity_Id,
    goal_dir: Vec2f,
    move_time: f16,
    move_cooldown: f16,
    level: f16,
}

Entity_Type :: enum {
    Player,

    Skeleton,
    Imp,
    Death_Knight,
    Orc,
    Caster,

    Projectile,

    Teleporter_Rest,
    Teleporter_Level,

    Door,
    Trigger,

    Hex_Item,
}

ENTITY_ENEMIES : bit_set[Entity_Type] : {
    .Skeleton,
    .Imp,
    .Death_Knight,
    .Orc,
    .Caster,
}

entity_is_enemy :: proc(type: Entity_Type) -> bool {
    result: bool = type in ENTITY_ENEMIES
    return result
}

entity_drops_hex :: proc(type: Entity_Type) -> bool {
    return entity_is_enemy(type)
}

Atlas_Sprite :: struct {
    region: rl.Rectangle,
    offset: Vec2f,
}

Sprite_Type :: enum {
    None,

    Teleporter,
    Door,

    Player,

    Skeleton,
    Imp,
    Death_Knight,
    Orc,
    Ice_Caster,
    Electric_Caster,

    Proj_Small_Light,
    Proj_Small_Dark,
    Proj_Small_Fire,
    Proj_Small_Ice,
    Proj_Small_Wind,
    Proj_Small_Lightning,
}

get_sprite :: #force_inline proc(type: Sprite_Type) -> ^Atlas_Sprite {
    return &game_state.sprites[type]
}

get_hex_sprite_from_attributes :: proc(attributes: Attributes) -> Sprite_Type {
    max_attr: Attribute
    max_val: f16
    for attr in ATTR_GRP_ELEMENTAL {
        val := attributes[attr]
        if val > max_val {
            max_val = val
            max_attr = attr
        }
    }

    result: Sprite_Type
    #partial switch max_attr {
    case .Light:        result = .Proj_Small_Light
    case .Dark:         result = .Proj_Small_Dark
    case .Fire:         result = .Proj_Small_Fire
    case .Ice:          result = .Proj_Small_Ice
    case .Lightning:    result = .Proj_Small_Lightning
    case .Wind:         result = .Proj_Small_Wind
    }
    return result
}

create_entity :: proc(type: Entity_Type) -> (^Entity, Entity_Id) {
    idx := game_state.next_available_entity
    assert(idx < ENTITIES_MAX)
    assert(idx != ENTITY_NULL)

    i := 0
    for {
        game_state.next_available_entity += 1
        entity := &game_state.entities[game_state.next_available_entity]
        if .Alive not_in entity.flags do break
        if game_state.next_available_entity >= ENTITIES_MAX {
            log.errorf("Too many entities!")
            break
        }
    }

    game_state.entity_upper_bound = max(game_state.entity_upper_bound, int(idx) + 1)

    id := Entity_Id(idx)
    entity := &game_state.entities[idx]
    entity^ = {}
    entity.type = type
    entity.flags += {.Alive, .Active}
    entity.id = id
    entity.attributes = DEFAULT_ATTRIBUTES
    entity.last_damaged_time = -999

    if type in ENTITY_ENEMIES {
        game_state.num_enemies += 1
    }

    return entity, id
}

Trigger_Callback :: proc(trigger: Entity_Id, visitor: Entity_Id)
create_trigger :: proc(rect: Rectf, mask: Colcat, callback: Trigger_Callback) -> (^Entity, Entity_Id) {
    entity, id := create_entity(.Trigger)

    pos, size := rect_pos(rect), rect_size(rect)

    body_def := b2.DefaultBodyDef()
    body_def.position = pos + size / 2
    body_def.userData = transmute(rawptr)uint(id)
    entity.body_id = b2.CreateBody(game_state.world_id, body_def)

    shape_def := b2.DefaultShapeDef()
    shape_def.userData = cast(rawptr)callback
    shape_def.isSensor = true
    shape_def.enableSensorEvents = true
    shape_def.filter.categoryBits = colcat_to_bits({.Trigger})
    shape_def.filter.maskBits     = colcat_to_bits(mask)

    _ = b2.CreatePolygonShape(entity.body_id, shape_def, b2.MakeBox(size.x / 2, size.y / 2))
    return entity, id
}

create_door :: proc(position: Vec2f) -> (^Entity, Entity_Id) {
    entity, id := create_entity(.Door)
    entity.sprite = .Door
    entity.z = 0.1

    body_def := b2.DefaultBodyDef()
    body_def.userData = transmute(rawptr)uint(id)
    body_def.position = position
    entity.body_id = b2.CreateBody(game_state.world_id, body_def)

    shape_def := b2.DefaultShapeDef()
    shape_def.filter.categoryBits = colcat_to_bits({.World})

    size :: Vec2f{36, 36}
    _ = b2.CreatePolygonShape(entity.body_id, shape_def, b2.MakeOffsetBox(size.x / 2, size.y / 2, size / 2, b2.MakeRot(0)))
    return entity, id
}

create_enemy :: proc(
    position: Vec2f,
    type: Entity_Type,
    sprite: Sprite_Type,
    max_health: f32,
    size: f32,
    attribute_overrides: Attributes,
    extra_flags: Entity_Flags = {},
    level: f16,
) -> (^Entity, Entity_Id) {
    result, id := create_entity(type)
    result.z = 1
    result.sprite = sprite
    result.flags += {.Has_Health} + extra_flags
    result.max_health = max_health
    result.health = result.max_health
    result.size = size
    result.team = .Enemy
    result.level = level

    result.attributes = DEFAULT_ATTRIBUTES
    for val, attr in attribute_overrides {
        if val > 0 {
            result.attributes[attr] = val
        }
    }

    result.body_id = b2.CreateBody(game_state.world_id, living_entity_body_def(id, position))
    radius := size / 2
    _ = b2.CreateCircleShape(result.body_id, living_entity_shape_def(result.team), {{0, -radius}, radius})
    return result, id
}

create_skeleton :: proc(position: Vec2f, level: f16) -> (^Entity, Entity_Id) {
    entity, id := create_enemy(
        position,
        type = .Skeleton,
        sprite = .Skeleton,
        max_health = 10 * f32(level),
        size = 32,
        attribute_overrides = #partial {
            .Dark = 2.0 * level,
            .Light = 0.3,
            .Haste = 1.5,
        },
        level = level,
    )

    entity.abilities[0].id = .Melee_Weak
    return entity, id
}

create_imp :: proc(position: Vec2f, level: f16) -> (^Entity, Entity_Id) {
    entity, id := create_enemy(
        position,
        type = .Imp,
        sprite = .Imp,
        max_health = 8 * f32(level),
        size = 32,
        attribute_overrides = #partial {
            .Fire = 2.0 * level,
            .Ice = 0.3,
            .Haste = 1.8,
        },
        level = level,
    )

    entity.abilities[0].id = .Melee_Weak
    entity.abilities[1].id = .Fireball
    return entity, id
}

create_death_knight :: proc(position: Vec2f, level: f16) -> (^Entity, Entity_Id) {
    entity, id := create_enemy(
        position,
        type = .Death_Knight,
        sprite = .Death_Knight,
        max_health = 15 * f32(level),
        size = 64,
        attribute_overrides = #partial {
            .Dark = 1.5 * level,
            .Slash = 1.5 * level,
            .Pierce = 1.50 * level,
            .Light = 0.3,
            .Force = 0.5,
            .Haste = 1.4,
        },
        level = level,
    )

    entity.abilities[0].id = .Melee_Sword
    return entity, id
}

create_orc :: proc(position: Vec2f, level: f16) -> (^Entity, Entity_Id) {
    entity, id := create_enemy(
        position,
        type = .Orc,
        sprite = .Orc,
        max_health = 15 * f32(level),
        size = 64,
        attribute_overrides = #partial {
            .Force = 2.0 * level,
            .Wind = 2.0 * level,
            .Pierce = 0.6,
            .Lightning = 0.6,
            .Haste = 1,
        },
        level = level,
    )

    entity.abilities[0].id = .Melee_Strong
    entity.abilities[1].id = .Boulder
    return entity, id
}

create_ice_caster :: proc(position: Vec2f, level: f16) -> (^Entity, Entity_Id) {
    entity, id := create_enemy(
        position,
        type = .Caster,
        sprite = .Ice_Caster,
        max_health = 5 * f32(level),
        size = 32,
        attribute_overrides = #partial {
            .Ice = 3.5 * level,
            .Pierce = 2.0 * level,
            .Fire = 0.2,
            .Haste = 2.0,
        },
        level = level,
    )

    entity.abilities[0].id = .Icicle
    return entity, id
}

create_electric_caster :: proc(position: Vec2f, level: f16) -> (^Entity, Entity_Id) {
    entity, id := create_enemy(
        position,
        type = .Caster,
        sprite = .Electric_Caster,
        max_health = 5 * f32(level),
        size = 32,
        attribute_overrides = #partial {
            .Lightning = 3.5 * level,
            .Light = 2.0 * level,
            .Wind = 0.4,
            .Dark = 0.4,
            .Haste = 2.0,
        },
        level = level,
    )

    entity.abilities[0].id = .Lightning_Ball
    return entity, id
}

create_projectile :: proc(position: Vec2f, velocity: Vec2f, radius: f32, team: Team, hurts_team: Team) -> (^Entity, Entity_Id) {
    entity, id := create_entity(.Projectile)
    entity.z = 1.5

    body_def := b2.DefaultBodyDef()
    body_def.type = .dynamicBody
    body_def.userData = transmute(rawptr)uint(id)
    body_def.position = position
    body_def.linearVelocity = velocity
    body_def.fixedRotation = true
    body_def.isBullet = true
    entity.body_id = b2.CreateBody(game_state.world_id, body_def)

    shape_def := b2.DefaultShapeDef()
    shape_def.filter.categoryBits = colcat_to_bits({.Entity_Projectile})
    shape_def.filter.maskBits     = colcat_to_bits({.World} + colcat_from_team(hurts_team))
    shape_def.enableContactEvents = true
    shape_def.enableHitEvents = true
    _ = b2.CreateCircleShape(entity.body_id, shape_def, b2.Circle{Vec2f{}, radius})
    entity.team = team
    return entity, id
}

create_teleporter :: proc(type: Entity_Type, position: Vec2f) -> (^Entity, Entity_Id) {
    assert(type == .Teleporter_Rest || type == .Teleporter_Level)
    entity, id := create_entity(type)

    body_def := b2.DefaultBodyDef()
    body_def.position = position
    body_def.userData = transmute(rawptr)uint(id)
    entity.body_id = b2.CreateBody(game_state.world_id, body_def)

    shape_def := b2.DefaultShapeDef()
    shape_def.isSensor = true
    shape_def.enableSensorEvents = true
    shape_def.filter.categoryBits = colcat_to_bits({.Teleporter})
    shape_def.filter.maskBits     = colcat_to_bits({.Entity_Friendly})
    radius :: 24
    s := b2.CreateCircleShape(entity.body_id, shape_def, b2.Circle{TILE_SIZE, radius})

    entity.sprite = .Teleporter
    return entity, id
}

create_hex_item :: proc(pos: Vec2f, attributes: Attributes) -> (^Entity, Entity_Id) {
    entity, id := create_entity(.Hex_Item)
    body_def := item_body_def(id, pos)
    entity.body_id = b2.CreateBody(game_state.world_id, body_def)
    entity.sprite = get_hex_sprite_from_attributes(attributes)
    entity.attributes = attributes
    entity.z = 0.5
    shape_def := item_shape_def()
    radius :: 8
    s := b2.CreateCircleShape(entity.body_id, shape_def, b2.Circle{radius = radius})
    return entity, id
}

living_entity_body_def :: proc(id: Entity_Id, position: Vec2f) -> b2.BodyDef {
    result := b2.DefaultBodyDef()
    result.type = .dynamicBody
    result.userData = transmute(rawptr)uint(id)
    result.position = position
    result.fixedRotation = true
    return result
}

living_entity_shape_def :: proc(team: Team) -> b2.ShapeDef {
    result := b2.DefaultShapeDef()

    category := colcat_from_team(team)
    result.filter.categoryBits = colcat_to_bits(category)
    result.filter.maskBits     = colcat_to_bits(~{} - {.Entity_Friendly, .Entity_Enemy})
    result.enableSensorEvents = true
    return result
}

item_body_def :: proc(id: Entity_Id, position: Vec2f) -> b2.BodyDef {
    result := b2.DefaultBodyDef()
    result.userData = transmute(rawptr)uint(id)
    result.position = position
    return result
}

item_shape_def :: proc() -> b2.ShapeDef {
    result := b2.DefaultShapeDef()
    result.isSensor = true
    result.enableSensorEvents = true
    result.filter.categoryBits = colcat_to_bits({.Entity_Item})
    result.filter.maskBits     = colcat_to_bits({.Entity_Friendly})
    return result
}

colcat_from_team :: proc(team: Team) -> Colcat {
    result: Colcat
    switch team {
    case .Neutral:  result += {.Entity_Friendly, .Entity_Enemy}
    case .Friendly: result += {.Entity_Friendly}
    case .Enemy:    result += {.Entity_Enemy}
    }
    return result
}

damage_entity :: proc(id: Entity_Id, damage: f32) {
    entity := get_entity(id)
    assert(.Has_Health in entity.flags)
    entity.health -= damage
    entity.last_damaged_time = rl.GetTime()
    if entity.health <= 0 {
        kill_entity(id)
    }
}

get_damage :: proc(src_attributes, damaged_attributes: Attributes, level: f16) -> f32 {
    result: f32 = 1
    for attr in ATTR_GRP_ELEMENTAL + ATTR_GRP_PHYSICAL {
        result *= safe_divide(f32(src_attributes[attr]), f32(damaged_attributes[attr]))
    }
    return result * f32(level)
}

kill_entity :: proc(id: Entity_Id) {
    entity := get_entity(id)
    entity.flags += {.To_Be_Killed}
    if b2.Body_IsValid(entity.body_id) {
        b2.Body_Disable(entity.body_id)
    }

    if entity_drops_hex(entity.type) {
        HEX_DROP_CHANCE :: 0.2

        r := rand_normalized()
        if !game_state.tutorial.got_hex_item || r < HEX_DROP_CHANCE {
            game_state.tutorial.got_hex_item = true
            pos := entity_position(entity)
            create_hex_item(pos, entity.attributes)
        }
    }

    if entity_is_enemy(entity.type) {
        game_state.num_enemies -= 1

        if game_state.boss_room.active {
            game_state.boss_room.enemies_left -= 1
            if game_state.boss_room.enemies_left <= 0 {
                for door in game_state.boss_room.doors {
                    kill_entity(door)
                }
            }
        }
    }
}

get_entity :: proc(id: Entity_Id) -> ^Entity {
    result: ^Entity
    if !entity_null(id) && int(id) < game_state.entity_upper_bound {
        result = &game_state.entities[id]
    } else {
        assert(false, "Bad entity id")
    }
    return result
}

get_entity_id_from_shape :: proc(id: b2.ShapeId) -> Entity_Id {
    body_id := b2.Shape_GetBody(id)
    return get_entity_id(body_id)
}

get_entity_id_from_body :: proc(id: b2.BodyId) -> Entity_Id {
    result := cast(Entity_Id)transmute(uint)b2.Body_GetUserData(id)
    return result
}

get_entity_id :: proc{get_entity_id_from_shape, get_entity_id_from_body}

entity_set_inactive :: proc(id: Entity_Id) {
    entity := get_entity(id)
    entity.flags -= {.Active}
    if b2.Body_IsValid(entity.body_id) {
        b2.Body_Disable(entity.body_id)
    }
}

entity_position_id :: #force_inline proc(id: Entity_Id) -> Vec2f {
    entity := get_entity(id)
    return entity_position(entity)
}

entity_position_ptr :: #force_inline proc(entity: ^Entity) -> Vec2f {
    result: Vec2f
    if b2.Body_IsValid(entity.body_id) {
        result = b2.Body_GetPosition(entity.body_id)
    }
    return result
}

entity_position :: proc {entity_position_id, entity_position_ptr}

entity_set_active :: proc(id: Entity_Id) {
    entity := get_entity(id)
    entity.flags += {.Active}
    if b2.IS_NON_NULL(entity.body_id) {
        b2.Body_Enable(entity.body_id)
    }
}

all_entities :: #force_inline proc() -> []Entity {
    return game_state.entities[ENTITY_ID_MIN:game_state.entity_upper_bound]
}

Tile_Type :: enum u16 {
    Air,
    Wall,
    Floor,
}

Tile :: struct {
    type: Tile_Type,
}

Body_List :: struct {
    id: b2.BodyId,
    next: ^Body_List,
}

Tilemap :: struct {
    pos: Room_Pos,
    occupied: bool,
    id: Tilemap_Id,

    width: int,
    height: int,
    tiles: []Tile,
    bodies: ^Body_List,
    free_bodies: ^Body_List,
}

Direction :: enum { Left, Right, Up, Down, }

ALL_DIRECTIONS : bit_set[Direction] : {.Left, .Right, .Up, .Down,}

direction_opposite :: proc "contextless" (direction: Direction) -> Direction {
    result: Direction = ---
    switch direction {
    case .Left:     result = .Right
    case .Right:    result = .Left
    case .Up:       result = .Down
    case .Down:     result = .Up
    }
    return result
}

direction_vector :: proc(direction: Direction) -> Vec2i {
    result: Vec2i = ---
    switch direction {
    case .Left:     result = {-1,  0}
    case .Right:    result = { 1,  0}
    case .Up:       result = { 0, -1}
    case .Down:     result = { 0,  1}
    }
    return result
}

direction_relative :: #force_inline proc(v: Vec2i, dir: Direction) -> Vec2i {
    return v + direction_vector(dir)
}


Tilemap_Metadata :: struct {
    source_file: string, // TMX
    connections: bit_set[Direction],
    load_proc: proc(tilemap: ^Tilemap),
    prototype: Tilemap,
}

tilemap_create_prototype :: proc(id: Tilemap_Id, allocator: runtime.Allocator) {
    MAPS_DIR :: "data/maps"
    metadata := get_tilemap_metadata(id)
    source_file := fmt.tprintf("{}/{}.tmx", MAPS_DIR, metadata.source_file)
    source, ok := tiled.parse_tmx(source_file, context.temp_allocator, context.temp_allocator)
    assert(source.width == ROOM_SIZE.x)
    assert(source.height == ROOM_SIZE.y)

    tilemap := &metadata.prototype
    tilemap.width = source.width
    tilemap.height = source.height
    tilemap.id = id
    data := source.layer.data.value

    next_id :: proc(data_in: string) -> (id: int, data: string) {
        data = data_in
        done: bool
        for !done && len(data) > 0 {
            c, adv := utf8.decode_rune(data)
            switch c {
            case '0'..='9':
                length: int
                id, _ = strconv.parse_int(data, 10, &length)
                assert(length > 0)
                adv = length
                done = true
            case ',', '\n', ' ':
            case: log.panicf("Unrecognized character in tilemap data: '{}'", c)
            }
            data = data[adv:]
        }
        return
    }

    if tilemap.tiles == nil {
        tilemap.tiles = make([]Tile, tilemap.width * tilemap.height, allocator)
    }
    for row in 0..<tilemap.height {
        for col in 0..<tilemap.width {
            id: int
            id, data = next_id(data)
            type := Tile_Type(id)
            tilemap_set_tile(tilemap, row, col, Tile{type = type})
        }
    }
}

tilemap_init_from_prototype :: proc(id: Tilemap_Id, tilemap: ^Tilemap, allocator: runtime.Allocator) {
    metadata := get_tilemap_metadata(id)
    tilemap.width   = metadata.prototype.width
    tilemap.height  = metadata.prototype.height
    tilemap.tiles   = metadata.prototype.tiles
    tilemap.id      = metadata.prototype.id
    tilemap_create_bodies(tilemap, allocator)
}

tilemap_clear_bodies :: proc(tilemap: ^Tilemap) {
    next: ^Body_List
    for body := tilemap.bodies; body != nil; body = next {
        next = body.next
        if b2.Body_IsValid(body.id) {
            b2.DestroyBody(body.id)
        }
        old_free := tilemap.free_bodies
        tilemap.free_bodies = body
        tilemap.free_bodies.next = old_free
    }

    tilemap.bodies = nil
}

tilemap_create_bodies :: proc(tilemap: ^Tilemap, allocator: runtime.Allocator) {
    tilemap_clear_bodies(tilemap)

    current_row := 0
    current_col := 0

    visited := bit_array.create(tilemap.width * tilemap.height, allocator = context.temp_allocator)
    is_tile_visited :: #force_inline proc(visited: ^bit_array.Bit_Array, tilemap: ^Tilemap, row: int, col: int) -> bool {
        return bit_array.get(visited, col + row * tilemap.height)
    }

    set_tile_visited :: #force_inline proc(visited: ^bit_array.Bit_Array, tilemap: ^Tilemap, row: int, col: int) -> bool {
        return bit_array.set(visited, col + row * tilemap.height)
    }

    tile_matches :: #force_inline proc(visited: ^bit_array.Bit_Array, tilemap: ^Tilemap, type: Tile_Type, row: int, col: int) -> bool {
        return get_tile(tilemap, row, col).type == type && !is_tile_visited(visited, tilemap, row, col)
    }

    for {
        start_type: Tile_Type
        start_row, start_col: int
        find_start: for row in 0..<tilemap.height {
            for col in 0..<tilemap.width {
                tile := get_tile(tilemap, row, col)
                if tile_matches(visited, tilemap, .Wall, row, col) { // NOTE: we might need to add more types later!
                    start_type = tile.type
                    set_tile_visited(visited, tilemap, row, col)
                    start_row, start_col = row, col
                    break find_start
                }
            }
        }
        if start_type == nil do break

        end_col := start_col
        for col in start_col+1..<tilemap.width {
            if tile_matches(visited, tilemap, start_type, start_row, col) {
                end_col += 1
                set_tile_visited(visited, tilemap, start_row, col)
            } else {
                break
            }
        }

        end_row := start_row
        look_for_more: for row in start_row+1..<tilemap.height {
            for col in start_col..<tilemap.width {
                tile := get_tile(tilemap, row, col)
                if !tile_matches(visited, tilemap, start_type, row, col) {
                    break look_for_more
                }
            }

            for col in start_col..<tilemap.width {
                set_tile_visited(visited, tilemap, row, col)
            }

            end_row += 1
        }

        halfsize := Vec2f{f32(end_col - start_col + 1), f32(end_row - start_row + 1)} * TILE_SIZE / 2
        origin := tilemap_origin(tilemap)
        position := origin + Vec2f{f32(start_col), f32(start_row)} * TILE_SIZE + halfsize

        body: ^Body_List
        if tilemap.free_bodies != nil {
            body = tilemap.free_bodies
            tilemap.free_bodies = body.next
        } else {
            body = new(Body_List, allocator)
        }
        body.next = tilemap.bodies
        tilemap.bodies = body

        body_def := b2.DefaultBodyDef()
        body_def.position = position
        body.id = b2.CreateBody(game_state.world_id, body_def)

        shape_def := b2.DefaultShapeDef()
        shape_def.filter.categoryBits = colcat_to_bits({.World})
        _ = b2.CreatePolygonShape(tilemap.bodies.id, shape_def, b2.MakeBox(halfsize.x, halfsize.y))
    }
}

ROOM_DIM :: 20
ROOM_SIZE :: Vec2i {ROOM_DIM, ROOM_DIM}

ROOM_DIM_WORLD :: ROOM_DIM * TILE_DIM
ROOM_SIZE_WORLD :: Vec2f{ROOM_DIM_WORLD, ROOM_DIM * TILE_DIM}

tilemap_origin :: #force_inline proc(tilemap: ^Tilemap) -> Vec2f {
    return room_pos_origin(tilemap.pos)
}

room_pos_origin :: #force_inline proc(room_pos: Room_Pos) -> Vec2f {
    origin_tiles := Vec2i(room_pos) * ROOM_SIZE
    return tile_to_world_pos(origin_tiles.y, origin_tiles.x)
}

room_rect :: #force_inline proc(room_pos: Room_Pos) -> Rectf {
    min := room_pos_origin(room_pos)
    max := min + ROOM_SIZE_WORLD
    return rect_min_max(min, max)
}

room_pos_from_world_pos :: #force_inline proc(world_pos: Vec2f) -> Room_Pos {
    pos := world_pos / ROOM_SIZE_WORLD
    return Room_Pos { int(math.floor(pos.x)), int(math.floor(pos.y)) }
}

TILE_DIM :: 36
TILE_SIZE :: Vec2f { TILE_DIM, TILE_DIM }
tile_to_world_pos :: #force_inline proc(row: int, col: int) -> Vec2f {
    return Vec2f { f32(col) * TILE_SIZE.x, f32(row) * TILE_SIZE.y }
}

world_to_tile_pos :: #force_inline proc(pos: Vec2f) -> (row: int, col: int) {
    return int(pos.y / TILE_SIZE.y), int(pos.x / TILE_SIZE.x)
}

get_tile_local :: proc(tilemap: ^Tilemap, row: int, col: int) -> Tile {
    result: Tile
    assert(tilemap != nil)
    assert(tilemap.tiles != nil)
    if row >= 0 && row < tilemap.height &&
       col >= 0 && col < tilemap.width
    {
        #no_bounds_check result = tilemap.tiles[col + tilemap.width * row]
    }
    return result
}

get_tile_global :: proc(row: int, col: int) -> Tile {
    pos := Room_Pos(Vec2i { col, row } / ROOM_SIZE)
    result: Tile
    tilemap, ok := get_tilemap(pos)
    if ok {
        result = get_tile_local(tilemap, row, col)
    }
    return result
}

get_tile :: proc{get_tile_global, get_tile_local}

tilemap_set_tile :: proc(tilemap: ^Tilemap, row: int, col: int, tile: Tile) {
    assert(tilemap != nil)
    assert(tilemap.tiles != nil)
    if row >= 0 && row < tilemap.height && col >= 0 && col < tilemap.width {
        #no_bounds_check tilemap.tiles[col + tilemap.width * row] = tile
    }
}

get_tile_region :: proc(tileset: ^tiled.Tile_Set, type: Tile_Type) -> rl.Rectangle {
    id := int(type) - 1
    result: rl.Rectangle
    if id >= 0 && id < tileset.tilecount {
        pos := Vec2f{f32(tileset.tilewidth * (id % tileset.columns)), f32(tileset.tileheight * (id / tileset.columns))}
        result = { pos.x, pos.y, f32(tileset.tilewidth), f32(tileset.tileheight) }
    }
    return result
}

// NOTE: must be power of 2!
GAME_WORLD_MAX_TILEMAPS :: 128
Game_World :: struct {
    arena: mem.Arena,
    tilemaps: [GAME_WORLD_MAX_TILEMAPS]Tilemap,
    occupied_count: int,
    room_span: Recti,
    minimap_texture: rl.RenderTexture2D,
}

MINIMAP_WIDTH, MINIMAP_HEIGHT :: 156, 156
MINIMAP_ROOM_AREA   :: Vec2f{12, 12}
MINIMAP_ROOM_SIZE   :: Vec2f{6, 6}
MINIMAP_ROOM_MARGIN :: Vec2f{6, 6}
MINIMAP_SIZE        :: Vec2f{MINIMAP_WIDTH, MINIMAP_HEIGHT}

render_minimap :: proc(world: ^Game_World) {
    rl.BeginTextureMode(world.minimap_texture)
    defer rl.EndTextureMode()

    margin :: Vec2f{4, 4}
    minimap_size :: MINIMAP_SIZE
    rl.ClearBackground(rl.BLACK)
    rl.DrawRectangleV(margin, minimap_size - margin * 2, rl.WHITE)

    game_state.mapped_rooms[game_state.current_room] = true
    if tilemap, ok := get_tilemap(game_state.current_room); ok {
        metadata := get_tilemap_metadata(tilemap.id)
        for dir in metadata.connections {
            pos := direction_relative(game_state.current_room, dir)
            game_state.mapped_rooms[pos] = true
        }
    }

    draw_tilemap :: proc(room_pos: Room_Pos) {
        room_area :: MINIMAP_ROOM_AREA
        room_size :: MINIMAP_ROOM_SIZE
        room_margin :: MINIMAP_ROOM_MARGIN
        offset := minimap_size / 2 - room_area / 2
        conn_length, conn_width :: 3, 4

        if tilemap, ok := get_tilemap(room_pos); ok {
            position := Vec2f{f32(room_pos.x), f32(-room_pos.y)} * room_area + offset + room_margin
            metadata := get_tilemap_metadata(tilemap.id)

            room_color: rl.Color
            if room_pos == game_state.current_room {
                room_color = rl.GREEN
            } else if is_boss_room(tilemap.id) {
                room_color = rl.RED
            } else if is_teleporter_room(tilemap.id) {
                room_color = rl.BLUE
            } else {
                room_color = rl.BLACK
            }

            rl.DrawRectangleV(position, room_size, room_color)

            center := position + room_size / 2
            for dir in metadata.connections {
                pos: Vec2f = ---
                size: Vec2f = ---
                switch dir {
                case .Left:
                    rl.DrawRectangleV(center + Vec2f{-room_size.x/2 - conn_length,  -conn_width/2}, Vec2f{conn_length, conn_width}, rl.BLACK)
                case .Right:
                    rl.DrawRectangleV(center + Vec2f{room_size.x/2,  -conn_width/2}, Vec2f{conn_length, conn_width}, rl.BLACK)
                case .Up:
                    rl.DrawRectangleV(center + Vec2f{-conn_width/2,   room_size.y/2}, Vec2f{conn_width, conn_length}, rl.BLACK)
                case .Down:
                    rl.DrawRectangleV(center + Vec2f{-conn_width/2,  -room_size.y/2 - conn_length}, Vec2f{conn_width, conn_length}, rl.BLACK)
                }
            }
        }
    }

    if .Full_Minimap in game_state.debug_toggles {
        for y in world.room_span.y_min..=world.room_span.y_max {
            for x in world.room_span.x_min..=world.room_span.x_max {
                draw_tilemap(Room_Pos{x, y})
            }
        }
    } else {
        for room_pos in game_state.mapped_rooms {
            draw_tilemap(room_pos)
        }
    }
}

WORLD_DIM :: 12
WORLD_BOUNDS :: Recti { -WORLD_DIM / 2, -WORLD_DIM / 2, WORLD_DIM / 2, WORLD_DIM / 2 }

generate_test_world :: proc() {
    allocator := mem.arena_allocator(&game_state.world.arena)
    world := &game_state.world
    start := Room_Pos{WORLD_BOUNDS.x_min + 1, WORLD_BOUNDS.y_min + 1}
    current := start
    for &entries in game_state.tilemap_metadata {
        for &metadata in entries {
            tilemap := get_new_tilemap(current)
            tilemap_init_from_prototype(metadata.prototype.id, tilemap, allocator)
            if metadata.load_proc != nil {
                metadata.load_proc(tilemap)
            }
            current.x += 1
            if current.x > WORLD_BOUNDS.x_max - 1 {
                current.x = start.x
                current.y += 1
            }
        }
    }
    world.room_span = rect_min_max(start, current)
    render_minimap(world)
}

generate_world :: proc(starting_room: Room_Pos) {
    world := &game_state.world
    allocator := mem.arena_allocator(&game_state.world.arena)

    Filled_Rooms :: struct {
        set: map[Room_Pos]bool,
        keys: [dynamic]Room_Pos,
    }

    filled_rooms: Filled_Rooms
    filled_rooms.set = make(map[Room_Pos]bool, allocator = context.temp_allocator)
    filled_rooms.keys = make([dynamic]Room_Pos, allocator = context.temp_allocator)
    bag := bit_array.create(len(filled_rooms.keys), allocator = context.temp_allocator)
    in_bag := 0

    is_room_filled :: proc(filled_rooms: ^Filled_Rooms, pos: Room_Pos) -> bool {
        return pos in filled_rooms.set
    }

    set_room_filled :: proc(filled_rooms: ^Filled_Rooms, world: ^Game_World, pos: Room_Pos) {
        if !is_room_filled(filled_rooms, pos) {
            filled_rooms.set[pos] = true
            append(&filled_rooms.keys, pos)
            world.room_span = rect_expand(world.room_span, pos)
        }
    }

    tries := 0
    for {
        valid_world := true
        free_all(allocator)
        for &tilemap in world.tilemaps {
            tilemap_clear_bodies(&tilemap)
            mem.zero_item(&tilemap)
        }
        clear(&filled_rooms.set)
        clear(&filled_rooms.keys)

        rooms_to_generate :: 10
        set_room_filled(&filled_rooms, world, starting_room)

        current_room := starting_room + Room_Pos{0, -1}
        set_room_filled(&filled_rooms, world, current_room)

        generated := 0
        for generated < rooms_to_generate {
            dir: Direction
            value := rl.GetRandomValue(0, i32(len(Direction)-1))
            dir = Direction(value)
            next := current_room + direction_vector(dir)
            // NOTE: going into the starting room can cause some rooms to become unreachable.
            if next != starting_room &&
               rect_contains_point(WORLD_BOUNDS, next)
            {
                if _, ok := filled_rooms.set[next]; !ok {
                    set_room_filled(&filled_rooms, world, next)
                    generated += 1
                }
                current_room = next
            }
        }

        { // Initial tilemap
            tilemap, ok := get_new_tilemap(starting_room)
            assert(ok)
            tilemap_init_from_prototype(get_special_tilemap(.Start), tilemap, allocator)
        }

        // Normal rooms
        for pos in filled_rooms.set {
            if tilemap, ok := get_new_tilemap(pos); ok {
                connections: bit_set[Direction]
                for dir in Direction {
                    adj := direction_relative(pos, dir)
                    if adj_tilemap, has := get_tilemap(adj); has {
                        adj_meta := get_tilemap_metadata(adj_tilemap.id)
                        if direction_opposite(dir) in adj_meta.connections {
                            connections += {dir}
                        }
                    } else if _, filled := filled_rooms.set[adj]; filled {
                        connections += {dir}
                    }
                }
                id := get_tilemap_with_connections(connections)
                if id != TILEMAP_ID_NULL {
                    tilemap_init_from_prototype(id, tilemap, allocator)
                } else {
                    log.warnf("No room was placed! pos={} connections={}", pos, connections)
                }
            }
        }

        { // Boss Room
            best_score: i32 = -1
            best_pos: Room_Pos
            best_dir: Direction
            for pos in filled_rooms.set {
                viable: bool
                viable_direction: Direction
                if tilemap, ok := get_tilemap(pos); ok {
                    metadata := get_tilemap_metadata(tilemap.id)
                    if tilemap.id.type != .Special {
                        for dir in Direction {
                            adj := direction_relative(pos, dir)
                            adj1 := direction_relative(adj, dir)
                            if rect_contains_point(WORLD_BOUNDS, adj) &&
                            rect_contains_point(WORLD_BOUNDS, adj1) {
                                if _, adj_filled := get_tilemap(adj); !adj_filled {
                                    if _, adj1_filled := get_tilemap(adj1); !adj1_filled {
                                        viable = true
                                        viable_direction = dir
                                        break
                                    }
                                }
                            }
                        }
                    }
                }

                if viable {
                    score := i32(f32(rl.GetRandomValue(0, 1000)) * linalg.distance(Vec2f(pos), Vec2f(starting_room)))
                    if score > best_score {
                        best_score = score
                        best_pos = pos
                        best_dir = viable_direction
                    }
                }
            }

            if best_score == -1 {
                // No boss rooms were placed
                valid_world = false
            } else {
                boss_room := direction_relative(best_pos, best_dir)
                level_end := direction_relative(boss_room, best_dir)

                boss_room_type: Special_Tilemap = ---
                level_end_type: Special_Tilemap = ---
                switch best_dir {
                case .Left:     boss_room_type = .Boss_H
                                level_end_type = .Level_End_Right
                case .Right:    boss_room_type = .Boss_H
                                level_end_type = .Level_End_Left
                case .Up:       boss_room_type = .Boss_V
                                level_end_type = .Level_End_Down
                case .Down:     boss_room_type = .Boss_V
                                level_end_type = .Level_End_Up
                }

                level_end_id := get_special_tilemap(level_end_type)
                boss_room_id := get_special_tilemap(boss_room_type)

                boss_tilemap, boss_tilemap_ok := get_new_tilemap(boss_room)
                assert(boss_tilemap_ok)
                level_end_tilemap, level_end_tilemap_ok := get_new_tilemap(level_end)
                assert(level_end_tilemap_ok)

                set_room_filled(&filled_rooms, world, boss_room)
                set_room_filled(&filled_rooms, world, level_end)
                tilemap_init_from_prototype(boss_room_id, boss_tilemap, allocator)
                tilemap_init_from_prototype(level_end_id, level_end_tilemap, allocator)

                best_room_tilemap, has_best_room := get_tilemap(best_pos)
                assert(has_best_room)

                old_room_metadata := get_tilemap_metadata(best_room_tilemap.id)
                new_room := get_tilemap_with_connections(old_room_metadata.connections + {best_dir})
                tilemap_init_from_prototype(new_room, best_room_tilemap, allocator)
            }
        }

        { // Teleporter rooms
            teleporters_to_create :: 2
            created := 0

            defer {
                bit_array.clear(bag)
                in_bag = 0
            }

            get_teleporter_with_connections :: proc(connections: bit_set[Direction]) -> Tilemap_Id {
                result: Tilemap_Id
                for special in game_state.teleporter_tilemaps {
                    special_metadata := get_tilemap_metadata(get_special_tilemap(special))
                    if special_metadata.connections == connections {
                        result = special_metadata.prototype.id
                    }
                }
                return result
            }

            for created < teleporters_to_create && in_bag < len(filled_rooms.keys) {
                idx := rl.GetRandomValue(0, i32(len(filled_rooms.keys)-1))
                if !bit_array.get(bag, idx) {
                    bit_array.set(bag, idx)
                    in_bag += 1

                    pos := filled_rooms.keys[idx]
                    tilemap := get_tilemap(pos)
                    metadata := get_tilemap_metadata(tilemap.id)

                    if metadata.prototype.id.type != .Special {
                        teleporter := get_teleporter_with_connections(metadata.connections)
                        if teleporter != TILEMAP_ID_NULL {
                            tilemap_init_from_prototype(teleporter, tilemap, allocator)
                            created += 1
                        }
                    }
                }
            }

            for created < teleporters_to_create {
                best_score: i32 = -1
                best_pos: Room_Pos
                best_dir: Direction
                for pos in filled_rooms.set {
                    viable: bool
                    viable_direction: Direction
                    if tilemap, ok := get_tilemap(pos); ok {
                        metadata := get_tilemap_metadata(tilemap.id)
                        if tilemap.id.type != .Special {
                            for dir in Direction {
                                adj := direction_relative(pos, dir)
                                if rect_contains_point(WORLD_BOUNDS, adj) {
                                    if _, adj_filled := get_tilemap(adj); !adj_filled {
                                        viable = true
                                        viable_direction = dir
                                        break
                                    }
                                }
                            }
                        }
                    }

                    if viable {
                        score := rl.GetRandomValue(0, 1000)
                        if score > best_score {
                            best_score = score
                            best_pos = pos
                            best_dir = viable_direction
                        }
                    }
                }

                if best_score > -1 {
                    teleporter := get_teleporter_with_connections({direction_opposite(best_dir)})
                    teleporter_pos := direction_relative(best_pos, best_dir)
                    set_room_filled(&filled_rooms, world, teleporter_pos)

                    tele_tilemap, tele_ok := get_new_tilemap(teleporter_pos)
                    assert(tele_ok)

                    log.debugf("Creating offshoot teleporter")

                    tilemap_init_from_prototype(teleporter, tele_tilemap, allocator)
                    assert(get_tilemap_metadata(tele_tilemap.id).load_proc != nil)

                    best_room_tilemap, has_best_room := get_tilemap(best_pos)
                    assert(has_best_room)

                    old_room_metadata := get_tilemap_metadata(best_room_tilemap.id)
                    new_room := get_tilemap_with_connections(old_room_metadata.connections + {best_dir})
                    tilemap_init_from_prototype(new_room, best_room_tilemap, allocator)
                    created += 1
                } else {
                    break // there were no viable rooms, so give up
                }
            }

            if created < teleporters_to_create {
                if created == 0 {
                    // No teleporters were placed
                    valid_world = false
                } else {
                    log.warnf("Only {} teleporters were created!", created)
                }
            }
        }

        if valid_world {
            log.debugf("World took {} tries to generate", tries + 1)
            break
        }
        if tries >= 100 {
            log.panicf("Failed to generate valid world after 100 tries!")
        }
        tries += 1
    }

    for pos in filled_rooms.set {
        tilemap := get_tilemap(pos)
        metadata := get_tilemap_metadata(tilemap.id)
        if metadata.load_proc != nil {
            metadata.load_proc(tilemap)
        }
    }

    render_minimap(world)

    get_tilemap_with_connections :: proc(connections: bit_set[Direction]) -> Tilemap_Id {
        best_score: i32 = -1
        best_tilemap: Tilemap_Id
        for metadata, idx in game_state.tilemap_metadata[.Random] {
            if metadata.connections == connections {
                score := rl.GetRandomValue(0, bits.I32_MAX)
                if score > best_score {
                    best_score = score
                    best_tilemap = Tilemap_Id{type = .Random, idx = u16(idx)}
                }
            }
        }
        return best_tilemap
    }
}

MAX_ENEMIES :: 20
MAX_SPAWN_WAVE :: 10

spawn_enemies :: proc(count: int, room: Room_Pos) -> bool {
    tilemap, has_room := get_tilemap(room)
    assert(has_room)

    for i in 0..<count {
        tile_pos: Vec2i
        {
            best: Vec2i
            best_score: i32 = -1
            for y in 0..<ROOM_DIM {
                for x in 0..<ROOM_DIM {
                    if get_tile(tilemap, y, x).type == .Floor {
                        dist := linalg.distance(Vec2f(ROOM_SIZE / 2), Vec2f{f32(x), f32(y)})
                        score := i32(f32(rl.GetRandomValue(0, 1000)) / math.sqrt(dist))
                        if score > best_score {
                            best = Vec2i{x, y}
                            best_score = score
                        }
                    }
                }
            }

            if best_score == -1 {
                return false
            } else {
                tile_pos = best
            }
        }

        position := tilemap_origin(tilemap) + tile_to_world_pos(tile_pos.y, tile_pos.x) + TILE_SIZE / 2
        enemy := rand_choice_bit_set(ENTITY_ENEMIES)
        level := game_state.enemy_level

        #partial switch enemy {
        case .Skeleton:         create_skeleton(position, level)
        case .Imp:              create_imp(position, level)
        case .Death_Knight:     create_death_knight(position, level)
        case .Orc:              create_orc(position, level)
        case .Caster:
            if rl.GetRandomValue(0, 1) == 0 {
                create_ice_caster(position, level)
            } else {
                create_electric_caster(position, level)
            }
        }
    }

    return true
}

spawn_enemy_wave :: proc() {
    enemies_to_spawn := clamp(MAX_ENEMIES - game_state.num_enemies, 0, MAX_SPAWN_WAVE)
    world := &game_state.world
    for i in 0..<enemies_to_spawn {
        room: Room_Pos
        {
            best: Room_Pos
            best_score: i32 = -1
            for y in world.room_span.y_min..<world.room_span.y_max {
                for x in world.room_span.x_min..<world.room_span.x_max {
                    pos := Room_Pos{x, y}
                    if pos != game_state.current_room {
                        if tilemap, ok := get_tilemap(pos); ok {
                            viable: bool = true
                            if tilemap.id.type == .Special {
                                special_tilemap := cast(Special_Tilemap)tilemap.id.idx
                                switch special_tilemap {
                                case .Start,
                                    .LR_Hall_Teleporter,
                                    .UD_Hall_Teleporter,
                                    .End_Left_Teleporter,
                                    .End_Right_Teleporter,
                                    .End_Up_Teleporter,
                                    .End_Down_Teleporter:
                                    viable = true

                                case .Boss_H,
                                    .Boss_V,
                                    .Level_End_Left,
                                    .Level_End_Right,
                                    .Level_End_Up,
                                    .Level_End_Down:
                                    viable = false
                                }
                            }

                            if viable {
                                score := rl.GetRandomValue(0, bits.I32_MAX)
                                if score > best_score {
                                    best = pos
                                    best_score = score
                                }
                            }
                        }
                    }
                }
            }

            if best_score == -1 {
                log.warnf("Could not span wave: No viable room for enemies!")
                break
            } else {
                room = best
            }
        }

        if !spawn_enemies(1, room) do continue
    }

    log.debugf("Created {} enemies", enemies_to_spawn)
}

room_pos_index :: #force_inline proc(room_pos: Room_Pos) -> int {
    return (room_pos.x ~ room_pos.y) & (GAME_WORLD_MAX_TILEMAPS - 1)
}

get_new_tilemap :: proc(room_pos: Room_Pos) -> (result: ^Tilemap, ok: bool) #optional_ok {
    world := &game_state.world
    index := room_pos_index(room_pos)
    i := index
    loop: for {
        tilemap := &world.tilemaps[i]
        if !tilemap.occupied {
            tilemap.occupied = true
            tilemap.pos = room_pos
            world.occupied_count += 1

            result = tilemap
            ok = true
            return
        } else if tilemap.pos == room_pos {
            return
        }

        i += 1
        switch i {
        case GAME_WORLD_MAX_TILEMAPS: i = 0
        case index: break loop
        }
    }
    log.panicf("Out of tilemaps!")
}

get_tilemap :: proc(room_pos: Room_Pos) -> (result: ^Tilemap, ok: bool) #optional_ok {
    world := &game_state.world
    index := room_pos_index(room_pos)
    i := index
    loop: for {
        tilemap := &world.tilemaps[i]
        if !tilemap.occupied {
            return
        } else if tilemap.pos == room_pos {
            result = tilemap
            ok = true
            return
        }

        i += 1
        switch i {
        case GAME_WORLD_MAX_TILEMAPS: i = 0
        case index: break loop
        }
    }
    log.panicf("Out of tilemaps!")
}

safe_divide_zero_scalar :: #force_inline proc(p, q: $T) -> T {
    return q == 0 ? T{} : p / q
}

safe_divide_n_scalar :: #force_inline proc(p, q, n: $T) {
    return q == 0 ? n : p / q
}

safe_divide_zero_vector :: #force_inline proc(p: $V/[$N]$T, q: T) -> V {
    return q == 0 ? V{} : p / q
}

safe_divide_n_vector :: #force_inline proc(p: $V/[$N]$T, q: T, n: V) -> V {
    return q == 0 ? n : p / q
}

safe_divide :: proc {
safe_divide_zero_scalar,
safe_divide_n_scalar,
safe_divide_zero_vector,
safe_divide_n_vector,
}

square :: #force_inline proc(n: $T) -> T {
    return n * n
}

Rectf :: struct {
    x_min, y_min, x_max, y_max: f32
}

rectf_pos_size :: #force_inline proc(pos: Vec2f, size: Vec2f) -> Rectf {
    return Rectf { pos.x, pos.y, pos.x + size.x, pos.y + size.y }
}

rectf_min_max :: #force_inline proc(min: Vec2f, max: Vec2f) -> Rectf {
    return Rectf { min.x, min.y, max.x, max.y }
}

rect_to_rl_rect :: #force_inline proc(rect: Rectf) -> rl.Rectangle {
    return rl.Rectangle { rect.x_min, rect.y_min, rect.x_max - rect.x_min, rect.y_max - rect.y_min }
}

rectf_contains_point :: #force_inline proc(rect: Rectf, pos: Vec2f) -> bool {
    return pos.x >= rect.x_min && pos.x <= rect.x_max &&
           pos.y >= rect.y_min && pos.y <= rect.y_max
}

rect_pos :: #force_inline proc(rect: Rectf) -> Vec2f {
    return Vec2f{rect.x_min, rect.y_min}
}

rect_size :: #force_inline proc(rect: Rectf) -> Vec2f {
    return Vec2f{rect.x_max - rect.x_min, rect.y_max - rect.y_min}
}

rectf_expand :: #force_inline proc(rect: Rectf, pos: $V/[2]$T) -> Rectf {
    result := rect
    result.x_min = min(pos.x, result.x_min)
    result.y_min = min(pos.y, result.y_min)
    result.x_max = max(pos.x, result.x_max)
    result.y_max = max(pos.y, result.y_max)
    return result
}

Recti :: struct {
    x_min, y_min, x_max, y_max: int
}

recti_expand :: #force_inline proc(rect: Recti, pos: $V/[2]$T) -> Recti {
    result := rect
    result.x_min = min(pos.x, result.x_min)
    result.y_min = min(pos.y, result.y_min)
    result.x_max = max(pos.x, result.x_max)
    result.y_max = max(pos.y, result.y_max)
    return result
}

recti_contains_point :: #force_inline proc(rect: Recti, pos: Vec2i) -> bool {
    return pos.x >= rect.x_min && pos.x <= rect.x_max &&
           pos.y >= rect.y_min && pos.y <= rect.y_max
}

recti_pos_size :: #force_inline proc(pos: Vec2i, size: Vec2i) -> Recti {
    return Recti { pos.x, pos.y, pos.x + size.x, pos.y + size.y }
}

recti_min_max :: #force_inline proc(min: Vec2i, max: Vec2i) -> Recti {
    return Recti { min.x, min.y, max.x, max.y }
}

rect_expand :: proc{rectf_expand, recti_expand}
rect_contains_point :: proc{rectf_contains_point, recti_contains_point}
rect_pos_size :: proc{rectf_pos_size, recti_pos_size}
rect_min_max :: proc{rectf_min_max, recti_min_max}

Debug_Draw_Command :: union {
    Debug_Draw_Rectangle,
}

Debug_Draw_Rectangle :: struct {
    position: Vec2f,
    size: Vec2f,
    color: Color,
}

DEBUG_DRAW_COMMANDS_MAX :: 64
Debug_Draw_Queue :: struct {
    commands: [DEBUG_DRAW_COMMANDS_MAX]Debug_Draw_Command,
    idx: int,
    count: int,
}

dbg_draw_queue: Debug_Draw_Queue

dbg_push_command :: proc(cmd: Debug_Draw_Command) {
    dbg_draw_queue.commands[dbg_draw_queue.idx] = cmd

    if dbg_draw_queue.count < DEBUG_DRAW_COMMANDS_MAX {
        dbg_draw_queue.count += 1
    }

    dbg_draw_queue.idx += 1
    if dbg_draw_queue.idx >= DEBUG_DRAW_COMMANDS_MAX {
        dbg_draw_queue.idx = 0
    }
}

dbg_draw_rectangle :: proc(position: Vec2f, size: Vec2f, color: Color) {
    dbg_push_command(Debug_Draw_Rectangle{position, size, color})
}

dbg_execute_commands :: proc() {
    for i in 0..<dbg_draw_queue.count {
        cmd := &dbg_draw_queue.commands[i]
        switch v in cmd {
        case Debug_Draw_Rectangle:
            rl.DrawRectangleV(v.position, v.size, v.color)
        }
    }
    dbg_draw_queue.count = 0
    dbg_draw_queue.idx = 0
}

Debug_Toggle :: enum u16 {
    Box2D,
    Info,
    Noclip,
    Layout_Debugger,
    Full_Minimap,
    Godmode,
}

Debug_Toggles :: distinct bit_set[Debug_Toggle; u16]

Command_List :: struct {
    next: ^Command_List,
    data: Command,
}

Command_Queue :: struct {
    head: ^Command_List,
    tail: ^Command_List,
}

push_command :: proc(variant: Command, allocator: runtime.Allocator = context.temp_allocator) {
    command := new(Command_List, allocator)
    command.data = variant
    queue := &game_state.command_queue

    if queue.tail == nil {
        queue.head = command
        queue.tail = command
    } else {
        queue.tail.next = command
        queue.tail = command
    }
}

command_list_iter :: proc(head_ptr: ^^Command_List) -> (result: ^Command, ok: bool) {
    assert(head_ptr != nil)
    head := head_ptr^
    if head != nil {
        result = &head.data
        head_ptr^ = head.next
        ok = true
    }
    return
}

Command_Simple :: enum {
    Use_Ability,
    Interact,
    Merge_Abilities,
    Drop,
}

Cmd_Select_Ability :: struct {
    slot: int,
}

Command :: union {
    Command_Simple,
    Cmd_Select_Ability,
}

Game_Stage :: enum {
    None,

    Title,
    Dungeon,
    Rest,
    Level_Transition,
}

change_stage :: proc(stage: Game_Stage) {
    game_state.next_stage = stage
}

Game_State :: struct {
    initialized: bool,
    options: shared.Options,

    entities: [ENTITIES_MAX]Entity,
    entity_upper_bound: int,
    next_available_entity: Entity_Id,
    num_enemies: int,
    enemy_level: f16,
    mapped_rooms: map[Room_Pos]bool,

    stage: Game_Stage,
    next_stage: Game_Stage,

    abilities: [Ability_Id]Ability_Class,
    ability_count: int,

    world_id: b2.WorldId,
    debug_draw: b2.DebugDraw,
    debug_toggles: Debug_Toggles,

    world: Game_World,
    camera: rl.Camera2D,
    current_room: Room_Pos,
    room_changed: bool,

    atlas: rl.Texture2D,
    sprites: [Sprite_Type]Atlas_Sprite,

    tile_atlas: rl.Texture2D,
    tileset: ^tiled.Tile_Set,
    tilemap_metadata: [Tilemap_Type][]Tilemap_Metadata,
    teleporter_tilemaps: []Special_Tilemap,
    layout: lt.UI_Layout,
    layout_renderer: lt.Renderer,
    text_line_spacing: i32,
    font: Font,
    font_large: Font,
    seed: int,

    player: Entity_Id,
    player_selected_ability: int,
    player_input: Vec2f,
    command_queue: Command_Queue,

    tutorial: Tutorial_State,
    rest: Rest_State,
    boss_room: Boss_Room_State,

    running: bool,
}

Rest_State :: struct {
    selected: bit_set[0..<ENTITY_ABILITY_COUNT],
    result_sprite: Sprite_Type,
    result_attributes: Attributes,
}

Tutorial_State :: struct {
    skeleton_spawned: bool,
    got_hex_item: bool,
}

Boss_Room_State :: struct {
    active: bool,
    enemies_left: int,
    doors: [4]Entity_Id,
}

Tilemap_Type :: enum u8 {
    None,
    Special,
    Random,
}

Tilemap_Id :: struct {
    type: Tilemap_Type,
    idx: u16,
}

TILEMAP_ID_NULL :: Tilemap_Id{}

TILE_META_MIN :: 1

Special_Tilemap :: enum u16 {
    Start,
    LR_Hall_Teleporter,
    UD_Hall_Teleporter,
    End_Left_Teleporter,
    End_Right_Teleporter,
    End_Up_Teleporter,
    End_Down_Teleporter,
    Boss_H,
    Boss_V,
    Level_End_Left,
    Level_End_Right,
    Level_End_Up,
    Level_End_Down,
}

get_tilemap_metadata :: #force_inline proc(id: Tilemap_Id) -> ^Tilemap_Metadata {
    result := &game_state.tilemap_metadata[id.type][id.idx]
    return result
}

get_special_tilemap :: #force_inline proc(id: Special_Tilemap) -> Tilemap_Id {
    id := Tilemap_Id { type = .Special, idx = u16(id) }
    return id
}

get_random_tilemap :: #force_inline proc() -> Tilemap_Id {
    idx := rl.GetRandomValue(0, i32(len(game_state.tilemap_metadata[.Random])-1))
    id := Tilemap_Id { type = .Random, idx = u16(idx) }
    return id
}

is_boss_room :: proc(id: Tilemap_Id) -> bool {
    result: bool
    if id.type == .Special {
        #partial switch Special_Tilemap(id.idx) {
        case .Boss_H, .Boss_V: result = true
        }
    }
    return result
}

is_teleporter_room :: proc(id: Tilemap_Id) -> bool {
    result: bool
    if id.type == .Special {
        #partial switch Special_Tilemap(id.idx) {
        case .LR_Hall_Teleporter, .UD_Hall_Teleporter,
             .End_Left_Teleporter, .End_Right_Teleporter,
             .End_Up_Teleporter, .End_Down_Teleporter: result = true
        }
    }
    return result
}

WINDOW_WIDTH, WINDOW_HEIGHT :: 720, 720

game_state: ^Game_State

stage_dungeon_init :: proc() {
    //
    // World
    //

    world_def := b2.DefaultWorldDef()
    world_def.gravity = {}
    game_state.world_id = b2.CreateWorld(world_def)
    game_state.camera.zoom = 1
    game_state.world.minimap_texture = rl.LoadRenderTexture(MINIMAP_WIDTH, MINIMAP_HEIGHT)

    if !game_state.options.test_world {
        game_state.current_room = Room_Pos{0, WORLD_BOUNDS.y_max * 3 / 4}
        generate_world(game_state.current_room)
    } else {
        game_state.current_room = Room_Pos{WORLD_BOUNDS.x_min + 1 ,WORLD_BOUNDS.y_min + 1}
        generate_test_world()
    }

    room_origin := room_pos_origin(game_state.current_room)

    //
    // Entities
    //

    {
        player, player_id := create_entity(.Player)
        player.z = 1.1
        player.sprite = .Player
        player.flags += {.Has_Health}
        player.max_health = 30
        player.health = player.max_health
        player.size = 32
        player.team = .Friendly
        player.abilities[0].id = .Player_Ability_1
        player.abilities[1].id = .Player_Ability_2
        player.abilities[2].id = .Player_Ability_3
        player.abilities[3].id = .Player_Ability_4
        player.abilities[4].id = .Player_Ability_5
        player.abilities[5].id = .Player_Ability_6
        player.attributes[.Haste] = 2.5
        player.level = 1.0

        position := room_origin + tile_to_world_pos(19, 10)
        player.body_id = b2.CreateBody(game_state.world_id, living_entity_body_def(player_id, position))
        _ = b2.CreateCircleShape(player.body_id, living_entity_shape_def(player.team), {center = {0, -16}, radius = 16})

        game_state.player = player_id
    }

    {
        if !game_state.tutorial.skeleton_spawned {
            create_skeleton(room_origin + tile_to_world_pos(3, 10), level = game_state.enemy_level)
            game_state.tutorial.skeleton_spawned = true
        }
    }

    log.debugf("Enemy level: {}", game_state.enemy_level)
    spawn_enemy_wave()
}

stage_dungeon_fini :: proc() {
    b2.DestroyWorld(game_state.world_id)

    for &tilemap in game_state.world.tilemaps {
        tilemap_clear_bodies(&tilemap)
        mem.zero_item(&tilemap)
    }

    allocator := mem.arena_allocator(&game_state.world.arena)
    free_all(allocator)
    for &e in game_state.entities {
        (&e)^ = {}
    }

    game_state.entity_upper_bound = 1
    game_state.next_available_entity = 1
    game_state.num_enemies = 0
    game_state.boss_room = {}
    clear(&game_state.mapped_rooms)
}

stage_rest_init :: proc() {
}

@(export)
game_init :: proc(persistent_memory: []u8, options: shared.Options) {
    persistent_memory_arena: mem.Arena
    mem.arena_init(&persistent_memory_arena, persistent_memory)
    context.allocator = mem.arena_allocator(&persistent_memory_arena)

    game_state = cast(^Game_State)raw_data(persistent_memory)
    if !game_state.initialized {
        game_state = new(Game_State)
        game_state.running = true
        game_state.initialized = true
        game_state.options = options

        rl.InitWindow(WINDOW_WIDTH, WINDOW_HEIGHT, "fusemage")
        rl.SetTargetFPS(60)

        { // This is the "null" entity.
            game_state.entity_upper_bound = 1
            game_state.next_available_entity = 1
        }

        //
        // Sprites
        //

        {
            game_state.atlas = rl.LoadTexture("data/atlas.png")
            assert(rl.IsTextureValid(game_state.atlas))
            game_state.sprites[.Player]                 = { region = { x =    0, y =    0, width =   64, height =   64 }, offset = { -32, -64 } }
            game_state.sprites[.Skeleton]               = { region = { x =   64, y =    0, width =   32, height =   64 }, offset = { -16, -64 } }
            game_state.sprites[.Imp]                    = { region = { x =   96, y =    0, width =   32, height =   64 }, offset = { -16, -64 } }
            game_state.sprites[.Death_Knight]           = { region = { x =  128, y =    0, width =   64, height =   64 }, offset = { -32, -64 } }
            game_state.sprites[.Orc]                    = { region = { x =  192, y =    0, width =   64, height =   64 }, offset = { -32, -64 } }
            game_state.sprites[.Ice_Caster]             = { region = { x =  256, y =    0, width =   64, height =   64 }, offset = { -32, -64 } }
            game_state.sprites[.Electric_Caster]        = { region = { x =  320, y =    0, width =   64, height =   64 }, offset = { -32, -64 } }
            game_state.sprites[.Proj_Small_Light]       = { region = { x =    0, y =   64, width =   16, height =   16 }, offset = {  -8,  -8 } }
            game_state.sprites[.Proj_Small_Dark]        = { region = { x =   16, y =   64, width =   16, height =   16 }, offset = {  -8,  -8 } }
            game_state.sprites[.Proj_Small_Fire]        = { region = { x =    0, y =   80, width =   16, height =   16 }, offset = {  -8,  -8 } }
            game_state.sprites[.Proj_Small_Ice]         = { region = { x =   16, y =   80, width =   16, height =   16 }, offset = {  -8,  -8 } }
            game_state.sprites[.Proj_Small_Wind]        = { region = { x =    0, y =   96, width =   16, height =   16 }, offset = {  -8,  -8 } }
            game_state.sprites[.Proj_Small_Lightning]   = { region = { x =   16, y =   96, width =   16, height =   16 }, offset = {  -8,  -8 } }
            game_state.sprites[.Teleporter]             = { region = { x =    0, y =  128, width =   64, height =   64 }, offset = {   3,   3 } }
            game_state.sprites[.Door]                   = { region = { x =   64, y =  128, width =   36, height =   36 }, offset = {   0,   0 } }

            game_state.tile_atlas = rl.LoadTexture("data/tiles.png")
        }

        //
        // Abilities
        //

        {
            {
                ability := DEFAULT_ABILITY_CLASS
                ability.type = .Projectile
                ability.attributes[.Light] = 2.0
                ability.sprite = get_hex_sprite_from_attributes(ability.attributes)
                game_state.abilities[.Player_Ability_1] = ability
            }

            {
                ability := DEFAULT_ABILITY_CLASS
                ability.type = .Melee
                ability.attributes[.Force] = 3.0
                ability.range = 40
                game_state.abilities[.Melee_Weak] = ability
            }

            {
                ability := DEFAULT_ABILITY_CLASS
                ability.type = .Melee
                ability.attributes[.Force] = 5.0
                ability.range = 40
                ability.attributes[.Agility] = 0.5
                game_state.abilities[.Melee_Strong] = ability
            }

            {
                ability := DEFAULT_ABILITY_CLASS
                ability.type = .Melee
                ability.attributes[.Slash] = 5.0
                ability.range = 60
                ability.attributes[.Agility] = 0.8
                game_state.abilities[.Melee_Sword] = ability
            }

            {
                ability := DEFAULT_ABILITY_CLASS
                ability.type = .Projectile
                ability.sprite = .Proj_Small_Fire
                ability.attributes[.Fire] = 3.0
                ability.attributes[.Agility] = 0.5
                game_state.abilities[.Fireball] = ability
            }

            {
                ability := DEFAULT_ABILITY_CLASS
                ability.type = .Projectile
                ability.sprite = .Proj_Small_Ice
                ability.attributes[.Ice] = 3.0
                ability.attributes[.Pierce] = 2.0
                game_state.abilities[.Icicle] = ability
            }

            {
                ability := DEFAULT_ABILITY_CLASS
                ability.type = .Projectile
                ability.sprite = .Proj_Small_Lightning
                ability.attributes[.Lightning] = 3.0
                ability.attributes[.Agility] = 0.5
                game_state.abilities[.Lightning_Ball] = ability
            }

            {
                ability := DEFAULT_ABILITY_CLASS
                ability.type = .Projectile
                ability.sprite = .Proj_Small_Wind
                ability.attributes[.Force] = 3.0
                ability.attributes[.Agility] = 0.5
                game_state.abilities[.Boulder] = ability
            }
        }

        //
        // Tilemap Data
        //

        {
            if tileset, ok := tiled.parse_tsx("data/tiles.tsx", doc_allocator = context.temp_allocator, result_allocator = context.allocator); ok {
                game_state.tileset = tileset
            } else {
                log.panicf("Failed to load tileset!")
            }

            teleporter_room_load :: proc(tilemap: ^Tilemap) {
                origin := tilemap_origin(tilemap)
                assert(tilemap.id.type == .Special, "Not a teleporter room!")

                offset: Vec2f
                #partial switch cast(Special_Tilemap)tilemap.id.idx {
                case .LR_Hall_Teleporter:       offset = tile_to_world_pos(16, 9)
                case .UD_Hall_Teleporter:       offset = tile_to_world_pos(9, 2)
                case .End_Left_Teleporter:      offset = tile_to_world_pos(9, 9)
                case .End_Right_Teleporter:     offset = tile_to_world_pos(9, 9)
                case .End_Up_Teleporter:        offset = tile_to_world_pos(9, 9)
                case .End_Down_Teleporter:      offset = tile_to_world_pos(9, 9)
                case: assert(false, "Not a teleporter room!")
                }

                pos := origin + offset
                teleporter, id := create_teleporter(.Teleporter_Rest, pos)
            }

            boss_room_load :: proc(tilemap: ^Tilemap) {
                origin := tilemap_origin(tilemap)
                rect := rect_min_max(origin + tile_to_world_pos(2, 2), origin + tile_to_world_pos(18, 18))
                create_trigger(rect, {.Entity_Friendly}, proc(trigger, player: Entity_Id) {
                    if game_state.boss_room.active {
                        return
                    }

                    if player == game_state.player {
                        position := entity_position(trigger)
                        tilemap := get_tilemap(room_pos_from_world_pos(position))
                        origin := tilemap_origin(tilemap)
                        #partial switch Special_Tilemap(tilemap.id.idx) {
                        case .Boss_H:
                            _, game_state.boss_room.doors[0] = create_door(origin + tile_to_world_pos(9,  0))
                            _, game_state.boss_room.doors[1] = create_door(origin + tile_to_world_pos(10, 0))
                            _, game_state.boss_room.doors[2] = create_door(origin + tile_to_world_pos(9,  19))
                            _, game_state.boss_room.doors[3] = create_door(origin + tile_to_world_pos(10, 19))
                        case .Boss_V:
                            _, game_state.boss_room.doors[0] = create_door(origin + tile_to_world_pos(0,  9))
                            _, game_state.boss_room.doors[1] = create_door(origin + tile_to_world_pos(0,  10))
                            _, game_state.boss_room.doors[2] = create_door(origin + tile_to_world_pos(19,  9))
                            _, game_state.boss_room.doors[3] = create_door(origin + tile_to_world_pos(19, 10))
                        }

                        enemies :: 4
                        game_state.boss_room.active = true
                        game_state.boss_room.enemies_left = enemies
                        game_state.enemy_level *= 1.15

                        spawn_enemies(enemies, tilemap.pos)
                    }
                })
            }

            level_end_load :: proc(tilemap: ^Tilemap) {
                row, col: int
                #partial switch Special_Tilemap(tilemap.id.idx) {
                case .Level_End_Left:   row, col =  9,  5
                case .Level_End_Right:  row, col =  9, 13
                case .Level_End_Up:     row, col =  5,  9
                case .Level_End_Down:   row, col = 13,  9
                }

                create_teleporter(.Teleporter_Level, tilemap_origin(tilemap) + tile_to_world_pos(row, col))
            }

            special_tilemaps := [len(Special_Tilemap)]Tilemap_Metadata {
                {source_file = "start",                 connections = {.Up}},
                {source_file = "lr_hall_teleporter",    connections = {.Left, .Right},      load_proc = teleporter_room_load},
                {source_file = "ud_hall_teleporter",    connections = {.Up, .Down},         load_proc = teleporter_room_load},
                {source_file = "end_left_teleporter",   connections = {.Left},              load_proc = teleporter_room_load},
                {source_file = "end_right_teleporter",  connections = {.Right},             load_proc = teleporter_room_load},
                {source_file = "end_up_teleporter",     connections = {.Up},                load_proc = teleporter_room_load},
                {source_file = "end_down_teleporter",   connections = {.Down},              load_proc = teleporter_room_load},
                {source_file = "boss_h",                connections = {.Left, .Right},      load_proc = boss_room_load},
                {source_file = "boss_v",                connections = {.Up, .Down},         load_proc = boss_room_load},
                {source_file = "level_end_left",        connections = {.Left},              load_proc = level_end_load},
                {source_file = "level_end_right",       connections = {.Right},             load_proc = level_end_load},
                {source_file = "level_end_up",          connections = {.Up},                load_proc = level_end_load},
                {source_file = "level_end_down",        connections = {.Down},              load_proc = level_end_load},
            }

            random_tilemaps := [?]Tilemap_Metadata {
                {source_file = "4way_0",    connections = {.Left, .Right, .Up, .Down}},
                {source_file = "udl_0",     connections = {.Up, .Down, .Left}},
                {source_file = "udr_0",     connections = {.Up, .Down, .Right}},
                {source_file = "lru_0",     connections = {.Left, .Right, .Up}},
                {source_file = "lrd_0",     connections = {.Left, .Right, .Down}},
                {source_file = "lr_hall_0", connections = {.Left, .Right}},
                {source_file = "ud_hall_0", connections = {.Up, .Down}},
                {source_file = "ul_0",      connections = {.Up, .Left}},
                {source_file = "ur_0",      connections = {.Up, .Right}},
                {source_file = "dl_0",      connections = {.Down, .Left}},
                {source_file = "dr_0",      connections = {.Down, .Right}},
                {source_file = "end_left",  connections = {.Left}},
                {source_file = "end_right", connections = {.Right}},
                {source_file = "end_up",    connections = {.Up}},
                {source_file = "end_down",  connections = {.Down}},
            }

            teleporter_tilemaps := [?]Special_Tilemap {
                .LR_Hall_Teleporter,
                .UD_Hall_Teleporter,
                .End_Left_Teleporter,
                .End_Right_Teleporter,
                .End_Up_Teleporter,
                .End_Down_Teleporter,
            }

            game_state.tilemap_metadata = {
                .None = { {} },
                .Special = slice.clone(special_tilemaps[:]),
                .Random = slice.clone(random_tilemaps[:]),
            }

            game_state.teleporter_tilemaps = slice.clone(teleporter_tilemaps[:])

            tilemap_memory := make([]u8, 1 * mem.Megabyte)
            mem.arena_init(&game_state.world.arena, tilemap_memory)

            for entries, type in game_state.tilemap_metadata {
                for metadata, idx in entries {
                    if len(metadata.source_file) > 0 {
                        id := Tilemap_Id{type = type, idx = u16(idx)}
                        tilemap_create_prototype(id, context.allocator)
                    }
                }
            }
        }

        //
        // Box2D
        //

        {
            game_state.debug_draw = b2.DefaultDebugDraw()
            game_state.debug_draw.drawShapes = true
            game_state.debug_draw.DrawSolidPolygonFcn = proc "c" (transform: b2.Transform, vertices: [^]Vec2f, vertexCount: i32, radius: f32, color: b2.HexColor, ctx: rawptr) {
                switch vertexCount {
                case 4:
                    pos := vertices[0]
                    size := vertices[2] - pos
                    pos += transform.p
                    rotation := math.acos(transform.q.c)
                    rect := rl.Rectangle{pos.x, pos.y, size.x, size.y}
                    rl.DrawRectanglePro(rect, Vec2f{}, rotation, rl.GetColor(u32(color)))
                }
            }
            game_state.debug_draw.DrawSolidCircleFcn = proc "c" (transform: b2.Transform, radius: f32, color: b2.HexColor, ctx: rawptr) {
                rl.DrawCircleV(transform.p, radius, rl.GetColor(u32(color)))
            }

            b2.SetAssertFcn(proc "c" (condition, file_name: cstring, line_number: i32) -> i32 {
                context = runtime.default_context()
                assert(false, string(condition), loc = runtime.Source_Code_Location { file_path = string(file_name), line = line_number })
                return 0
            })
        }

        //
        // Layout
        //

        {
            game_state.font = {
                rl = rl.GetFontDefault(),
                size = 16,
            }

            game_state.font_large = {
                rl = rl.GetFontDefault(),
                size = 24,
            }

            game_state.layout_renderer = {
                font_measure = proc(data: rawptr, font: lt.Font, text: string, max_size: f32 = 0) -> (width: f32, length: int) {
                    if font != nil {
                        font := (^Font)(font)
                        text := text
                        scaling := font.size / f32(font.rl.baseSize)
                        spacing := max(font.size, 10) / 10
                        for len(text) > 0 && (max_size == 0 || width < max_size) {
                            c, adv := utf8.decode_rune(text)
                            idx := rl.GetGlyphIndex(font.rl, c)

                            width_adv: f32 = ---
                            if font.rl.glyphs[idx].advanceX > 0 {
                                width_adv = f32(font.rl.glyphs[idx].advanceX)
                            } else {
                                width_adv = font.rl.recs[idx].width + f32(font.rl.glyphs[idx].offsetX)
                            }

                            width_adv = width_adv * scaling + spacing
                            width += width_adv

                            length += adv
                            text = text[adv:]
                        }

                    }
                    return
                },
                font_line_spacing = proc(data: rawptr, font: lt.Font) -> f32 {
                    result: f32
                    if font != nil {
                        font := (^Font)(font)
                        result = f32(game_state.text_line_spacing) + font.size
                    }
                    return result
                },
                draw_rectangle = proc(data: rawptr, element_rect: lt.Rectf, clipping_rect: lt.Rectf, color: lt.Color) {
                    rect := rect_to_rl_rect({
                        x_min = max(element_rect.x_min, clipping_rect.x_min),
                        y_min = max(element_rect.y_min, clipping_rect.y_min),
                        x_max = min(element_rect.x_max, clipping_rect.x_max),
                        y_max = min(element_rect.y_max, clipping_rect.y_max),
                    })
                    color := rl.ColorFromNormalized(color)
                    rl.DrawRectangleRec(rect, color)
                },
                draw_text = proc(data: rawptr, font: lt.Font, text: string, pos: lt.Vec2f, clipping_rect: lt.Rectf, color: lt.Color) {
                    if font != nil {
                        font := (^Font)(font)
                        ctext := strings.clone_to_cstring(text, context.temp_allocator)
                        default_font_size :: 10
                        rl.DrawTextEx(font.rl, ctext, pos, font.size, font.size / default_font_size, rl.ColorFromNormalized(color))
                    }
                },
                screen_size = proc(data: rawptr) -> (width, height: f32) {
                    return WINDOW_WIDTH, WINDOW_HEIGHT
                },
                draw_texture = proc(data: rawptr, texture: lt.Texture, pos: lt.Vec2f, clipping_rect: lt.Rectf, tint: lt.Color) {
                    if texture != nil {
                        sprite_type := transmute(Sprite_Type)texture
                        sprite := get_sprite(sprite_type)
                        rl.DrawTextureRec(game_state.atlas, sprite.region, pos, rl.ColorFromNormalized(tint))
                    }
                },
            }
            lt.layout_init(&game_state.layout, &game_state.layout_renderer, 1 * mem.Megabyte)

            game_state.mapped_rooms = make(map[Room_Pos]bool, capacity = WORLD_DIM * WORLD_DIM, allocator = context.allocator)
        }

        game_state.enemy_level = 1.0

        change_stage(.Title)
        // stage_dungeon_init()
        // change_stage(.Dungeon)
    }
    lt.debug_font = &game_state.font
    render_minimap(&game_state.world)
}

get_ability_class :: #force_inline proc(ability: Ability_Id) -> ^Ability_Class {
    return &game_state.abilities[ability]
}

get_ability_cooldown :: proc(ability: Ability_Id) -> f16 {
    ability := get_ability_class(ability)
    result := cast(f16)clamp(safe_divide(f32(1), f32(ability.attributes[.Agility])), math.F16_MIN, math.F16_MAX)
    return result
}

entity_use_ability :: proc(entity: ^Entity, slot: int, direction: Vec2f = {}) {
    ability := &entity.abilities[slot]
    if ability.cooldown > 0 {
        return
    }

    ability_class := game_state.abilities[ability.id]
    attributes := ability_class.attributes
    switch ability_class.type {
    case .None: return
    case .Projectile:
        entity_pos := entity_position(entity)
        projectile_speed := get_projectile_speed(ability_class.attributes)
        velocity := projectile_speed * direction

        radius := get_projectile_size(attributes)
        projectile, id := create_projectile(entity_pos + Vec2f{0, -entity.size / 2}, velocity, radius = radius, team = entity.team, hurts_team = team_opposite(entity.team))
        projectile.sprite = get_hex_sprite_from_attributes(attributes)
        projectile.attributes = attributes
        projectile.level = entity.level
    case .Melee:
        target: Entity_Id
        for &other in all_entities() {
            if other.id == entity.id do continue

            if .Has_Health in other.flags && b2.Body_IsValid(other.body_id) {
                dist2 := linalg.vector_length2(entity_position(&other) - entity_position(entity))
                if dist2 <= square(ability_class.range) {
                    target = other.id
                    break
                }
            }
        }

        if !entity_null(target) {
            target_ent := get_entity(target)
            target_attributes := target_ent.attributes
            damage_entity(target, get_damage(attributes, target_attributes, entity.level))
        }
    }

    ability.cooldown = get_ability_cooldown(ability.id)
}

get_entity_speed :: #force_inline proc(attributes: Attributes) -> f32 {
    return f32(attributes[.Haste]) * 75
}

get_projectile_speed :: #force_inline proc(attributes: Attributes) -> f32 {
    return f32(attributes[.Haste]) * 200
}

get_projectile_size :: #force_inline proc(attributes: Attributes) -> f32 {
    return min(f32(attributes[.Slash]) * 8, 128)
}

get_debug_toggles :: proc() -> Debug_Toggles {
    flags: Debug_Toggles
    for key := rl.KeyboardKey.KP_0; key <= .KP_9; key += rl.KeyboardKey(1) {
        if rl.IsKeyPressed(key) {
            shift := u16(key - rl.KeyboardKey.KP_0)
            if shift < len(Debug_Toggle) {
                toggle := Debug_Toggle(shift)
                flags = Debug_Toggles{toggle}
                game_state.debug_toggles ~= flags
                log.debugf("Toggling: {}", flags)

            }
        }
    }
    return flags
}

stage_dungeon_update :: proc() {
    //
    // Gather keyboard input
    //

    player := get_entity(game_state.player)
    {
        toggles := get_debug_toggles()
        for toggle in toggles {
            on := toggle in game_state.debug_toggles
            switch toggle {
            case .Box2D:
            case .Info:
            case .Noclip:
                shape_array: [1]b2.ShapeId
                shape := b2.Body_GetShapes(player.body_id, shape_array[:])[0]
                filter := b2.Shape_GetFilter(shape)
                @(static) old_haste: f16
                if on {
                    old_haste = player.attributes[.Haste]
                    filter.maskBits &= transmute(u64)(~Colcat{.World})
                    player.attributes[.Haste] = old_haste * 4
                } else {
                    filter.maskBits |= transmute(u64)(Colcat{.World})
                    player.attributes[.Haste] = old_haste == 0 ? 1.0 : old_haste
                }
                b2.Shape_SetFilter(shape, filter)
            case .Layout_Debugger:
            case .Full_Minimap:
                render_minimap(&game_state.world)
            case .Godmode:
                @(static) old_health: f32
                if on {
                    old_health = player.health
                    player.health = math.INF_F32
                } else {
                    player.health = old_health == 0 ? player.max_health : old_health
                }
            }
        }

        if .Alive in player.flags {
            for key := rl.KeyboardKey.ONE; key <= .SIX; key += rl.KeyboardKey(1) {
                if rl.IsKeyPressed(key) {
                    slot := int(key - .ONE)
                    push_command(Cmd_Select_Ability{slot})
                }
            }

            game_state.player_input = Vec2f{}
            if rl.IsKeyDown(.W) do game_state.player_input.y -= 1
            if rl.IsKeyDown(.S) do game_state.player_input.y += 1
            if rl.IsKeyDown(.A) do game_state.player_input.x -= 1
            if rl.IsKeyDown(.D) do game_state.player_input.x += 1

            if rl.IsKeyPressed(.E) {
                push_command(.Interact)
            }

            if rl.IsKeyPressed(.Q) {
                push_command(.Drop)
            }

        } else {
            if rl.IsKeyPressed(.R) {
                game_state.enemy_level = 1.0
                change_stage(.Level_Transition)
            }
        }
    }

    //
    // Handle Commands
    //

    {
        player_pos := entity_position(player)
        for command in command_list_iter(&game_state.command_queue.head) {
            switch v in command {
            case Command_Simple:
                switch v {
                case .Use_Ability:
                    mouse_pos := Vec2f{f32(rl.GetMouseX()), f32(rl.GetMouseY())}
                    v := mouse_pos - (player_pos + Vec2f{0, -player.size / 2} - game_state.camera.target)
                    length := linalg.length(v)
                    direction := safe_divide(v, length, Vec2f{1, 0})
                    entity_use_ability(player, game_state.player_selected_ability, direction)
                case .Interact:
                    if !entity_null(player.interactable) {
                        interactable := get_entity(player.interactable)
                        #partial switch interactable.type {
                        case .Teleporter_Rest:
                            change_stage(.Rest)
                        case .Teleporter_Level:
                            change_stage(.Level_Transition)
                        case .Hex_Item:
                            for i in 0..<ENTITY_ABILITY_COUNT {
                                ability := get_player_ability_class(i)
                                if ability.type == nil {
                                    ability.type = .Projectile
                                    ability.attributes = interactable.attributes
                                    ability.sprite = interactable.sprite
                                    kill_entity(interactable.id)
                                    break
                                }
                            }
                        }
                    }
                case .Merge_Abilities:
                case .Drop:
                    ability := get_player_ability_class(game_state.player_selected_ability)
                    if ability.type != .None {
                        attributes := ability.attributes
                        create_hex_item(player_pos, attributes)
                        ability^ = {}
                    }
                }
            case Cmd_Select_Ability:
                game_state.player_selected_ability = v.slot
            }
        }
        game_state.command_queue.tail = nil
    }

    free_all(context.temp_allocator)

    //
    // Update Entities
    //

    {
        wander :: proc(entity: ^Entity, speed: f32) -> Vec2f {
            result: Vec2f
            if entity.move_time > 0 {
                entity.move_time = f16(f32(entity.move_time) - rl.GetFrameTime())
                result = speed * entity.goal_dir

                buf: [8]b2.ContactData
                contact_data := b2.Body_GetContactData(entity.body_id, buf[:])
                if len(contact_data) > 0 {
                    entity.move_time = 0
                }
            } else if entity.move_cooldown <= 0 {
                angle := rand_normalized() * math.TAU
                dir := Vec2f{math.cos(angle), math.sin(angle)}
                entity.goal_dir = dir
                entity.move_time = f16(rand_normalized() * 3)
                entity.move_cooldown = f16(rand_normalized() * 5)
            } else {
                entity.move_cooldown = f16(f32(entity.move_cooldown) - rl.GetFrameTime())
            }
            return result
        }

        player_pos := entity_position(game_state.player)
        for &entity in all_entities() {
            entity := &entity
            if .Alive not_in entity.flags || .Active not_in entity.flags {
                continue
            }

            speed := get_entity_speed(entity.attributes)
            switch entity.type {
            case .Player:
                player := entity
                input := speed * linalg.normalize0(game_state.player_input)
                b2.Body_SetLinearVelocity(player.body_id, input)
            case .Skeleton, .Imp, .Death_Knight, .Orc, .Caster:
                entity_pos := entity_position(entity)
                entity_room := room_pos_from_world_pos(entity_pos)

                velocity: Vec2f
                if entity_room != game_state.current_room {
                    velocity = wander(entity, speed * 0.5)
                } else {
                    v := player_pos - entity_pos
                    distance := linalg.length(v)
                    direction := safe_divide(v, distance)
                    #partial switch entity.type {
                    case .Skeleton:
                        range :: 32
                        melee_slot :: 0
                        if distance > range {
                            velocity = direction * speed
                        } else {
                            entity_use_ability(entity, melee_slot)
                        }
                    case .Imp:
                        range :: 32
                        melee_slot :: 0
                        fireball_slot :: 1
                        get_closer_range :: TILE_DIM * 5
                        if distance <= range {
                            entity_use_ability(entity, melee_slot)
                        } else if distance >= get_closer_range + 5 {
                            velocity = direction * speed
                        } else if distance <= get_closer_range - 5 {
                            velocity = -direction * speed
                        }

                        entity_use_ability(entity, fireball_slot, direction)
                    case .Death_Knight:
                        range :: 60
                        melee_slot :: 0
                        if distance <= range {
                            entity_use_ability(entity, melee_slot)
                        } else {
                            velocity = direction * speed
                        }
                    case .Orc:
                        range :: 40
                        melee_slot :: 0
                        boulder_slot :: 1
                        get_closer_range :: TILE_DIM * 5
                        if distance <= range {
                            entity_use_ability(entity, melee_slot)
                        } else if distance >= get_closer_range {
                            velocity = direction * speed
                        } else {
                            entity_use_ability(entity, boulder_slot, direction)
                        }
                    case .Caster:
                        range :: TILE_DIM * 8
                        if distance >= range + 5 {
                            velocity = direction * speed
                        } else if distance <= range - 5 {
                            velocity = -direction * speed
                        }

                        hex_slot :: 0
                        entity_use_ability(entity, hex_slot, direction)
                    }
                }

                b2.Body_SetLinearVelocity(entity.body_id, velocity)
            case .Projectile:
            case .Teleporter_Rest:
            case .Teleporter_Level:
            case .Hex_Item:
            case .Door:
            case .Trigger:
            }

            for &ability in entity.abilities {
                ability := &ability
                if ability.cooldown > 0 {
                    ability.cooldown = cast(f16)max(0, f32(ability.cooldown) - rl.GetFrameTime())
                }
            }
        }
    }

    //
    // Step Physics
    //

    {
        SUBSTEP_COUNT :: 4
        b2.World_Step(game_state.world_id, rl.GetFrameTime(), SUBSTEP_COUNT)

        entity_collision :: proc(a, b: Entity_Id, normal: Vec2f) {
            if !entity_null(a) {
                entity_a := get_entity(a)
                #partial switch entity_a.type {
                case .Projectile:
                    kill_entity(a)
                    if !entity_null(b) {
                        entity_b := get_entity(b)
                        if .Has_Health in entity_b.flags {
                            damage_entity(b, get_damage(entity_a.attributes, entity_b.attributes, entity_a.level))
                        }
                    }
                }
            }
        }

        contact_events := b2.World_GetContactEvents(game_state.world_id)
        for i in 0..<contact_events.beginCount {
            event := contact_events.beginEvents[i]
            a := get_entity_id(event.shapeIdA)
            b := get_entity_id(event.shapeIdB)
            entity_collision(a, b,  event.manifold.normal)
            entity_collision(b, a, -event.manifold.normal)
        }

        entity_sensor_event :: proc(sensor_id: Entity_Id, visitor_id: Entity_Id, active: bool) {
            if !entity_null(sensor_id) {
                sensor := get_entity(sensor_id)
                #partial switch sensor.type {
                case .Teleporter_Rest, .Teleporter_Level, .Hex_Item:
                    if !entity_null(visitor_id) {
                        visitor := get_entity(visitor_id)
                        visitor.interactable = active ? sensor_id : ENTITY_NULL
                    }
                case .Trigger:
                    if !entity_null(visitor_id) {
                        buf: [1]b2.ShapeId
                        shape := b2.Body_GetShapes(sensor.body_id, buf[:])[0]
                        callback := cast(Trigger_Callback)b2.Shape_GetUserData(shape)
                        callback(sensor_id, visitor_id)
                    }
                }
            }
        }

        sensor_events := b2.World_GetSensorEvents(game_state.world_id)
        for i in 0..<sensor_events.beginCount {
            event := sensor_events.beginEvents[i]
            sensor_id := get_entity_id(event.sensorShapeId)
            visitor_id := get_entity_id(event.visitorShapeId)
            entity_sensor_event(sensor_id, visitor_id, true)
        }

        for i in 0..<sensor_events.endCount {
            event := sensor_events.endEvents[i]
            sensor_id := get_entity_id(event.sensorShapeId)
            visitor_id := get_entity_id(event.visitorShapeId)
            entity_sensor_event(sensor_id, visitor_id, false)
        }
    }

    game_state.room_changed = false
    player_pos := entity_position(game_state.player)

    //
    // Gameplay Events
    //

    {
        current_room_rect := room_rect(game_state.current_room)
        if !rect_contains_point(current_room_rect, player_pos) {
            game_state.current_room = room_pos_from_world_pos(player_pos)
            game_state.room_changed = true

            spawn_enemy_wave()

            if tilemap, ok := get_tilemap(game_state.current_room); ok {
                if is_boss_room(tilemap.id) {
                    #partial switch Special_Tilemap(tilemap.id.idx) {
                    case .Boss_H:
                    case .Boss_V:
                    }
                }
            }
        }
    }

    //
    // Cull Dead Entities
    //

    {
        for &entity in all_entities() {
            entity := &entity

            if .To_Be_Killed in entity.flags {
                if entity.type != .Player {
                    if b2.Body_IsValid(entity.body_id) {
                        b2.DestroyBody(entity.body_id)
                        entity.body_id = b2.nullBodyId
                    }
                    game_state.next_available_entity = min(entity.id, game_state.next_available_entity)
                }
                entity.flags -= {.Alive, .To_Be_Killed}
            }
        }
    }
}

stage_dungeon_render :: proc() {
    rl.ClearBackground(rl.BLACK)

    current_room_rect := room_rect(game_state.current_room)
    current_room_origin := Vec2f{current_room_rect.x_min, current_room_rect.y_min}
    game_state.camera.target = current_room_origin
    tilemap, ok := get_tilemap(game_state.current_room)
    player := get_entity(game_state.player)
    player_pos := entity_position(player)

    { // Camera Mode
        rl.BeginMode2D(game_state.camera)
        defer rl.EndMode2D()

        if ok {
            for i in 0..<tilemap.height {
                for j in 0..<tilemap.width {
                    tile_info := get_tile(tilemap, i, j)
                    position := tile_to_world_pos(i, j) + current_room_origin
                    region := get_tile_region(game_state.tileset, tile_info.type)
                    rl.DrawTextureRec(game_state.tile_atlas, region, position, rl.WHITE)
                }
            }
        }

        all_entities := all_entities()
        ordered_entities := make([]^Entity, len(all_entities), allocator = context.temp_allocator)
        for &entity, i in all_entities {
            ordered_entities[i] = &entity
        }
        entity_sort :: proc(a: ^Entity, b: ^Entity) -> bool {
            return a.z < b.z
        }
        slice.sort_by(ordered_entities, entity_sort)

        for entity in ordered_entities {
            if .Alive not_in entity.flags || .Active not_in entity.flags {
                continue
            }

            position := entity_position(entity)
            sprite := get_sprite(entity.sprite)
            sprite_position := position + sprite.offset
            rl.DrawTextureRec(game_state.atlas, sprite.region, sprite_position, rl.WHITE)
            color := rl.GREEN
            color.a = 128

            if .Has_Health in entity.flags {
                HEALTH_SHOW_SECONDS :: 5.0
                if rl.GetTime() - entity.last_damaged_time < HEALTH_SHOW_SECONDS {
                    healthbar_size := Vec2f{entity.size, 2}
                    healthbar_pos := position + Vec2f{-healthbar_size.x / 2, 2}
                    health_size := Vec2f{healthbar_size.x * (entity.health / entity.max_health), healthbar_size.y}
                    rl.DrawRectangleV(healthbar_pos, healthbar_size, rl.BLACK)
                    rl.DrawRectangleV(healthbar_pos, health_size, rl.RED)
                }
            }
        }

        if .Box2D in game_state.debug_toggles {
            b2.World_Draw(game_state.world_id, &game_state.debug_draw)
        }

        if !entity_null(player.interactable) {
            interactable := get_entity(player.interactable)
            text: cstring
            INTERACT_KEY :: "[E]"
            #partial switch interactable.type {
            case .Teleporter_Rest:      text = INTERACT_KEY + " Teleport"
            case .Teleporter_Level:     text = INTERACT_KEY + " End Level"
            case .Hex_Item:             text = INTERACT_KEY + " Get Hex"
            case: assert(false, "Not an interactable!")
            }
            font_size :: 12
            text_width := f32(rl.MeasureText(text, font_size))
            pos := player_pos + Vec2f{-text_width / 2, -64}
            rl.DrawText(text, i32(pos.x), i32(pos.y), 12, rl.WHITE)
        }
    }

    { // Minimap
        if game_state.room_changed {
            render_minimap(&game_state.world)
        }
        minimap_pos := Vec2f{WINDOW_WIDTH - MINIMAP_WIDTH, WINDOW_HEIGHT - MINIMAP_HEIGHT}
        rl.DrawTextureV(game_state.world.minimap_texture.texture, minimap_pos, rl.Color{255, 255, 255, 128})
    }

    { // Layout
        defer lt.layout_finish()
        layout_setup()

        lt.ui_font(&game_state.font)
        lt.ui_text_color(lt.COLOR_BLACK)

        {
            lt.ui_next_layout(.Top_To_Bottom)
            lt.ui_next_width(lt.size_fixed(WINDOW_WIDTH))
            lt.ui_next_height(lt.size_fixed(WINDOW_HEIGHT))
            root := lt.ui_elem(id = lt.uiid_new("root"), flags = lt.UI_FLAGS_ALL_MOUSE_EVENTS)

            // Mouse input
            // HACK: this is kind of stupid! but it stops ui clicks from interfering with
            //       gameplay clicks.
            if lt.ui_elem_event(root.id).clicked {
                if .Alive in player.flags {
                    push_command(.Use_Ability)
                }
            }

            {
                lt.ui_width(lt.size_grow())
                lt.ui_height(lt.size_grow())
                { // Screen Top
                    lt.ui_elem()
                }

                { // Screen Middle
                    lt.ui_alignment(lt.alignment(.Center, .Center))

                    lt.ui_next_layout(.Top_To_Bottom)
                    lt.ui_elem()

                    if .Alive not_in player.flags {
                        lt.ui_text_color(lt.COLOR_RED)
                        lt.ui_text_align(.Center)

                        lt.ui_next_font(&game_state.font_large)
                        lt.ui_text("Game Over!")

                        lt.ui_text("Press [R] to restart.")
                    }
                }

                { // Screen Bottom
                    lt.ui_elem()

                    lt.ui_width(lt.size_grow())
                    {
                        lt.ui_next_layout(.Top_To_Bottom)
                        lt.ui_next_alignment(lt.alignment(.Start, .End))
                        lt.ui_next_child_gap(10)
                        lt.ui_next_padding(lt.padding_all(5))
                        lt.ui_elem()

                        {
                            bar_width: f32 = 300
                            bar_height: f32 = 10
                            lt.ui_height(lt.size_fixed(bar_height))

                            lt.ui_next_background_color(lt.COLOR_BLACK)
                            lt.ui_next_width(lt.size_fixed(bar_width))
                            lt.ui_elem()

                            lt.ui_next_background_color(lt.COLOR_RED)
                            lt.ui_next_width(lt.size_fixed(bar_width * player.health / player.max_health))
                            lt.ui_elem_leaf()
                        }

                        {
                            lt.ui_next_layout(.Left_To_Right)
                            lt.ui_next_sizing(lt.size_fit(), lt.size_fit())
                            lt.ui_next_child_gap(4)
                            lt.ui_elem()

                            lt.ui_width(lt.size_fixed(48))
                            lt.ui_height(lt.size_fixed(48))
                            for i in 0..<ENTITY_ABILITY_COUNT {
                                ability := get_player_ability_class(i)
                                if i == game_state.player_selected_ability {
                                    lt.ui_next_background_color(lt.COLOR_WHITE)
                                    lt.ui_next_padding(lt.padding_all(4))
                                    lt.ui_elem()

                                    lt.ui_next_alignment(lt.alignment(.Center, .Center))
                                    lt.ui_next_background_color(lt.COLOR_BLACK)
                                    lt.ui_next_sizing(lt.size_grow(), lt.size_grow())
                                    lt.ui_elem()

                                    ui_next_sprite(ability.sprite)
                                    lt.ui_elem()
                                } else {
                                    lt.ui_next_hot_color(lt.color(0.2, 0.2, 0.2))
                                    lt.ui_next_active_color(lt.color(0.4, 0.4, 0.4))
                                    lt.ui_next_alignment(lt.alignment(.Center, .Center))
                                    lt.ui_next_background_color(lt.COLOR_BLACK)
                                    button := lt.ui_elem(id = lt.uiid_new("selected_ability_{}", i), flags = {.Hoverable, .Left_Clickable})
                                    if lt.ui_elem_event(button.id).clicked {
                                        push_command(Cmd_Select_Ability{slot = i})
                                    }

                                    ui_next_sprite(ability.sprite)
                                    lt.ui_elem()
                                }

                            }
                        }
                    }
                }
            }
        }
    }

    { // Debug Draw
        if .Layout_Debugger in game_state.debug_toggles {
            lt.layout_debugger_frame()
        }

        if .Info in game_state.debug_toggles {
            room_name: string
            if tilemap == nil {
                room_name = "<none>"
            } else {
                room_name = get_tilemap_metadata(tilemap.id).source_file
            }

            rl.DrawText(
                fmt.ctprintf(
                    "FPS: {}\n" +
                    "Current Room: pos={} name={}\n" +
                    "Entities: {}/{}",
                    rl.GetFPS(),
                    game_state.current_room, room_name,
                    game_state.entity_upper_bound, ENTITIES_MAX,
                ),
                0, 0,
                12, rl.GREEN,
            )
        }

        dbg_execute_commands()
    }
}

stage_dungeon_transition :: proc(active: bool) {
}

stage_rest_update :: proc() {
    //
    // Handle KB Input
    //

    {
        toggles := get_debug_toggles()
        for toggle in toggles {
            on := toggle in game_state.debug_toggles
            switch toggle {
            case .Box2D:
            case .Info:
            case .Noclip:
            case .Layout_Debugger:
            case .Full_Minimap:
            case .Godmode:
            }
        }

        if rl.IsKeyPressed(.L) {
            change_stage(.Dungeon)
        }
    }

    //
    // Handle Commands
    //

    {
        for command in command_list_iter(&game_state.command_queue.head) {
            switch v in command {
            case Command_Simple:
                switch v {
                case .Use_Ability:
                case .Interact:
                case .Merge_Abilities:
                    selected := game_state.rest.selected
                    assert(card(selected) > 1)
                    slot_to_replace: int = -1
                    for slot in selected {
                        if slot_to_replace == -1 {
                            slot_to_replace = slot
                        }
                        ability := get_player_ability_class(slot)
                        ability^ = {}
                    }
                    ability := get_player_ability_class(slot_to_replace)
                    ability.attributes = game_state.rest.result_attributes
                    ability.type = .Projectile
                    ability.sprite = game_state.rest.result_sprite

                    game_state.rest.result_attributes = ATTRIBUTES_ZERO
                    game_state.rest.selected = {}
                    game_state.rest.result_sprite = nil
                    game_state.player_selected_ability = slot_to_replace
                case .Drop:
                }
            case Cmd_Select_Ability:
                game_state.player_selected_ability = v.slot
                game_state.rest.selected ~= {v.slot}

                attributes := DEFAULT_ATTRIBUTES
                num_selected := card(game_state.rest.selected)
                for slot in game_state.rest.selected {
                    ability := get_player_ability_class(slot)
                    for val, attr in ability.attributes {
                        attributes[attr] *= val
                        attributes[attr] = max(attributes[attr], 0.25)
                    }
                }

                game_state.rest.result_attributes = attributes
                game_state.rest.result_sprite = num_selected > 0 ? get_hex_sprite_from_attributes(attributes) : nil
            }
        }
        game_state.command_queue.tail = nil
    }

    free_all(context.temp_allocator)
}

stage_rest_render :: proc() {
    rl.ClearBackground(rl.WHITE)

    //
    // Layout
    //

    player := get_entity(game_state.player)
    {
        defer lt.layout_finish()
        layout_setup()

        lt.ui_font(&game_state.font)
        lt.ui_text_color(lt.COLOR_BLACK)

        lt.ui_width(lt.size_grow())
        lt.ui_height(lt.size_grow())
        lt.ui_child_gap(4)
        lt.ui_padding(lt.padding_all(4))

        lt.ui_next_layout(.Left_To_Right)
        lt.ui_next_width(lt.size_fixed(WINDOW_WIDTH))
        lt.ui_next_height(lt.size_fixed(WINDOW_HEIGHT))
        root := lt.ui_elem(id = lt.uiid_new("root"), flags = lt.UI_FLAGS_ALL_MOUSE_EVENTS)

        {
            lt.ui_next_background_color(lt.COLOR_WHITE)
            lt.ui_next_alignment(lt.alignment(.Center, .Center))
            lt.ui_elem()

            lt.ui_next_layout(.Top_To_Bottom)
            lt.ui_next_background_color(lt.COLOR_WHITE)
            lt.ui_next_sizing(lt.size_fit(), lt.size_grow())
            lt.ui_next_child_gap(20)
            lt.ui_elem()

            lt.ui_text_align(.Center)
            lt.ui_alignment(lt.alignment(.Center, .Center))
            BUTTON_SIZE :: 48

            lt.ui_hot_color(lt.COLOR_GRAY)
            lt.ui_active_color(lt.color(0.7, 0.7, 0.7))

            { // Hex Selection
                lt.ui_next_layout(.Top_To_Bottom)
                lt.ui_next_height(lt.size_fit())
                lt.ui_elem()

                {
                    lt.ui_text("Hexes")

                    lt.ui_next_padding(lt.padding_all(0))
                    lt.ui_next_layout(.Left_To_Right)
                    lt.ui_next_sizing(lt.size_fit(), lt.size_fit())
                    lt.ui_elem()

                    for i in 0..<ENTITY_ABILITY_COUNT {
                        ability := get_player_ability_class(i)

                        if ability.type != nil {

                            button: ^lt.UI_Element
                            selected := i in game_state.rest.selected
                            button_id := lt.uiid_new("rest_ability_{}", i)
                            if selected {
                                lt.ui_next_sizing(lt.size_fixed(BUTTON_SIZE), lt.size_fixed(BUTTON_SIZE))
                                lt.ui_next_background_color(lt.COLOR_TRANSPARENT)
                                lt.ui_next_padding(lt.padding_all(4))
                                lt.ui_elem()

                                lt.ui_next_background_color(lt.COLOR_BLACK)
                                lt.ui_next_alignment(lt.alignment(.Center, .Center))
                                button = lt.ui_elem(id = button_id, flags = lt.UI_FLAGS_ALL_MOUSE_EVENTS)

                                ui_next_sprite(ability.sprite)
                                lt.ui_elem()
                            } else {
                                lt.ui_next_sizing(lt.size_fixed(BUTTON_SIZE), lt.size_fixed(BUTTON_SIZE))
                                lt.ui_next_background_color(lt.COLOR_BLACK)
                                lt.ui_next_alignment(lt.alignment(.Center, .Center))
                                button = lt.ui_elem(id = button_id, flags = lt.UI_FLAGS_ALL_MOUSE_EVENTS)

                                ui_next_sprite(ability.sprite)
                                lt.ui_elem()
                            }

                            if lt.ui_elem_event(button_id).clicked {
                                push_command(Cmd_Select_Ability{slot = i})
                            }
                        } else {
                            lt.ui_next_sizing(lt.size_fixed(BUTTON_SIZE), lt.size_fixed(BUTTON_SIZE))
                            lt.ui_next_background_color(lt.color(0.8, 0.8, 0.8))
                            lt.ui_elem()
                        }
                    }
                }
            }

            { // Hex Result
                lt.ui_next_layout(.Top_To_Bottom)
                lt.ui_next_height(lt.size_fit())
                lt.ui_next_child_gap(10)
                lt.ui_elem()

                {
                    lt.ui_text("Result")

                    {
                        lt.ui_next_sizing(lt.size_fixed(BUTTON_SIZE), lt.size_fixed(BUTTON_SIZE))
                        lt.ui_next_background_color(lt.COLOR_BLACK)
                        lt.ui_elem()

                        ui_next_sprite(game_state.rest.result_sprite)
                        lt.ui_elem_leaf()
                    }

                }

                {
                    lt.ui_text_color(lt.COLOR_WHITE)

                    lt.ui_next_width(lt.size_fit())
                    lt.ui_next_padding(lt.padding_all(10))
                    flags: lt.UI_Flags
                    if card(game_state.rest.selected) > 1 {
                        flags =  lt.UI_FLAGS_ALL_MOUSE_EVENTS
                        lt.ui_next_background_color(lt.COLOR_BLACK)
                    } else {
                        lt.ui_next_background_color(lt.COLOR_GRAY)
                    }

                    if lt.button(id = lt.uiid_new("rest_merge"), label = "Merge!", flags = flags).clicked {
                        push_command(.Merge_Abilities)
                    }
                }
            }

            { // Hex Attributes
                lt.ui_next_alignment(lt.alignment(.Center, .Start))
                lt.ui_next_height(lt.size_grow(min = 350))
                lt.ui_elem()

                if card(game_state.rest.selected) > 0 {
                    lt.ui_next_layout(.Top_To_Bottom)
                    lt.ui_next_height(lt.size_fit())
                    lt.ui_elem()

                    lt.ui_text("Attributes")

                    for val, attr in game_state.rest.result_attributes {
                        lt.ui_next_background_color(lt.COLOR_GRAY)
                        lt.ui_next_height(lt.size_fit())
                        lt.ui_elem()

                        lt.ui_next_text_align(.Start)
                        lt.ui_text(fmt.tprintf("{}", attr))

                        lt.ui_next_sizing(lt.size_grow(), lt.size_fit())
                        lt.ui_elem_leaf()

                        lt.ui_next_text_align(.End)
                        lt.ui_text(fmt.tprintf("{:.1f}", val))
                    }
                }
            }

            { // Leave button
                lt.ui_next_height(lt.size_grow())
                lt.ui_next_alignment(lt.alignment(.Center, .End))
                lt.ui_elem()

                lt.ui_text_color(lt.COLOR_WHITE)

                lt.ui_next_padding(lt.padding_all(10))
                lt.ui_next_sizing(lt.size_fit(), lt.size_fit())
                lt.ui_next_background_color(lt.COLOR_BLACK)
                if lt.button(id = lt.uiid_new("rest_leave"), label = "Leave").clicked {
                    change_stage(.Dungeon)
                }
            }
        }
    }

    if .Layout_Debugger in game_state.debug_toggles {
        lt.layout_debugger_frame()
    }
}

stage_rest_transition :: proc(active: bool) {
    if active {
        player := get_entity(game_state.player)
        player.health = min(player.max_health, player.health + player.max_health / 2)
    } else {
        game_state.rest = {}
        interactable := get_entity(game_state.player).interactable

        if !entity_null(interactable) {
            entity := get_entity(interactable)
            #partial switch entity.type {
            case .Teleporter_Rest:  kill_entity(interactable)
            }
        }
    }
}

stage_title_update :: proc() {
    free_all(context.temp_allocator)

    if rl.GetKeyPressed() != .KEY_NULL {
        stage_dungeon_init()
        change_stage(.Dungeon)
    }
}

stage_title_render :: proc() {
    region := get_tile_region(game_state.tileset, .Wall)
    for y in 0..<WINDOW_WIDTH/TILE_DIM {
        for x in 0..<WINDOW_WIDTH/TILE_DIM {
            rl.DrawTextureRec(game_state.tile_atlas, region, Vec2f{f32(x * TILE_DIM), f32(y * TILE_DIM)}, rl.WHITE)
        }
    }

    {
        layout_setup()
        defer lt.layout_finish()

        lt.ui_font(&game_state.font)
        lt.ui_text_color(lt.COLOR_WHITE)

        {
            lt.ui_next_sizing(lt.size_fit(WINDOW_WIDTH), lt.size_fit(WINDOW_HEIGHT))
            lt.ui_next_alignment(lt.alignment(.Center, .Center))
            lt.ui_next_layout(.Top_To_Bottom)
            lt.ui_next_child_gap(10)
            lt.ui_elem()

            lt.ui_text_align(.Center)
            {
                lt.ui_next_font(&game_state.font_large)
                lt.ui_text("fusemage")

                lt.ui_next_text_color(lt.COLOR_GRAY)
                lt.ui_text("Press any key to start")
            }
        }
    }
}

layout_setup :: proc() {
    lt.active_layout = &game_state.layout
    lt.layout_set_mouse_position(f32(rl.GetMouseX()), f32(rl.GetMouseY()))
    actions: lt.UI_Actions
    if rl.IsMouseButtonDown(.LEFT)   do actions += {.Left_Click}
    if rl.IsMouseButtonDown(.MIDDLE) do actions += {.Middle_Click}
    if rl.IsMouseButtonDown(.RIGHT)  do actions += {.Right_Click}
    lt.layout_set_actions(actions)
}

@(export)
game_update :: proc() -> bool {
    if game_state.next_stage != nil {
        switch game_state.stage {
        case .None:
        case .Title:
        case .Dungeon: stage_dungeon_transition(false)
        case .Rest:    stage_rest_transition(false)
        case .Level_Transition:
        }

        game_state.stage = game_state.next_stage

        switch game_state.stage {
        case .None:
        case .Title:
        case .Dungeon:  stage_dungeon_transition(true)
        case .Rest:     stage_rest_transition(true)
        case .Level_Transition:
        }
        game_state.next_stage = nil
    }

    switch game_state.stage {
    case .None:
    case .Dungeon:
        stage_dungeon_update()
    case .Rest:
        stage_rest_update()
    case .Level_Transition:
        stage_dungeon_fini()
        stage_dungeon_init()
        change_stage(.Dungeon)
    case .Title:
        stage_title_update()
    }

    {
        rl.BeginDrawing()
        defer rl.EndDrawing()

        switch game_state.stage {
        case .None:
        case .Dungeon:
            stage_dungeon_render()
        case .Rest:
            stage_rest_render()
        case .Level_Transition:
        case .Title:
                stage_title_render()
        }
    }

    if rl.WindowShouldClose() {
        game_state.running = false
    }
    return game_state.running
}

@(export)
game_reload :: proc() {
}

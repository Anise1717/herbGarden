package seeds
import "core:mem"

Cell :: struct {
	alloc:           mem.Allocator,
	width:           u16,
	height:          u16,
	origin_x:        u16,
	origin_y:        u16,
	z:               i16,
	packed_verticle: bool,
	has_border:      bool,
	x:               [dynamic]u16,
	y:               [dynamic]u16,
	character:       [dynamic]rune,
	foreground:      [dynamic]Color,
	background:      [dynamic]Color,
	dirty:           [dynamic]bool,
}
create_cells :: proc(
	height: u16,
	width: u16,
	org_y: u16,
	org_x: u16,
	layer: i16 = 0,
	allocator := context.allocator,
	pack_verticle: bool = false,
) -> (
	result: Cell,
	err: mem.Allocator_Error,
) {
	if height == 0 || width == 0 {
		err = .Invalid_Argument
		return
	}

	result.origin_x = org_x
	result.origin_y = org_y
	result.z = layer
	result.alloc = allocator
	result.width = width
	result.height = height
	result.has_border = false
	space_needed := int(width) * int(height)

	result.x = make([dynamic]u16, 0, 0, allocator)
	result.y = make([dynamic]u16, 0, 0, allocator)
	result.character = make([dynamic]rune, 0, 0, allocator)
	result.foreground = make([dynamic]Color, 0, 0, allocator)
	result.background = make([dynamic]Color, 0, 0, allocator)

	defer if err != nil {
		delete(result.x)
		delete(result.y)
		delete(result.character)
		delete(result.foreground)
		delete(result.background)
	}

	reserve(&result.x, space_needed) or_return
	reserve(&result.y, space_needed) or_return
	reserve(&result.character, space_needed) or_return
	reserve(&result.foreground, space_needed) or_return
	reserve(&result.background, space_needed) or_return
	reserve(&result.dirty, space_needed) or_return
	fg := get_term_color(FG_QUERY)
	bg := get_term_color(BG_QUERY)
	if pack_verticle {
		for ix in 0 ..< width {
			for iy in 0 ..< height {
				append(&result.x, ix) or_return
				append(&result.y, iy) or_return
				append(&result.character, ' ') or_return
				append(&result.foreground, fg) or_return
				append(&result.background, bg) or_return
				append(&result.dirty, true) or_return
			}

		}

		result.packed_verticle = true
	} else {
		for iy in 0 ..< height {
			for ix in 0 ..< width {
				append(&result.x, ix) or_return
				append(&result.y, iy) or_return
				append(&result.character, ' ') or_return
				append(&result.foreground, fg) or_return
				append(&result.background, bg) or_return
				append(&result.dirty, false) or_return
			}
		}

		result.packed_verticle = false
	}

	return
}

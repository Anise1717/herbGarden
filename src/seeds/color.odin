package seeds
import "core:fmt"
import "core:strconv"
import "core:strings"
import "core:sys/posix"

FG_QUERY: string : "\e]10;?\a"
BG_QUERY: string : "\e]11;?\a"
DEFAULT_FG :: Color{255, 255, 255}
DEFAULT_BG :: Color{0, 0, 0}
//yes I know Odin has a soa tag, im stubborn
Color :: struct {
	r, g, b: u8,
}
@(private)
query :: proc(request: string) -> string {
	fmt.print(request)

	buf: [64]u8
	n := posix.read(posix.STDIN_FILENO, raw_data(buf[:]), len(buf))
	if n <= 0 do return ""
	return fmt.tprintf("%s", string(buf[:n]))
}
@(private)
parse_color :: proc(reply: string) -> (c: Color, ok: bool) {
	start := strings.index(reply, "rgb:")
	if start < 0 do return
	s := reply[start + 4:]

	// trim terminator (BEL or ESC \)
	end := strings.index_any(s, "\a\e")
	if end >= 0 do s = s[:end]

	parts := strings.split(s, "/", context.temp_allocator)
	if len(parts) != 3 do return

	channels: [3]u8
	for p, i in parts {
		v, parsed := strconv.parse_uint(p, 16)
		if !parsed do return
		// scale by digit count: 1 digit = 4 bits, 2 = 8, 3 = 12, 4 = 16
		switch len(p) {
		case 1:
			channels[i] = u8(v * 17)
		case 2:
			channels[i] = u8(v)
		case 3:
			channels[i] = u8(v >> 4)
		case 4:
			channels[i] = u8(v >> 8)
		case:
			return
		}
	}

	return Color{channels[0], channels[1], channels[2]}, true
}
get_term_color :: proc(req: string) -> Color {

	reply := query(req)

	fmt.eprintf("reply=%q\n", reply)
	if col, ok := parse_color(reply); ok {
		return col
	} else if req == FG_QUERY {
		return DEFAULT_FG
	}
	return DEFAULT_BG
}

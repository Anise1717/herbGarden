package seeds
import "core:fmt"
import "core:os"
import "core:sys/posix"

Key_Code :: enum {
	Char, // printable character; see Key_Event.char
	Enter,
	Tab,
	Backspace,
	Up,
	Down,
	Left,
	Right,
	Home,
	End,
	Insert,
	Delete,
	PageUp,
	PageDown,
	F1,
	F2,
	F3,
	F4,
	F5,
	F6,
	F7,
	F8,
	F9,
	F10,
	F11,
	F12,
	Shift_Tab,
	Escape,
	Unknown,
}

Modifier :: enum {
	Shift,
	Alt,
	Ctrl,
}
no_input::struct{}
Modifiers :: bit_set[Modifier]

Key_Event :: struct {
	code: Key_Code,
	char: rune, // valid when code == .Char
	mods: Modifiers,
}

Mouse_Button :: enum {
	Left,
	Middle,
	Right,
	None,
	Wheel_Up,
	Wheel_Down,
}

Mouse_Event :: struct {
	button:  Mouse_Button,
	x, y:    int,
	pressed: bool,
	motion:  bool,
	mods:    Modifiers,
}

Key :: union {
	Key_Event,
	Mouse_Event,
	no_input,
	os.Error,
}

enable_mouse :: proc() {
	// 1000: button press/release, 1002: drag motion, 1006: SGR encoding
	os.write_string(os.stdout, "\x1b[?1000h\x1b[?1002h\x1b[?1006h")
}

disable_mouse :: proc() {
	os.write_string(os.stdout, "\x1b[?1006l\x1b[?1002l\x1b[?1000l")
}

@(private)
read_byte :: proc(fd: ^os.File) -> (b: byte, ok: bool) {
	buf: [1]byte
	n, err := os.read(fd, buf[:])
	if n <= 0 || err != nil {
		return 0, false
	}
	return buf[0], true
}

// True if stdin already has a byte waiting within timeout_ms. The bytes of
// an escape sequence (ESC [ A, etc.) arrive together from the terminal, so a
// short wait is enough to tell a real sequence from a bare Escape keypress
// without blocking indefinitely on the latter (stdin is VMIN=1/VTIME=0, so a
// plain read_byte would otherwise hang until the next keypress).
@(private)
byte_available :: proc(timeout_ms: i32) -> bool {
	fds := [1]posix.pollfd{{fd = posix.STDIN_FILENO, events = {.IN}}}
	n := posix.poll(&fds[0], 1, timeout_ms)
	return n > 0 && .IN in fds[0].revents
}

keypress :: proc(fd: ^os.File) -> Key {
	b, ok := read_byte(fd)
	if !ok {
		return no_input{}
	}

	if b != 0x1b {
		switch b {
		case '\r', '\n':
			return Key_Event{code = .Enter}
		case '\t':
			return Key_Event{code = .Tab}
		case 0x7f, 0x08:
			return Key_Event{code = .Backspace}
		case:
			return Key_Event{code = .Char, char = rune(b)}
		}
	}

	if !byte_available(25) {
		return Key_Event{code = .Escape}
	}

	next, ok2 := read_byte(fd)
	if !ok2 {
		return Key_Event{code = .Escape}
	}

	switch next {
	case '[':
		return parse_csi(fd)
	case 'O':
		return parse_ss3(fd)
	case:
		return Key_Event{code = .Escape}

	}
}

@(private)
parse_ss3 :: proc(fd: ^os.File) -> Key {
	final, ok := read_byte(fd)
	if !ok {
		return Key_Event{code = .Escape}
	}
	switch final {
	case 'A':
		return Key_Event{code = .Up}
	case 'B':
		return Key_Event{code = .Down}
	case 'C':
		return Key_Event{code = .Right}
	case 'D':
		return Key_Event{code = .Left}
	case 'H':
		return Key_Event{code = .Home}
	case 'F':
		return Key_Event{code = .End}
	case 'P':
		return Key_Event{code = .F1}
	case 'Q':
		return Key_Event{code = .F2}
	case 'R':
		return Key_Event{code = .F3}
	case 'S':
		return Key_Event{code = .F4}
	case:
		return Key_Event{code = .Unknown}
	}
}

@(private)
parse_csi :: proc(fd: ^os.File) -> Key {
	params: [32]byte
	count := 0

	for {
		b, ok := read_byte(fd)
		if !ok {
			return Key_Event{code = .Escape}
		}
		if b >= 0x40 && b <= 0x7e {
			return classify_csi(params[:count], b)
		}
		if count < len(params) {
			params[count] = b
			count += 1
		}
	}
}

@(private)
parse_params :: proc(params: []byte) -> (first: int, second: int, third: int) {
	cur := &first
	for b in params {
		switch b {
		case ';':
			if cur == &first {
				cur = &second
			} else {
				cur = &third
			}
		case '0' ..= '9':
			cur^ = cur^ * 10 + int(b - '0')
		}
	}
	return
}

@(private)
mods_from_code :: proc(mod: int) -> (m: Modifiers) {
	switch mod {
	case 2:
		m = {.Shift}
	case 3:
		m = {.Alt}
	case 4:
		m = {.Shift, .Alt}
	case 5:
		m = {.Ctrl}
	case 6:
		m = {.Ctrl, .Shift}
	case 7:
		m = {.Ctrl, .Alt}
	case 8:
		m = {.Ctrl, .Alt, .Shift}
	}
	return
}

@(private)
with_mod :: proc(code: Key_Code, mod: int) -> Key {
	return Key_Event{code = code, mods = mods_from_code(mod)}
}

// SGR mouse: ESC [ < Cb ; Cx ; Cy (M = press/motion, m = release)
@(private)
parse_mouse :: proc(params: []byte, final: byte) -> Key {
	cb, x, y := parse_params(params)

	ev: Mouse_Event
	ev.x = x
	ev.y = y
	ev.pressed = final == 'M'
	ev.motion = cb & 32 != 0

	if cb & 4 != 0 {ev.mods += {.Shift}}
	if cb & 8 != 0 {ev.mods += {.Alt}}
	if cb & 16 != 0 {ev.mods += {.Ctrl}}

	if cb & 64 != 0 {
		ev.button = (cb & 1 == 0) ? .Wheel_Up : .Wheel_Down
	} else {
		switch cb & 3 {
		case 0:
			ev.button = .Left
		case 1:
			ev.button = .Middle
		case 2:
			ev.button = .Right
		case 3:
			ev.button = .None
		}
	}
	return ev
}

@(private)
classify_csi :: proc(params: []byte, final: byte) -> Key {
	if len(params) > 0 && params[0] == '<' && (final == 'M' || final == 'm') {
		return parse_mouse(params, final)
	}

	if len(params) == 0 {
		switch final {
		case 'A':
			return Key_Event{code = .Up}
		case 'B':
			return Key_Event{code = .Down}
		case 'C':
			return Key_Event{code = .Right}
		case 'D':
			return Key_Event{code = .Left}
		case 'H':
			return Key_Event{code = .Home}
		case 'F':
			return Key_Event{code = .End}
		case 'Z':
			return Key_Event{code = .Shift_Tab}
		}
	}

	if final == '~' {
		num, mod, _ := parse_params(params)
		switch num {
		case 1, 7:
			return with_mod(.Home, mod)
		case 2:
			return with_mod(.Insert, mod)
		case 3:
			return with_mod(.Delete, mod)
		case 4, 8:
			return with_mod(.End, mod)
		case 5:
			return with_mod(.PageUp, mod)
		case 6:
			return with_mod(.PageDown, mod)
		case 11:
			return with_mod(.F1, mod)
		case 12:
			return with_mod(.F2, mod)
		case 13:
			return with_mod(.F3, mod)
		case 14:
			return with_mod(.F4, mod)
		case 15:
			return with_mod(.F5, mod)
		case 17:
			return with_mod(.F6, mod)
		case 18:
			return with_mod(.F7, mod)
		case 19:
			return with_mod(.F8, mod)
		case 20:
			return with_mod(.F9, mod)
		case 21:
			return with_mod(.F10, mod)
		case 23:
			return with_mod(.F11, mod)
		case 24:
			return with_mod(.F12, mod)
		}
	}

	if final == 'A' ||
	   final == 'B' ||
	   final == 'C' ||
	   final == 'D' ||
	   final == 'H' ||
	   final == 'F' {
		_, mod, _ := parse_params(params)
		code: Key_Code
		switch final {
		case 'A':
			code = .Up
		case 'B':
			code = .Down
		case 'C':
			code = .Right
		case 'D':
			code = .Left
		case 'H':
			code = .Home
		case 'F':
			code = .End
		}
		return with_mod(code, mod)
	}

	return Key_Event{code = .Unknown}
}

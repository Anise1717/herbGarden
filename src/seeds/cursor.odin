package seeds
import "core:sys/posix"

/// Reads digits from buf starting at *i and advances *i past them.
@(private)
parse_digits :: proc(buf: []u8, i: ^int) -> (value: u32) {
	for i^ < len(buf) && buf[i^] >= '0' && buf[i^] <= '9' {
		value = value * 10 + u32(buf[i^] - '0')
		i^ += 1
	}
	return
}

/// Asks the terminal for the cursor position. Row and column are 1 based.
/// ok is false if there is no reply within one second. Unix only.
get_cursor_position :: proc() -> (row, col: u16, ok: bool) {
	orig: posix.termios
	if posix.tcgetattr(posix.STDIN_FILENO, &orig) != .OK do return
	defer posix.tcsetattr(posix.STDIN_FILENO, .TCSANOW, &orig)

	raw := orig
	raw.c_lflag -= {.ICANON, .ECHO}
	raw.c_cc[.VMIN] = 0
	raw.c_cc[.VTIME] = 10 // 1 second read timeout
	if posix.tcsetattr(posix.STDIN_FILENO, .TCSANOW, &raw) != .OK do return

	query := "\x1b[6n"
	if posix.write(posix.STDOUT_FILENO, raw_data(query), uint(len(query))) < 0 do return

	// Response format: ESC [ <row> ; <col> R
	buf: [32]u8
	n := 0
	for n < len(buf) {
		if posix.read(posix.STDIN_FILENO, &buf[n], 1) != 1 do return
		n += 1
		if buf[n - 1] == 'R' do break
	}

	resp := buf[:n]
	if len(resp) < 6 || resp[0] != 0x1b || resp[1] != '[' || resp[n - 1] != 'R' do return

	i := 2
	r := parse_digits(resp, &i)
	if i >= n || resp[i] != ';' do return
	i += 1
	c := parse_digits(resp, &i)

	return u16(r), u16(c), true
}

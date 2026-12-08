package seeds
import "core:fmt"
import "core:mem"
import "core:os"
import "core:sys/linux"
import "core:sys/posix"
import "core:terminal/ansi"

Win_Size :: struct {
	row:    u16,
	column: u16,
	xpixel: u16,
	ypixel: u16,
}
origin_state: posix.termios
ws: Win_Size

enable_raw :: proc() -> bool {
	if posix.tcgetattr(0, &origin_state) != posix.result.OK do return false

	raw := origin_state
	raw.c_lflag &~= {.ECHO, .ICANON, .IEXTEN, .ISIG}
	raw.c_iflag &~= {.IXON, .ICRNL, .BRKINT, .INPCK, .ISTRIP}
	raw.c_oflag &~= {.OPOST}
	raw.c_cc[.VMIN] = 1
	raw.c_cc[.VTIME] = 0
	if posix.tcsetattr(0, .TCSAFLUSH, &raw) != posix.result.OK do return false
	return true
}
disable_raw :: proc() {
	posix.tcsetattr(0, .TCSAFLUSH, &origin_state)
}
enter_alt_screen :: proc() {
	fmt.print("\e[?1049h")
}

leave_alt_screen :: proc() {
	fmt.print("\e[?1049l")
}
CURSOR_HIDE :: "\e[?25l"
CURSOR_SHOW :: "\e[?25h"

hide_cursor :: proc() {
	fmt.print(CURSOR_HIDE)
}

show_cursor :: proc() {
	fmt.print(CURSOR_SHOW)
}
size :: proc() -> (bool, Win_Size) {
	if linux.ioctl(0, linux.TIOCGWINSZ, uintptr(&ws)) != 0 do return false, {}
	return true, ws
}

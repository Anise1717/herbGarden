package sprouts
import"../seeds/"

Text::struct{
	text:[dynamic]rune,
}
Focus::struct{
	is_focused:bool	
}
Writable::struct{
	
}
Parent::struct{
	parent:Widget_Id
}
Depth::struct{
	level:int
}


Area::struct{
	length:int,
	height:int,
}
text_destroy::proc(text:^Text){
	delete(text.text)
}

Bg_Color::struct{
	color:[dynamic]seeds.Color
}
Fg_Color::struct{
	color:[dynamic]seeds.Color
}
fg_destroy::proc(fg:^Fg_Color){
	delete(fg.color)
}
bg_destroy::proc(bg:^Bg_Color){
	delete(bg.color)
}
Clickable::struct{
	is_clicked:bool
}
Layer::struct{
	z:int
}
Size_Scale::struct{
	height:f32,
	width:f32,
}
Postion_Scale::struct{
	x:f32,
	y:f32,
}
Position::struct{
	x:int,
	y:int,
}

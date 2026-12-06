// Nền sóng của RetroDisc (tự viết): nền xanh đậm + vài dải sóng mảnh trôi chậm, màu nhấn cyan.
// Dùng ở màn hình Boot và nền ô "Add a Game" trên Home.
//
// Ghi chú cho người quen Python: shader là một hàm nhỏ chạy trên card đồ họa cho TỪNG điểm ảnh.
// fragment() nhận UV (tọa độ 0..1 trong hình chữ nhật) và trả về màu COLOR cho điểm đó.
// TIME là số giây từ lúc chạy, dùng để làm sóng chuyển động.
shader_type canvas_item;

uniform vec4 top_color : source_color = vec4(0.04, 0.16, 0.27, 1.0);
uniform vec4 bottom_color : source_color = vec4(0.015, 0.035, 0.08, 1.0);
uniform vec4 wave_color : source_color = vec4(0.24, 0.84, 0.96, 1.0);
uniform float speed = 0.05; // số vòng sóng mỗi giây (nhỏ = chậm, êm)
uniform float wave_y = 0.64; // độ cao của sóng: 0 = mép trên, 1 = mép dưới

// Độ sáng của một dải sóng tại điểm uv: 1 ở giữa dải, mờ dần ra hai bên.
float ribbon(vec2 uv, float base_y, float freq, float amp, float width, float t) {
	float y = base_y
		+ sin(uv.x * freq + t) * amp
		+ sin(uv.x * freq * 0.47 - t * 1.3) * amp * 0.6;
	return smoothstep(width, 0.0, abs(uv.y - y));
}

void fragment() {
	vec2 uv = UV;
	float t = TIME * speed * 6.2831;
	// Nền: dải màu từ trên xuống, thêm một vùng sáng nhẹ ở phía trên bên phải.
	vec3 col = mix(top_color.rgb, bottom_color.rgb, uv.y);
	col += wave_color.rgb * 0.10 * max(0.0, 1.0 - distance(uv, vec2(0.72, 0.28)) * 1.6);
	// Một dải sóng rộng, mờ làm "thân" sóng.
	float light = ribbon(uv, wave_y + 0.02, 2.4, 0.07, 0.10, t * 0.7) * 0.10;
	// Vài sợi sóng mảnh đi theo nhau, mỗi sợi lệch pha một chút.
	for (int i = 0; i < 7; i++) {
		float fi = float(i);
		light += ribbon(uv, wave_y - 0.02 + fi * 0.011, 2.8 + fi * 0.22, 0.06 + fi * 0.004,
				0.002 + fi * 0.0007, t + fi * 0.45) * (0.42 - fi * 0.045);
	}
	col += wave_color.rgb * light;
	COLOR = vec4(col, 1.0);
}

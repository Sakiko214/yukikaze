// bloody_road.gdshader — 「鲜血路（BLOODY ROAD）」天空穹顶，1:1 移植 index.html skyMat
// (THREE.ShaderMaterial, side:BackSide, depthWrite/depthTest:false, fog:false)。
// Godot 对应：cull_front（自内观察）、depth_draw_never（不写深度，先绘后覆盖，
// 等价 renderOrder -10 + depthTest false）、unshaded（无光照自定义片元）。
// vDir = 物体空间 position（球心在原点），片元内 normalize —— 与上游一致。
// 4.8 实证：fragment() 中 COLOR 为只读（"Constants cannot be modified"），
// 运行期输出改写 ALBEDO（unshaded 通道以 albedo 为基色，等价上游 gl_FragColor）。
shader_type spatial;
render_mode cull_front, depth_draw_never, unshaded;

varying vec3 vDir;
uniform float u_time = 0.0;

void vertex() {
	vDir = VERTEX;
}

float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }
float vnoise(vec2 p){
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
	           mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	vec3 d = normalize(vDir);
	float y = d.y;
	vec3 col = mix(vec3(0.078, 0.353, 0.290), vec3(0.043, 0.239, 0.180), smoothstep(-0.02, 0.30, y));
	col = mix(col, vec3(0.027, 0.121, 0.102), smoothstep(0.26, 0.55, y));
	col = mix(col, vec3(0.027, 0.078, 0.062), smoothstep(0.52, 0.80, y));
	col = mix(col, vec3(0.008, 0.020, 0.043), smoothstep(0.78, 0.98, y));
	col += vec3(0.10, 0.24, 0.28) * exp(-abs(y - 0.015) * 16.0) * 0.55;
	if (y > -0.06 && y < 0.42) {
		vec2 cu = vec2(d.x * 2.2 + d.z * 0.8 + u_time * 0.008, y * 6.0 - d.z * 0.6);
		float cn = vnoise(cu * 2.6) * 0.62 + vnoise(cu * 6.3) * 0.38;
		float cl = smoothstep(0.52, 0.88, cn) * exp(-max(y - 0.02, 0.0) * 7.5) * smoothstep(0.0, 0.05, y);
		col += vec3(0.30, 0.10, 0.26) * cl * 0.42;
		col += vec3(0.48, 0.20, 0.34) * cl * cl * 0.30;
	}
	vec3 roadDir = normalize(vec3(0.84, 0.10, -0.53));
	vec3 axis = normalize(cross(roadDir, vec3(0.0, 1.0, 0.0)));
	float along = dot(d, roadDir);
	float across = dot(d, axis);
	float swirl = sin(along * 8.0 - u_time * 0.10) * 0.045 + sin(along * 21.0 + u_time * 0.043) * 0.022;
	float w = (across - swirl) / 0.13;
	float band = exp(-w * w);
	float fil = 0.40 + 0.60 * sin(along * 34.0 + sin(along * 9.0 - u_time * 0.06) * 2.8 - u_time * 0.045 + across * 12.0) * (0.55 + 0.45 * sin(along * 3.0 + across * 4.0));
	fil = 0.35 + 0.65 * fil;
	float road = band * fil * smoothstep(-0.05, 0.25, along) * smoothstep(0.0, 0.06, y);   // 地平线掩码：血路只在天空
	vec3 roadCol = mix(vec3(0.545, 0.000, 0.000), vec3(1.000, 0.165, 0.165), band);
	roadCol = mix(roadCol, vec3(1.000, 0.420, 0.420), pow(band, 5.0) * 0.55);
	col += roadCol * road * 0.9;
	float ed = (abs(across - swirl) - 0.17) / 0.045;
	float edge = exp(-ed * ed);
	col += vec3(0.58, 0.10, 0.38) * edge * 0.28 * smoothstep(-0.05, 0.25, along) * smoothstep(0.0, 0.06, y);
	vec3 sd3 = normalize(vec3(-0.40, 0.40, -0.82));
	float sd = distance(d * vec3(1.0, 1.55, 1.0), sd3 * vec3(1.0, 1.55, 1.0));
	col += vec3(1.00, 0.62, 0.34) * exp(-sd * sd * 260.0) * 0.38;
	col += vec3(0.85, 0.42, 0.28) * exp(-sd * sd * 42.0) * 0.12;
	vec2 sp = d.xz / (d.y + 0.35) * 40.0;
	float st = step(0.9975, hash(floor(sp))) * smoothstep(0.55, 0.85, y);
	col += vec3(0.45, 0.60, 0.66) * st * 0.55;
	ALBEDO = col;
}
class_name Mats
extends RefCounted
## Material library. Imported meshes only carry material names; the real PBR setup lives here.

const T := "res://assets/tex/%s.png"
const COMMON := "
shader_type spatial;
global uniform float wetness; global uniform float night;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 wp;
"
const ROAD := COMMON + "
uniform sampler2D alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile = 8.0; uniform float rough = 0.0; uniform float gain = 1.0;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; TANGENT = vec3(1.0, 0.0, 0.0); BINORMAL = vec3(0.0, 0.0, 1.0); NORMAL = vec3(0.0, 1.0, 0.0); }
void fragment() {
	vec2 uv = wp.xz / tile;
	vec4 a = texture(alb, uv);
	float big = texture(noise_tex, wp.xz / 71.0).r;
	vec3 c = a.rgb * gain * (0.72 + 0.56 * big);
	float r = rough > 0.0 ? rough : a.a;
	float puddle = smoothstep(0.50, 0.66, texture(noise_tex, wp.xz / 23.0).r) * wetness;
	ALBEDO = c * mix(1.0, 0.52, wetness);
	ROUGHNESS = mix(mix(r, 0.30, wetness * 0.8), 0.04, puddle);
	SPECULAR = mix(0.4, 0.6, wetness);
	EMISSION = c * vec3(0.55, 0.62, 0.85) * smoothstep(0.5, 1.0, night) * 0.9; // City glow, so night roads stay readable.
	NORMAL_MAP = texture(nrm, uv).rgb; NORMAL_MAP_DEPTH = mix(0.9, 0.05, puddle);
}
"
const MARK := COMMON + "
render_mode skip_vertex_transform;
uniform vec3 tint : source_color = vec3(0.85);
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz * 0.9985; // Pulled toward the eye: no z-fighting.
	NORMAL = normalize(MODELVIEW_NORMAL_MATRIX * vec3(0.0, 1.0, 0.0));
}
void fragment() {
	float worn = texture(noise_tex, wp.xz / 3.1).g * 0.6 + texture(noise_tex, wp.xz / 9.0).r * 0.6;
	ALBEDO = tint * mix(0.45, 1.0, smoothstep(0.38, 0.62, worn)) * mix(1.0, 0.8, wetness);
	ROUGHNESS = mix(0.7, 0.25, wetness);
}
"
const CONCRETE := COMMON + "
uniform vec3 tint : source_color = vec3(0.56, 0.55, 0.52);
varying vec3 vp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; vp = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	NORMAL = normalize(cross(dFdx(vp), dFdy(vp)));
	float n = texture(noise_tex, wp.xz / 7.0 + wp.y / 5.0).r;
	ALBEDO = tint * (0.7 + 0.5 * n) * mix(1.0, 0.65, wetness); ROUGHNESS = mix(0.9, 0.5, wetness);
}
"
const TERRAIN := COMMON + "
uniform sampler2D grass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D verge : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D paving : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D loaded : filter_nearest, repeat_disable;
uniform bool far = false;
varying vec3 wn; varying float urban;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = NORMAL; urban = COLOR.r; }
void fragment() {
	if (far && texture(loaded, (wp.xz + 2400.0) / 4800.0).r > 0.5) { discard; }
	float n = texture(noise_tex, wp.xz / 130.0).r, m = texture(noise_tex, wp.xz / 17.0).r;
	float steep = smoothstep(0.80, 0.62, wn.y + (n - 0.5) * 0.3);
	float high = smoothstep(150.0, 230.0, wp.y + (n - 0.5) * 120.0);
	vec3 g = mix(texture(grass, wp.xz / 5.0).rgb, texture(grass, wp.xz / 37.0).rgb, 0.45) * (0.7 + 0.6 * n);
	g = mix(vec3(dot(g, vec3(0.3, 0.6, 0.1))), g, 0.74);
	g = mix(g, texture(verge, wp.xz / 6.0).rgb * vec3(0.95, 0.92, 0.8), smoothstep(0.46, 0.66, m * 0.6 + n * 0.5) * 0.85); // Bare, sun-dried patches.
	g = mix(g, g * vec3(0.62, 0.78, 0.6), smoothstep(-700.0, -1200.0, wp.z));
	vec3 r = mix(texture(rock, wp.xz / 23.0).rgb, texture(rock, vec2(wp.x + wp.z, wp.y * 1.4) / 31.0).rgb, 0.6) * (0.85 + 0.7 * m);
	vec3 s = texture(dirt, wp.xz / 4.0).rgb;
	vec3 c = mix(g, r, max(steep, high * 0.75));
	c = mix(c, vec3(0.80, 0.84, 0.90), smoothstep(250.0, 330.0, wp.y + (n - 0.5) * 150.0) * smoothstep(0.45, 0.72, wn.y));
	c = mix(c, s * vec3(1.25, 1.2, 1.05), smoothstep(5.5, 3.0, wp.y + (m - 0.5) * 2.0));
	c = mix(c, mix(s * 0.75, texture(paving, wp.xz / 6.0).rgb * 0.62, 0.7), urban);
	ALBEDO = c * mix(1.0, 0.6, wetness); ROUGHNESS = mix(0.96, 0.55, wetness); SPECULAR = 0.25;
}
"
const FACADE := COMMON + "
uniform sampler2D alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec2 panes = vec2(4.0); uniform float metal = 0.0; uniform float sign_glow = 0.0;
varying vec3 tint; varying float seed;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; tint = COLOR.rgb; seed = fract(dot(MODEL_MATRIX[3].xz, vec2(0.0137, 0.0211))); }
void fragment() {
	vec4 a = texture(alb, UV);
	float g = smoothstep(0.35, 0.75, a.a);
	float lum = max(tint.r, max(tint.g, tint.b));
	ALBEDO = a.rgb * mix(tint, vec3(lum), g);
	ROUGHNESS = mix(0.86, 0.07, g); METALLIC = g * metal; SPECULAR = mix(0.4, 0.9, g);
	NORMAL_MAP = texture(nrm, UV).rgb; NORMAL_MAP_DEPTH = mix(1.0, 0.25, g);
	vec2 id = floor(UV * panes);
	float h = fract(sin(dot(id + seed * 57.0, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 warm = mix(vec3(1.0, 0.66, 0.36), vec3(0.85, 0.92, 1.0), step(0.82, fract(h * 7.3)));
	float lit = step(0.72, h) * (0.5 + 0.5 * fract(h * 13.7));
	EMISSION = g * night * lit * warm * 0.85 * (0.35 + 3.0 * a.rgb);
	float s = sign_glow * smoothstep(0.3, 0.42, a.a) * (1.0 - smoothstep(0.5, 0.6, a.a));
	EMISSION += s * night * a.rgb * 1.8;
}
"
const FARBLD := COMMON + "
uniform sampler2D alb : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D loaded : filter_nearest, repeat_disable;
varying vec3 tint; varying vec3 lp; varying vec3 ln;
void vertex() {
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	lp = (VERTEX + 0.5) * s; ln = NORMAL; tint = COLOR.rgb;
	if (textureLod(loaded, (MODEL_MATRIX[3].xz + 2400.0) / 4800.0, 0.0).r > 0.5) { VERTEX = vec3(0.0); }
}
void fragment() {
	vec4 a = texture(alb, vec2(abs(ln.x) > 0.5 ? lp.z : lp.x, -lp.y) / 12.8);
	ALBEDO = ln.y > 0.5 ? tint * 0.4 : a.rgb * tint; ROUGHNESS = mix(0.9, 0.3, a.a);
	EMISSION = vec3(1.0, 0.7, 0.4) * night * a.a * step(0.5, fract(sin(dot(floor(vec2(lp.x + lp.z, lp.y) / 3.2), vec2(12.98, 78.2))) * 4375.5)) * 0.4;
}
"
const LEAF := COMMON + "
render_mode cull_disabled;
uniform sampler2D alb : source_color, filter_linear_mipmap, repeat_disable;
uniform float crown = 4.0; uniform float sway = 1.0; uniform vec3 tint = vec3(1.0);
varying vec3 soft; varying float ao;
void vertex() {
	soft = normalize(VERTEX - vec3(0.0, crown, 0.0) + vec3(0.0, 0.6, 0.0)); ao = COLOR.r;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * 1.3 + wp.x * 0.13 + wp.z * 0.11;
	VERTEX.xz += (vec2(sin(t), cos(t * 0.8)) * 0.035 + vec2(sin(t * 3.7 + VERTEX.y * 3.0), cos(t * 4.1 + VERTEX.x * 3.0)) * 0.014) * sway * max(VERTEX.y, 0.0) * 0.3;
	NORMAL = normalize(mix(NORMAL * sign(dot(NORMAL, soft) + 0.001), soft, 0.75));
}
void fragment() {
	vec4 a = texture(alb, UV);
	if (a.a < 0.42) { discard; }
	// Leaves between the chase camera and the bus thin out instead of hiding it.
	float open_ = (1.0 - smoothstep(9.0, 13.0, -VERTEX.z)) * (1.0 - smoothstep(0.26, 0.40, distance(SCREEN_UV, vec2(0.5, 0.45))));
	if (!IN_SHADOW_PASS && crown > 1.5 && open_ > fract(52.9829 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711, 0.00584)))) * 0.95 + 0.05) { discard; }
	NORMAL = normalize(FRONT_FACING ? NORMAL : -NORMAL);
	float v = texture(noise_tex, wp.xz / 47.0).g;
	vec3 g = a.rgb * tint; g = mix(vec3(dot(g, vec3(0.3, 0.6, 0.1))), g, 0.9);
	ALBEDO = g * ao * (0.62 + 0.55 * v); ROUGHNESS = 0.7; SPECULAR = 0.25;
	BACKLIGHT = a.rgb * vec3(0.35, 0.38, 0.12) * ao;
}
"
## Merged plain parts: colour in vertex colours, roughness and metalness in UV2.
const PLAIN := COMMON + "
varying vec3 tint;
void vertex() { tint = COLOR.rgb; }
void fragment() { ALBEDO = tint; ROUGHNESS = UV2.x; float metal = 1.0 - UV2.y; METALLIC = metal > 0.97 ? 1.0 : metal * 0.6; }
"
## Bus interior: the same, plus the fine structure of cloth, leather and vinyl picked by the colour's alpha.
const INTERIOR := COMMON + "
uniform sampler2D detail : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 tint; varying flat float code; varying vec3 op; varying vec3 on;
void vertex() { tint = COLOR.rgb; code = (1.0 - COLOR.a) * 10.0; op = VERTEX; on = NORMAL; }
void fragment() {
	vec3 a = abs(on); vec2 q = a.x > a.y && a.x > a.z ? op.zy : a.y > a.z ? op.xz : op.xy;
	int c = int(round(code)); float d = 0.5, k = 0.0; vec3 col = tint;
	if (c == 1 || c == 5) { d = texture(detail, q * 3.2).r; k = 0.5; }
	else if (c == 2) { d = texture(detail, q * 3.6).g; k = 0.55; }
	else if (c == 3) { d = texture(detail, q * 1.5).b; k = 1.5; }
	else if (c == 4) { float j = smoothstep(0.42, 0.60, texture(detail, q * 2.1).a); d = texture(detail, q * 4.0).r; k = 0.6; col = mix(col, col * vec3(2.7, 2.3, 1.75), j); }
	ALBEDO = col * (1.0 + (d - 0.5) * k); ROUGHNESS = clamp(UV2.x - (d - 0.5) * 0.25, 0.05, 1.0); METALLIC = 1.0 - UV2.y; SPECULAR = 0.4;
	// Daylight bounced around by the pale walls, which nothing else provides here.
	EMISSION = ALBEDO * (vec3(0.80, 0.83, 0.86) * (1.0 - 0.94 * night) + (c == 5 ? vec3(0.45, 0.36, 0.28) * (1.0 - night) : vec3(0.0)));
}
"
const WATER := COMMON + "
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; TANGENT = vec3(1.0, 0.0, 0.0); BINORMAL = vec3(0.0, 0.0, 1.0); }
uniform sampler2D waves : hint_normal, filter_linear_mipmap, repeat_enable;
void fragment() {
	vec3 a = texture(waves, wp.xz / 19.0 + TIME * vec2(0.012, 0.008)).rgb, b = texture(waves, wp.zx / 47.0 - TIME * vec2(0.006, 0.009)).rgb;
	float f = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 4.0);
	ALBEDO = mix(vec3(0.02, 0.09, 0.11), vec3(0.05, 0.13, 0.17), f) * (1.0 - 0.7 * night); ROUGHNESS = 0.06; SPECULAR = 0.8; METALLIC = 0.0;
	NORMAL_MAP = mix(a, b, 0.5); NORMAL_MAP_DEPTH = 0.35 * smoothstep(900.0, 60.0, length(VERTEX)) + 0.05;
}
"
## Bus body. pass_id 0: painted metal, 1: tinted glass, 2: cabin lining seen from inside.
const BUS := "
uniform vec3 paint : source_color = vec3(0.6, 0.05, 0.04); uniform vec3 accent : source_color = vec3(0.9, 0.65, 0.2);
uniform float flake = 0.6; uniform vec2 blink = vec2(0.0); uniform float door = 0.0; uniform bool leaf = false; uniform float wear = 0.6; uniform float head = 0.0; uniform float brake = 0.0; uniform float cabin = 0.0;
uniform sampler2D mask : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D lamp : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D nrm : filter_linear_mipmap_anisotropic, repeat_disable;
varying float ao; varying vec3 rest;
bool cut() { bool d = rest.x < -1.05 && rest.z > -5.64 && rest.z < -4.60 && rest.y > 0.50 && rest.y < 3.0; return leaf ? !d : (d && door > 0.001); }
vec3 slide(vec3 v) { return leaf ? v + vec3(-0.14 * smoothstep(0.0, 0.25, door), 0.0, 0.92 * smoothstep(0.15, 1.0, door)) : v; }
"
const BUS_PAINT := COMMON + BUS + "
varying vec3 op;
void vertex() { ao = COLOR.r; op = VERTEX; rest = VERTEX; VERTEX = slide(VERTEX); }
void fragment() {
	if (cut()) { discard; }
	vec4 m = texture(mask, UV); vec3 l = texture(lamp, UV).rgb; vec3 n = texture(nrm, UV).rgb;
	if (m.a < 0.5 || (m.r > 0.5 && l.r + l.g < 0.2)) { discard; }
	float trim = m.b * (1.0 - m.g), chrome = smoothstep(0.2, 0.6, l.b);
	float sparkle = texture(noise_tex, op.zy * 23.0 + op.x * 11.0).g;
	vec3 c = mix(paint, accent, smoothstep(0.35, 0.65, m.g));
	c *= 1.0 + (sparkle - 0.5) * 0.9 * flake;
	c = mix(c, vec3(0.012, 0.013, 0.015), smoothstep(0.35, 0.65, trim));
	c = mix(c, vec3(0.78, 0.79, 0.81), chrome);
	// Road film: heaviest low down, behind the wheels and across the tail; rain washes most of it off.
	float cloud = texture(noise_tex, op.zy * 0.45 + op.x * 0.2).r, fine = texture(noise_tex, op.zy * 2.7).g;
	float spray = exp(-pow((op.z + 2.4) * 1.1, 2.0)) + exp(-pow((op.z - 5.1) * 0.9, 2.0)) + smoothstep(5.8, 6.0, op.z) * 0.6;
	float dust = wear * clamp(smoothstep(1.25, 0.3, op.y) * (0.35 + 0.7 * cloud + 0.5 * spray) + 0.10 * cloud * fine + 0.10 * spray * smoothstep(3.0, 1.0, op.y), 0.0, 0.8) * (1.0 - 0.55 * wetness);
	c = mix(c, vec3(0.21, 0.175, 0.135), dust * (1.0 - chrome));
	// Hairline scratches along the flanks and stone chips on the nose.
	float hair = smoothstep(0.80, 0.86, texture(noise_tex, vec2(op.z * 0.21, op.y * 7.0 + op.z * 0.35)).g) * smoothstep(0.55, 0.7, texture(noise_tex, op.zy * 0.31 + 0.4).r);
	float chip = smoothstep(0.86, 0.90, texture(noise_tex, op.xy * 5.0).g) * step(op.z, -5.4) * smoothstep(1.6, 0.6, op.y);
	float scar = clamp((hair + chip) * wear, 0.0, 1.0) * (1.0 - trim);
	c = mix(c, c * 0.45 + vec3(0.16), scar * 0.6);
	float metal = mix(flake * 0.75, 0.0, smoothstep(0.35, 0.65, trim));
	ALBEDO = c * n.b * mix(0.55, 1.0, ao); METALLIC = mix(metal, 1.0, chrome);
	ROUGHNESS = mix(mix(0.30, 0.16, smoothstep(0.35, 0.65, trim)), 0.08, chrome) + dust * 0.8 + scar * 0.3;
	CLEARCOAT = (1.0 - chrome) * (1.0 - clamp(dust * 1.3 + scar, 0.0, 1.0)); CLEARCOAT_ROUGHNESS = 0.05 + 0.12 * cloud;
	NORMAL_MAP = vec3(n.rg, 1.0); NORMAL_MAP_DEPTH = 0.8;
	AO = ao * mix(0.55, 1.0, smoothstep(0.4, 3.4, op.y)); AO_LIGHT_AFFECT = 0.3;
	vec3 red = l.g > 0.75 ? vec3(1.0, 0.03, 0.02) * (0.10 + 0.5 * head + 4.0 * brake) : vec3(1.0, 0.36, 0.02) * (0.05 + 0.15 * head + 4.0 * (op.x < 0.0 ? blink.x : blink.y)) * step(0.25, l.g);
	ALBEDO = mix(ALBEDO, l.g > 0.75 ? vec3(0.4, 0.01, 0.01) : vec3(0.6, 0.2, 0.02), smoothstep(0.25, 0.45, l.g));
	ALBEDO = mix(ALBEDO, vec3(0.8), smoothstep(0.3, 0.6, l.r));
	EMISSION = red * smoothstep(0.25, 0.45, l.g) + vec3(0.86, 0.94, 1.0) * smoothstep(0.3, 0.6, l.r) * (0.35 + 5.0 * head);
}
"
const BUS_GLASS := COMMON + BUS + "
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
varying vec3 op;
void vertex() { ao = COLOR.r; op = VERTEX; rest = VERTEX; VERTEX = slide(VERTEX); }
void fragment() {
	if (cut()) { discard; }
	vec4 m = texture(mask, UV); vec3 l = texture(lamp, UV).rgb;
	if (m.a < 0.5 || m.r < 0.5 || l.r + l.g > 0.2) { discard; }
	bool front = op.z < -5.0;
	float f = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	ALBEDO = vec3(0.012, 0.016, 0.018); METALLIC = 0.0; SPECULAR = 0.9; ROUGHNESS = 0.03;
	ALPHA = FRONT_FACING ? mix(front ? 0.42 : 0.62, 0.96, f) * mix(1.0, 0.65, cabin) : (front ? 0.03 : 0.34);
	if (wetness > 0.01 && !FRONT_FACING) {
		// Droplets running down the glass, cleared by the wipers' arc.
		vec2 g = vec2(op.x + op.z, op.y) * 26.0; float hash = fract(sin(dot(floor(g), vec2(41.3, 289.1))) * 43758.5);
		vec2 q = fract(g + vec2(0.0, TIME * 0.25 * step(0.8, hash))) - 0.5;
		float drop = smoothstep(0.30 * hash, 0.05, length(q)) * step(0.45, hash) * wetness;
		ALPHA = max(ALPHA, drop * 0.35); ALBEDO = mix(ALBEDO, vec3(0.55, 0.6, 0.65), drop);
	}
}
"
const BUS_INNER := COMMON + BUS + "
render_mode cull_front;
void vertex() { ao = COLOR.r; rest = VERTEX; }
void fragment() {
	if (cut()) { discard; }
	vec4 m = texture(mask, UV); if (m.a < 0.5 || m.r > 0.5) { discard; }
	ALBEDO = vec3(0.34, 0.33, 0.31); ROUGHNESS = 0.9; NORMAL = -NORMAL;
}
"
## Traffic. Wheels turn in the vertex shader, so a vehicle is one or two draw calls.
const VEH := "
uniform vec3 paint : source_color = vec3(0.6); uniform float flake = 0.4; uniform float grime = 0.3;
uniform float dist = 0.0; uniform vec4 wheel_z = vec4(0.0); uniform vec4 wheel_r = vec4(0.4);
uniform float brake = 0.0; uniform vec2 blink = vec2(0.0);
varying vec3 op;
"
const VEH_PARTS := COMMON + VEH + "
varying vec3 tint; varying vec2 code;
void vertex() {
	code = vec2(UV.x, 1.0 - UV.y); tint = COLOR.rgb * (code.x > 0.85 ? paint : vec3(1.0)); op = VERTEX;
	int w = int(round(code.x * 8.0)) - 1;
	if (code.x > 0.05 && code.x < 0.6) {
		float a = -dist / wheel_r[w], c = cos(a), s = sin(a); mat2 r = mat2(vec2(c, s), vec2(-s, c)); vec2 o = vec2(wheel_r[w], wheel_z[w]);
		VERTEX.yz = r * (VERTEX.yz - o) + o; NORMAL.yz = r * NORMAL.yz;
	}
}
void fragment() {
	float dust = smoothstep(1.4, 0.2, op.y) * grime * (0.4 + texture(noise_tex, op.zy * 0.8).r) * (1.0 - 0.6 * wetness);
	ALBEDO = mix(tint, vec3(0.20, 0.165, 0.125), clamp(dust, 0.0, 0.7)); float metal = 1.0 - UV2.y; METALLIC = (metal > 0.97 ? 1.0 : metal * 0.65) * (1.0 - dust); ROUGHNESS = clamp(UV2.x + dust * 0.6, 0.0, 1.0);
	float lit = code.y < 0.1 ? 0.0 : code.y < 0.3 ? 4.0 * smoothstep(0.15, 0.6, night) + 0.05 : code.y < 0.5 ? 0.5 * smoothstep(0.15, 0.6, night) + 3.5 * brake : code.y < 0.7 ? blink.x * 3.5 : blink.y * 3.5;
	EMISSION = (code.y < 0.3 ? vec3(1.0, 0.92, 0.78) : code.y < 0.5 ? vec3(1.0, 0.03, 0.015) : vec3(1.0, 0.36, 0.02)) * lit;
}
"
const VEH_BODY := COMMON + VEH + "
render_mode cull_disabled;
uniform float open = 0.0; // 1 = near: the panes are left out here and drawn by VEH_GLASS
uniform sampler2D mask : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D lamp : filter_linear_mipmap, repeat_disable;
uniform sampler2D nrm : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool coach = false;
varying float ao;
void vertex() { op = VERTEX; ao = COLOR.r; }
void fragment() {
	vec4 m = texture(mask, UV); vec3 l = texture(lamp, UV).rgb; vec3 n = texture(nrm, UV).rgb;
	if (m.a < 0.5 || (open > 0.5 && m.r > 0.5 && !coach)) { discard; }
	float glass = m.r, trim = m.g, chrome = m.b, stripe = 0.0;
	if (coach) {
		stripe = smoothstep(0.35, 0.65, m.g); trim = max(m.b * (1.0 - m.g), glass); chrome = l.b;
		l = vec3(l.r, step(0.75, l.g), step(0.25, l.g) * step(l.g, 0.75));
		glass *= 1.0 - clamp(l.r + l.g + l.b, 0.0, 1.0);
	}
	glass = smoothstep(0.35, 0.65, glass); trim = smoothstep(0.35, 0.65, trim); chrome = smoothstep(0.2, 0.7, chrome);
	float lens = clamp(l.r + l.g + l.b, 0.0, 1.0);
	float speck = texture(noise_tex, op.zy * 19.0 + op.x * 13.0).g;
	vec3 c = mix(paint, vec3(0.75, 0.73, 0.68), stripe) * (1.0 + (speck - 0.5) * 0.7 * flake);
	c = mix(c, vec3(0.016), trim); c = mix(c, vec3(0.72), chrome); c = mix(c, vec3(0.008, 0.011, 0.012), glass);
	c = mix(c, l.r > 0.3 ? vec3(0.75) : l.g > l.b ? vec3(0.32, 0.008, 0.008) : vec3(0.5, 0.16, 0.015), lens);
	float cloud = texture(noise_tex, op.zy * 0.5 + op.x * 0.3).r;
	float dust = grime * (smoothstep(0.95, 0.25, op.y) * (0.5 + cloud) + 0.12 * cloud) * (1.0 - 0.6 * wetness);
	c = mix(c, vec3(0.20, 0.165, 0.125), clamp(dust, 0.0, 0.7) * (1.0 - 0.7 * glass));
	ALBEDO = c * n.b * mix(0.5, 1.0, ao);
	METALLIC = mix(mix(flake * 0.6, 0.0, max(trim, max(glass, lens))), 1.0, chrome);
	ROUGHNESS = clamp(mix(mix(mix(0.34, 0.62, trim), 0.12, chrome), 0.04, max(glass, lens)) + dust * 0.7, 0.03, 1.0);
	SPECULAR = mix(0.5, 0.75, glass); CLEARCOAT = (1.0 - max(trim, max(glass, chrome))) * (1.0 - clamp(dust * 1.5, 0.0, 1.0)); CLEARCOAT_ROUGHNESS = 0.06;
	NORMAL_MAP = vec3(n.rg, 1.0); NORMAL_MAP_DEPTH = 0.9; AO = mix(0.4, 1.0, ao); AO_LIGHT_AFFECT = 0.3;
	float dark = smoothstep(0.15, 0.6, night);
	EMISSION = vec3(1.0, 0.94, 0.82) * l.r * (0.04 + 4.5 * dark * step(op.z, 0.0)) + vec3(1.0, 0.025, 0.012) * l.g * (0.45 * dark + 3.2 * brake) + vec3(1.0, 0.36, 0.02) * l.b * 3.5 * (op.x < 0.0 ? blink.x : blink.y);
	if (!FRONT_FACING) { // Lining of doors and roof, seen through the glass.
		ALBEDO = mix(vec3(0.05), vec3(0.34, 0.33, 0.31), smoothstep(1.15, 1.4, op.y)) * mix(0.5, 1.0, ao); METALLIC = 0.0; ROUGHNESS = 0.9; SPECULAR = 0.2; CLEARCOAT = 0.0; EMISSION = vec3(0.0); NORMAL_MAP_DEPTH = 0.0;
	}
}
"
## The panes of a near car: tinted, clearer straight on, mirror-like at a grazing angle.
const VEH_GLASS := COMMON + "
render_mode depth_draw_never;
uniform sampler2D mask : filter_linear_mipmap_anisotropic, repeat_disable;
void fragment() {
	vec4 m = texture(mask, UV); if (m.r <= 0.5 || m.a < 0.5) { discard; }
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = vec3(0.02, 0.028, 0.028); ROUGHNESS = 0.04; METALLIC = 0.0; SPECULAR = 0.9; ALPHA = mix(0.34, 0.92, f);
}
"
const POOL := COMMON + "
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;
uniform vec3 tint : source_color = vec3(1.0, 0.72, 0.4); uniform bool beam = false;
void vertex() { if (night < 0.05) { VERTEX = vec3(0.0); } }
void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float a = beam ? smoothstep(1.0, 0.0, abs(q.x) / (0.35 + 0.65 * UV.y)) * smoothstep(0.0, 0.12, UV.y) * pow(1.0 - UV.y, 1.5) : pow(max(0.0, 1.0 - length(q)), 1.8);
	ALBEDO = tint * a * night * (0.55 + 0.35 * wetness);
}
"
const POTHOLE := COMMON + "
render_mode blend_mix, depth_draw_never;
varying vec2 seed;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; seed = MODEL_MATRIX[3].xz; VERTEX.y += 0.012; }
void fragment() {
	vec2 q = UV * 2.0 - 1.0; float n = texture(noise_tex, wp.xz * 0.9).r, f = texture(noise_tex, wp.xz * 3.7).g;
	float d = length(q) * 1.18 + (n - 0.5) * 0.75 + (f - 0.5) * 0.18;
	float inside = smoothstep(0.86, 0.72, d), rim = smoothstep(1.06, 0.86, d);
	float deep = smoothstep(0.8, 0.2, d);
	vec3 gravel = mix(vec3(0.17, 0.145, 0.115), vec3(0.30, 0.26, 0.21), f) * mix(0.55, 0.85, deep);
	ALBEDO = mix(vec3(0.085), gravel, inside) * mix(1.0, 0.5, wetness);
	float puddle = wetness * smoothstep(0.62, 0.5, d);
	ROUGHNESS = mix(0.95, 0.03, puddle); ALBEDO = mix(ALBEDO, vec3(0.03, 0.028, 0.025), puddle); SPECULAR = 0.5;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(q.x, 0.0, q.y, 0.0)).xyz * -0.9 * inside * (1.0 - deep) * (1.0 - puddle));
	ALPHA = rim * mix(0.4, 0.92, inside);
}
"
const RAIN := "
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float amount = 0.0; global uniform float night;
float layer(vec2 uv, float s, float sp) {
	vec2 g = uv * vec2(90.0, 5.0) * s; float c = floor(g.x); float h = fract(sin(c * 91.7 + s * 13.0) * 43758.5);
	g.y += TIME * sp * (0.8 + h * 0.5) + h * 17.0; float r = fract(sin(dot(vec2(c, floor(g.y)), vec2(12.9, 78.2))) * 43758.5);
	return step(0.62, r) * smoothstep(0.5, 0.35, abs(fract(g.x) - 0.5) * 6.0) * smoothstep(0.0, 0.5, fract(g.y)) * smoothstep(1.0, 0.7, fract(g.y));
}
void fragment() { float a = layer(UV, 1.0, -9.0) + layer(UV + 0.37, 1.8, -12.0) * 0.6; ALBEDO = mix(vec3(0.75, 0.8, 0.86), vec3(0.3, 0.33, 0.38), night); ALPHA = a * 0.22 * amount * smoothstep(0.0, 0.2, UV.y) * smoothstep(1.0, 0.8, UV.y); }
"

static var _lib := {}
static var _meshes := {}
static var loaded_map: ImageTexture

static func tex(n: String) -> Texture2D:
	return load(T % n)

static func shader(code: String, params := {}) -> ShaderMaterial:
	var key := "shader:%d" % code.hash()
	if not _lib.has(key):
		var s := Shader.new()
		s.code = code
		_lib[key] = s
	var m := ShaderMaterial.new()
	m.shader = _lib[key]
	m.set_shader_parameter("noise_tex", tex("noise"))
	for k: String in params:
		m.set_shader_parameter(k, params[k])
	return m

static func std(color: Color, rough: float, metal := 0.0, emit := 0.0, texture := "", uv := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	m.vertex_color_use_as_albedo = true
	if texture != "":
		m.albedo_texture = tex(texture)
		m.uv1_scale = Vector3(uv, uv, 1)
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emit
	return m

static func get_mat(n: String) -> Material:
	if not _lib.has(n):
		_lib[n] = _make(n)
		(_lib[n] as Material).resource_name = n  # Kept, so that dressing a cached mesh again is harmless.
	return _lib[n]

static func _make(n: String) -> Material:
	if n.begins_with("f_"):
		return shader(FACADE, {"alb": tex(n), "nrm": tex(n + "_n"), "panes": Vector2(8, 4) if n == "f_glass" else Vector2(4, 4),
			"metal": 0.55 if n == "f_glass" else 0.25, "sign_glow": 1.0 if n == "f_shop" else 0.0})
	match n:
		"asphalt": return shader(ROAD, {"alb": tex("asphalt"), "nrm": tex("asphalt_n"), "tile": 8.0, "gain": 0.86})
		"paving": return shader(ROAD, {"alb": tex("paving"), "nrm": tex("paving_n"), "tile": 4.0, "rough": 0.85, "gain": 0.8})
		"median": return shader(ROAD, {"alb": tex("grass"), "nrm": tex("grass_n"), "tile": 3.0, "rough": 0.95, "gain": 0.8})
		"white": return shader(MARK, {"tint": Color(0.86, 0.86, 0.83)})
		"yellow": return shader(MARK, {"tint": Color(0.88, 0.60, 0.10)})
		"kerb": return shader(CONCRETE)
		"terrain", "terrain_far":
			return shader(TERRAIN, {"grass": tex("grass"), "rock": tex("rock"), "dirt": tex("dirt"), "verge": tex("verge"), "paving": tex("paving"), "far": n == "terrain_far", "loaded": loaded_map})
		"far_buildings": return shader(FARBLD, {"alb": tex("f_office"), "loaded": loaded_map})
		"water": return shader(WATER, {"waves": tex("grass_n")})
		"leaf_broad": return shader(LEAF, {"alb": tex("leaf_broad"), "crown": 4.4, "tint": Vector3(0.9, 0.9, 0.9)})
		"leaf_pine": return shader(LEAF, {"alb": tex("leaf_pine"), "crown": 2.0, "tint": Vector3(1.35, 1.35, 1.3), "sway": 0.4})
		"leaf_palm": return shader(LEAF, {"alb": tex("leaf_palm"), "crown": 6.5})
		"leaf_grass": return shader(LEAF, {"alb": tex("leaf_grass"), "crown": -0.5, "sway": 2.0})
		"flat": return shader(PLAIN)
		"interior": return shader(INTERIOR, {"detail": tex("interior")})
		"clear_glass":
			var g := std(Color(0.75, 0.82, 0.82, 0.10), 0.04)
			g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			g.vertex_color_use_as_albedo = false
			g.cull_mode = BaseMaterial3D.CULL_DISABLED
			return g
		"veh_glass": return shader(VEH_GLASS, {"mask": tex("veh_mask")})
		"veh": return shader(VEH_BODY, {"mask": tex("veh_mask"), "lamp": tex("veh_lamp"), "nrm": tex("veh_n")})
		"traffic_bus": return shader(VEH_BODY, {"mask": tex("bus_mask"), "lamp": tex("bus_lamp"), "nrm": tex("bus_n"), "coach": true})
		"pool": return shader(POOL)
		"pothole": return shader(POTHOLE)
		"shoulder": return shader(ROAD, {"alb": tex("verge"), "nrm": tex("dirt_n"), "tile": 3.0, "rough": 0.95, "gain": 1.0})
		"beam": return shader(POOL, {"beam": true, "tint": Color(0.85, 0.92, 1.0)})
		"bark": return std(Color.WHITE, 0.95, 0.0, 0.0, "bark", 2.0)
		"roof": return std(Color(0.85, 0.84, 0.82), 0.95, 0.0, 0.0, "concrete", 0.5)
		"stone": return std(Color(1.0, 0.92, 0.86), 0.9, 0.0, 0.0, "sandstone", 0.9)
		"stone_pale": return std(Color(1.15, 1.3, 1.4), 0.9, 0.0, 0.0, "sandstone", 0.7)
		"rock": return std(Color(1.15, 1.12, 1.05), 0.95, 0.0, 0.0, "rock", 1.0)
		"timber": return std(Color(1.0, 0.72, 0.5), 0.85, 0.0, 0.0, "bark", 1.0)
		"tiles": return std(Color.WHITE, 0.8, 0.0, 0.0, "tiles", 1.0)
		"led_green": return std(Color(0.2, 1.0, 0.45), 0.5, 0.0, 1.6)
		"led_white": return std(Color(0.9, 0.95, 1.0), 0.5, 0.0, 1.0)
		"led_red": return std(Color(1.0, 0.16, 0.08), 0.5, 0.0, 1.8)
		"screen_blue": return std(Color(0.2, 0.5, 0.9), 0.3, 0.0, 1.0)
		"cabin_light": return std(Color(1.0, 0.94, 0.82), 0.5, 0.0, 0.5)
		"lamp_white": return std(Color(0.95, 0.97, 1.0), 0.15, 0.0, 1.0)
		"lamp_red": return std(Color(0.7, 0.02, 0.02), 0.2, 0.0, 0.8)
		"lamp_street": return std(Color(1.0, 0.8, 0.55), 0.3, 0.0, 0.1)
		"gauges", "plate", "poster":
			var g := std(Color.WHITE, 0.35, 0.0, 0.0, n)
			g.vertex_color_use_as_albedo = false
			if n == "gauges":
				g.albedo_color = Color(0.3, 0.3, 0.3)
				g.emission_enabled = true
				g.emission_texture = tex(n)
				g.emission_energy_multiplier = 0.9
			return g
	return std(Color(0.5, 0.5, 0.5), 0.8)

## First mesh of an imported model with library materials applied.
static func mesh(n: String) -> Mesh:
	if not _meshes.has(n):
		var s: Node = (load("res://assets/models/%s.glb" % n) as PackedScene).instantiate()
		var found := s.find_children("*", "MeshInstance3D", true, false)
		_meshes[n] = dress((found[0] as MeshInstance3D).mesh)
		s.free()
	return _meshes[n]

## Every mesh of a model that is split into several objects.
static func meshes(n: String) -> Array[Mesh]:
	var out: Array[Mesh] = []
	var s: Node = (load("res://assets/models/%s.glb" % n) as PackedScene).instantiate()
	for mi: MeshInstance3D in s.find_children("*", "MeshInstance3D", true, false):
		out.append(dress(mi.mesh))
		mi.mesh.resource_name = mi.name
	s.free()
	return out

static func dress(m: Mesh) -> Mesh:
	for i in m.get_surface_count():
		var old := m.surface_get_material(i)
		m.surface_set_material(i, get_mat(old.resource_name if old else ""))
	return m

shader_type spatial;
render_mode cull_back;

// A house's roof (house_builder.gd): clay tiles, thatch and the rafters
// under them. Vertex colour is each piece's own tint; its alpha says what it
// is: 1 a tile, 0.5 straw, 0 wood. Tiles get a fired, mottled face and,
// with age, lichen and moss on their tops; straw a grain of stalks running
// down the slope, greying and darkening as it ages; wood its grain.

#include "res://shaders/noise.gdshaderinc"

uniform float age = 0.4;

varying vec3 wpos;
varying vec4 tint;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	tint = COLOR;
}

void fragment() {
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 col = srgb(tint.rgb);
	float rough = 0.8;
	float bump = 0.0;
	if (tint.a > 0.75) {
		// fired clay: mottled, darker at the joints of the face
		float m = fbm3(wpos * 6.0);
		col *= 0.82 + 0.3 * m;
		col = mix(col, col * vec3(0.8, 0.85, 0.9), vnoise3(wpos * 23.0) * 0.25);
		// lichen and moss on the upper faces as the house ages
		float lichen = smoothstep(0.55, 0.75, fbm3(wpos * 2.2 + 3.0)) * smoothstep(0.1, 0.6, age) * smoothstep(0.2, 0.7, wn.y);
		col = mix(col, moss_tint(wpos) * 0.9, lichen * 0.75);
		col = mix(col, srgb(vec3(0.78, 0.8, 0.62)), smoothstep(0.7, 0.8, vnoise3(wpos * 9.0)) * age * 0.35 * wn.y);
		rough = 0.7;
		bump = m * 0.4;
	} else if (tint.a > 0.25) {
		// straw: stalks down the slope (they run where the face is steepest),
		// greyer and darker the older it is
		vec3 down = normalize(vec3(wn.x, 0.0, wn.z) + vec3(0.0001));
		vec3 across = normalize(cross(down, vec3(0.0, 1.0, 0.0)));
		float u = dot(wpos, across);
		float v = wpos.y;
		float stalks = vnoise2(vec2(u * 60.0, v * 3.0)) * 0.6 + vnoise2(vec2(u * 140.0, v * 6.0)) * 0.4;
		col *= 0.72 + 0.45 * stalks;
		col = mix(col, srgb(vec3(0.45, 0.42, 0.36)), smoothstep(0.1, 0.9, age) * 0.6);
		col = mix(col, moss_tint(wpos) * 0.7, smoothstep(0.6, 0.8, fbm3(wpos * 1.8)) * smoothstep(0.3, 0.9, age) * 0.6);
		rough = 0.95;
		bump = stalks;
	} else {
		// wood: grain along the timber
		float grain = vnoise3(wpos * vec3(30.0, 4.0, 30.0));
		col *= 0.8 + 0.35 * grain;
		col = mix(col, srgb(vec3(0.42, 0.4, 0.36)), age * 0.4);
		rough = 0.9;
	}
	// the bump from screen derivatives, as on the ruins
	vec3 dpdx = dFdx(wpos);
	vec3 dpdy = dFdy(wpos);
	float h = bump * 0.004;
	vec3 r1 = cross(dpdy, wn);
	vec3 r2 = cross(wn, dpdx);
	float det = dot(dpdx, r1);
	vec3 bn = normalize(abs(det) * wn - sign(det) * (dFdx(h) * r1 + dFdy(h) * r2));
	NORMAL = normalize((VIEW_MATRIX * vec4(bn, 0.0)).xyz);
	float snow = snow_on(wn.y, wpos);
	ALBEDO = weathered(col, snow, wpos);
	ROUGHNESS = weathered_rough(rough, snow);
	SPECULAR = weathered_spec(0.25, snow);
}

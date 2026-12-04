//!DESC NothingAnime-ASCII-Nothing-Mono
//!HOOK OUTPUT
//!BIND HOOKED

// 5x5 bitmap ASCII shader in Nothing OS monochrome + red accent aesthetic.
// Uses pure floating-point bit extraction for broad OpenGL / OpenGL ES compatibility.

float glyphBit(int idx, int cx, int cy) {
    // 10 glyphs from darkest to brightest: ' ', '.', ':', '-', '=', '+', '*', '#', '%', '@'
    int mask = 0;
    if (idx == 1) mask = 4194304;       // '.'
    else if (idx == 2) mask = 131200;   // ':'
    else if (idx == 3) mask = 14336;    // '-'
    else if (idx == 4) mask = 459200;   // '='
    else if (idx == 5) mask = 145536;   // '+'
    else if (idx == 6) mask = 4897444;  // '*'
    else if (idx == 7) mask = 11512810; // '#'
    else if (idx == 8) mask = 27070835; // '%'
    else if (idx >= 9) mask = 15136302; // '@'

    int bitIndex = cy * 5 + cx;
    return floor(mod(floor(float(mask) / exp2(float(bitIndex))), 2.0));
}

vec4 hook() {
    float cols = 160.0;
    float cellW = clamp(floor(HOOKED_size.x / cols), 6.0, 14.0);
    float cellH = floor(cellW * 1.45);
    vec2 cellSize = vec2(cellW, cellH);

    vec2 pixel = HOOKED_pos * HOOKED_size;
    vec2 cellIndex = floor(pixel / cellSize);
    vec2 cellCenter = (cellIndex + 0.5) * cellSize / HOOKED_size;

    vec4 col = HOOKED_tex(clamp(cellCenter, vec2(0.0), vec2(1.0)));
    float luma = dot(col.rgb, vec3(0.2126, 0.7152, 0.0722));
    // Slight contrast curve for crisp anime linework
    float boosted = clamp((luma - 0.04) * 1.18, 0.0, 1.0);
    int glyphIdx = int(floor(boosted * 9.99));

    vec2 localUv = fract(pixel / cellSize);
    // 1-pixel inner padding inside a 7x7 conceptual grid for clean spacing
    int gx = int(floor(localUv.x * 6.0));
    int gy = int(floor(localUv.y * 6.0));

    float on = 0.0;
    if (gx >= 0 && gx < 5 && gy >= 0 && gy < 5) {
        on = glyphBit(glyphIdx, gx, gy);
    }

    // Nothing Red accent on intense crimson/red tones in the anime frame
    float redness = col.r - max(col.g, col.b);
    vec3 fg = mix(vec3(0.95, 0.95, 0.95), vec3(0.843, 0.098, 0.129), smoothstep(0.18, 0.45, redness));
    vec3 bg = vec3(0.02, 0.02, 0.02);

    vec3 outRgb = mix(bg, fg * (0.35 + 0.65 * boosted), on);
    return vec4(outRgb, 1.0);
}

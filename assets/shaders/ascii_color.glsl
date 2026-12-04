//!DESC NothingAnime-ASCII-Color
//!HOOK OUTPUT
//!BIND HOOKED

// 5x5 bitmap ASCII shader preserving full vibrant anime colors on OLED black.

float glyphBit(int idx, int cx, int cy) {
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
    float boosted = clamp((luma - 0.02) * 1.15, 0.0, 1.0);
    int glyphIdx = int(floor(boosted * 9.99));

    vec2 localUv = fract(pixel / cellSize);
    int gx = int(floor(localUv.x * 6.0));
    int gy = int(floor(localUv.y * 6.0));

    float on = 0.0;
    if (gx >= 0 && gx < 5 && gy >= 0 && gy < 5) {
        on = glyphBit(glyphIdx, gx, gy);
    }

    // Boost chroma slightly so thin ASCII strokes look vivid against black
    vec3 saturated = clamp(mix(vec3(luma), col.rgb, 1.35), 0.0, 1.0);
    vec3 bg = col.rgb * 0.05;
    vec3 outRgb = mix(bg, max(saturated, vec3(0.08)), on);
    return vec4(outRgb, 1.0);
}

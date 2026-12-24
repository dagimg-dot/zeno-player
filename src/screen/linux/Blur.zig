const std = @import("std");
const Blurred = @import("../Blurred.zig");
const Gpu = @import("Gpu.zig");

/// Blurs part of a finished picture, for what is drawn over it. Works on a
/// quarter-size copy of that part, so it costs about the same whatever the
/// video. For the GPU's thread.
const Blur = @This();

/// `Blurred` in the picture's own pixels.
pub const Region = struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    radius: f32,
    strength: f32,
    light: bool = false,
};

/// How many of the picture's pixels go into one of the copy's, each way.
const shrink = 4;
/// Pixels round the region whose colours reach into it.
const reach = 64;

const Gl = struct {
    glCreateShader: *const fn (u32) callconv(.c) u32,
    glShaderSource: *const fn (u32, i32, *const [*:0]const u8, ?*const i32) callconv(.c) void,
    glCompileShader: *const fn (u32) callconv(.c) void,
    glDeleteShader: *const fn (u32) callconv(.c) void,
    glCreateProgram: *const fn () callconv(.c) u32,
    glAttachShader: *const fn (u32, u32) callconv(.c) void,
    glLinkProgram: *const fn (u32) callconv(.c) void,
    glGetProgramiv: *const fn (u32, u32, *i32) callconv(.c) void,
    glGetProgramInfoLog: *const fn (u32, i32, ?*i32, [*]u8) callconv(.c) void,
    glDeleteProgram: *const fn (u32) callconv(.c) void,
    glUseProgram: *const fn (u32) callconv(.c) void,
    glGetUniformLocation: *const fn (u32, [*:0]const u8) callconv(.c) i32,
    glUniform4f: *const fn (i32, f32, f32, f32, f32) callconv(.c) void,
    glGenVertexArrays: *const fn (i32, *u32) callconv(.c) void,
    glBindVertexArray: *const fn (u32) callconv(.c) void,
    glDeleteVertexArrays: *const fn (i32, *const u32) callconv(.c) void,
    glDrawArrays: *const fn (u32, i32, i32) callconv(.c) void,
    glViewport: *const fn (i32, i32, i32, i32) callconv(.c) void,
    glEnable: *const fn (u32) callconv(.c) void,
    glDisable: *const fn (u32) callconv(.c) void,
    glBlendFunc: *const fn (u32, u32) callconv(.c) void,
    glActiveTexture: *const fn (u32) callconv(.c) void,
    glTexImage2D: *const fn (u32, i32, i32, i32, i32, i32, u32, u32, ?*const anyopaque) callconv(.c) void,
};

const triangles = 0x0004;
const blend = 0x0BE2;
const src_alpha = 0x0302;
const one_minus_src_alpha = 0x0303;
const texture0 = 0x84C0;
const rgba16f = 0x881A;
const rgba = 0x1908;
const float = 0x1406;
const vertex_shader = 0x8B31;
const fragment_shader = 0x8B30;
const link_status = 0x8B82;

const vertex =
    \\#version 330 core
    \\out vec2 uv;
    \\void main() {
    \\    uv = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    \\    gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0);
    \\}
;

/// `a`: the part of the picture to copy. `b.xy`: one of its pixels. Four
/// samples between pixels take in all sixteen that make one here.
const copy_source =
    \\#version 330 core
    \\uniform sampler2D from; uniform vec4 a; uniform vec4 b;
    \\in vec2 uv; out vec4 color;
    \\void main() {
    \\    vec2 at = a.xy + uv * a.zw;
    \\    color = (texture(from, at + b.xy * vec2(-1, -1)) + texture(from, at + b.xy * vec2(1, -1))
    \\           + texture(from, at + b.xy * vec2(-1, 1)) + texture(from, at + b.xy * vec2(1, 1))) / 4.0;
    \\}
;

/// Spreads each pixel along `a.xy`, once across and once down.
const spread_source =
    \\#version 330 core
    \\uniform sampler2D from; uniform vec4 a; uniform vec4 b;
    \\in vec2 uv; out vec4 color;
    \\void main() {
    \\    vec4 sum = vec4(0.0); float all = 0.0;
    \\    for (int i = -15; i <= 15; i++) {
    \\        float w = exp(-float(i * i) / 60.0);
    \\        sum += texture(from, uv + a.xy * float(i)) * w;
    \\        all += w;
    \\    }
    \\    color = sum / all;
    \\}
;

/// Lays the copy back at `a` (x, y, w, h), with corners of `b.x` and
/// strength `b.y`, a little more vivid, since the bar over it dulls it, and
/// no brighter than `b.z`. `b.w` is 1 to do that to its negative.
const place_source =
    \\#version 330 core
    \\uniform sampler2D from; uniform vec4 a; uniform vec4 b; uniform vec4 copied;
    \\in vec2 uv; out vec4 color;
    \\void main() {
    \\    vec3 c = texture(from, (gl_FragCoord.xy - copied.xy) / copied.zw).rgb;
    \\    c = clamp(mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, 1.4), 0.0, 1.0);
    \\    c = abs(b.w - c);
    \\    c *= min(1.0, b.z / max(dot(c, vec3(0.2126, 0.7152, 0.0722)), 0.001));
    \\    c = abs(b.w - c);
    \\    vec2 q = abs(gl_FragCoord.xy - a.xy - a.zw / 2.0) - a.zw / 2.0 + b.x;
    \\    float outside = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - b.x;
    \\    color = vec4(c, clamp(0.5 - outside, 0.0, 1.0) * b.y);
    \\}
;

const Program = struct {
    id: u32,
    a: i32,
    b: i32,
    copied: i32,
};

const Copy = struct { texture: u32 = 0, fbo: u32 = 0 };

gl: Gl,
copy: Program,
spread: Program,
place: Program,
vertices: u32,
copies: [2]Copy,
width: i32 = 0,
height: i32 = 0,

pub fn init(gpu: *const Gpu) !Blur {
    const gl = try Gpu.load(Gl);
    const copy = try program(gl, copy_source);
    errdefer gl.glDeleteProgram(copy.id);
    const spread = try program(gl, spread_source);
    errdefer gl.glDeleteProgram(spread.id);
    const place = try program(gl, place_source);
    var b: Blur = .{ .gl = gl, .copy = copy, .spread = spread, .place = place, .vertices = 0, .copies = @splat(.{}) };
    gl.glGenVertexArrays(1, &b.vertices);
    for (&b.copies) |*made| {
        gpu.gl.glGenTextures(1, &made.texture);
        gpu.gl.glGenFramebuffers(1, &made.fbo);
    }
    return b;
}

pub fn deinit(b: *Blur, gpu: *const Gpu) void {
    for (&b.copies) |*made| {
        gpu.gl.glDeleteFramebuffers(1, &made.fbo);
        gpu.gl.glDeleteTextures(1, &made.texture);
    }
    b.gl.glDeleteVertexArrays(1, &b.vertices);
    for ([_]Program{ b.copy, b.spread, b.place }) |p| b.gl.glDeleteProgram(p.id);
}

/// Leaves OpenGL as mpv expects to find it.
pub fn draw(b: *Blur, gpu: *const Gpu, target: *const Gpu.Buffer, region: Region) void {
    if (region.strength <= 0 or region.w < 1 or region.h < 1) return;
    const gl = &b.gl;
    const width = copySize(region.w);
    const height = copySize(region.h);
    b.resize(gpu, width, height);
    // Whole pixels, so that a still picture's blur is still too.
    const x = @floor(region.x) - reach;
    const y = @floor(region.y) - reach;
    const w: f32 = @floatFromInt(width * shrink);
    const h: f32 = @floatFromInt(height * shrink);
    const across: f32 = @floatFromInt(target.width);
    const down: f32 = @floatFromInt(target.height);

    gl.glBindVertexArray(b.vertices);
    gl.glActiveTexture(texture0);
    gl.glDisable(blend);
    gl.glViewport(0, 0, width, height);

    gpu.gl.glBindFramebuffer(Gpu.framebuffer, b.copies[0].fbo);
    gpu.gl.glBindTexture(Gpu.texture_2d, target.texture);
    gl.glUseProgram(b.copy.id);
    gl.glUniform4f(b.copy.a, x / across, y / down, w / across, h / down);
    gl.glUniform4f(b.copy.b, 1 / across, 1 / down, 0, 0);
    gl.glDrawArrays(triangles, 0, 3);

    gl.glUseProgram(b.spread.id);
    gpu.gl.glBindFramebuffer(Gpu.framebuffer, b.copies[1].fbo);
    gpu.gl.glBindTexture(Gpu.texture_2d, b.copies[0].texture);
    gl.glUniform4f(b.spread.a, 1 / @as(f32, @floatFromInt(width)), 0, 0, 0);
    gl.glDrawArrays(triangles, 0, 3);
    gpu.gl.glBindFramebuffer(Gpu.framebuffer, b.copies[0].fbo);
    gpu.gl.glBindTexture(Gpu.texture_2d, b.copies[1].texture);
    gl.glUniform4f(b.spread.a, 0, 1 / @as(f32, @floatFromInt(height)), 0, 0);
    gl.glDrawArrays(triangles, 0, 3);

    gpu.gl.glBindFramebuffer(Gpu.framebuffer, target.fbo);
    gpu.gl.glBindTexture(Gpu.texture_2d, b.copies[0].texture);
    gl.glViewport(@intFromFloat(@floor(region.x)), @intFromFloat(@floor(region.y)), @intFromFloat(@ceil(region.w) + 1), @intFromFloat(@ceil(region.h) + 1));
    gl.glEnable(blend);
    gl.glBlendFunc(src_alpha, one_minus_src_alpha);
    gl.glUseProgram(b.place.id);
    gl.glUniform4f(b.place.a, region.x, region.y, region.w, region.h);
    gl.glUniform4f(b.place.b, region.radius, @min(region.strength, 1), Blurred.brightest, if (region.light) 1 else 0);
    gl.glUniform4f(b.place.copied, x, y, w, h);
    gl.glDrawArrays(triangles, 0, 3);

    gl.glDisable(blend);
    gl.glUseProgram(0);
    gl.glBindVertexArray(0);
    gpu.gl.glBindTexture(Gpu.texture_2d, 0);
    gpu.gl.glBindFramebuffer(Gpu.framebuffer, 0);
}

fn copySize(length: f32) i32 {
    return @intFromFloat(@ceil((length + 1 + 2 * reach) / shrink));
}

fn resize(b: *Blur, gpu: *const Gpu, width: i32, height: i32) void {
    if (b.width == width and b.height == height) return;
    b.width = width;
    b.height = height;
    for (&b.copies) |*made| {
        gpu.gl.glBindTexture(Gpu.texture_2d, made.texture);
        b.gl.glTexImage2D(Gpu.texture_2d, 0, rgba16f, width, height, 0, rgba, float, null);
        gpu.smoothTexture();
        gpu.gl.glBindFramebuffer(Gpu.framebuffer, made.fbo);
        gpu.gl.glFramebufferTexture2D(Gpu.framebuffer, Gpu.color_attachment0, Gpu.texture_2d, made.texture, 0);
    }
}

fn program(gl: Gl, source: [*:0]const u8) !Program {
    const id = gl.glCreateProgram();
    errdefer gl.glDeleteProgram(id);
    const parts = [_]struct { u32, [*:0]const u8 }{ .{ vertex_shader, vertex }, .{ fragment_shader, source } };
    for (parts) |part| {
        const shader = gl.glCreateShader(part[0]);
        // The program keeps it as long as it needs.
        defer gl.glDeleteShader(shader);
        gl.glShaderSource(shader, 1, &part[1], null);
        gl.glCompileShader(shader);
        gl.glAttachShader(id, shader);
    }
    gl.glLinkProgram(id);
    var linked: i32 = 0;
    gl.glGetProgramiv(id, link_status, &linked);
    if (linked == 0) {
        var why: [512]u8 = @splat(0);
        gl.glGetProgramInfoLog(id, why.len - 1, null, &why);
        std.log.warn("video: blur shader: {s}", .{std.mem.sliceTo(&why, 0)});
        return error.BadShader;
    }
    return .{
        .id = id,
        .a = gl.glGetUniformLocation(id, "a"),
        .b = gl.glGetUniformLocation(id, "b"),
        .copied = gl.glGetUniformLocation(id, "copied"),
    };
}

const Probe = struct {
    glClearColor: *const fn (f32, f32, f32, f32) callconv(.c) void,
    glClear: *const fn (u32) callconv(.c) void,
    glScissor: *const fn (i32, i32, i32, i32) callconv(.c) void,
    glReadPixels: *const fn (i32, i32, i32, i32, u32, u32, *anyopaque) callconv(.c) void,

    fn at(p: Probe, x: i32, y: i32) u8 {
        var pixel: [4]u8 = undefined;
        p.glReadPixels(x, y, 1, 1, rgba, 0x1401, &pixel);
        return pixel[0];
    }
};

test "only the region is blurred, as much as its strength" {
    // On the real GPU; a machine without one has no video either.
    var gpu = Gpu.init("/dev/dri/renderD128", &.{}) catch return error.SkipZigTest;
    defer gpu.deinit();
    const gl = try Gpu.load(Probe);
    var blur: Blur = try .init(&gpu);
    defer blur.deinit(&gpu);
    var picture = try gpu.createBuffer(640, 360);
    defer gpu.destroyBuffer(&picture);

    for ([_]f32{ 1, 0.5, 0 }) |strength| {
        // Black on the left, white on the right.
        gpu.gl.glBindFramebuffer(Gpu.framebuffer, picture.fbo);
        gl.glClearColor(0, 0, 0, 1);
        gl.glClear(0x4000);
        blur.gl.glEnable(0x0C11);
        gl.glScissor(320, 0, 320, 360);
        gl.glClearColor(1, 1, 1, 1);
        gl.glClear(0x4000);
        blur.gl.glDisable(0x0C11);

        blur.draw(&gpu, &picture, .{ .x = 100, .y = 200, .w = 440, .h = 120, .radius = 24, .strength = strength });
        gpu.gl.glBindFramebuffer(Gpu.framebuffer, picture.fbo);
        const full = 255 * Blurred.brightest;
        // Just left of the edge: grey inside, black above it.
        try std.testing.expectApproxEqAbs(full * strength, @as(f32, @floatFromInt(gl.at(316, 260))), 12);
        try std.testing.expectEqual(0, gl.at(316, 190));
        try std.testing.expectEqual(255, gl.at(324, 190));
        // Far from the edge black stays, white is toned down, and the
        // corner is cut round.
        try std.testing.expectApproxEqAbs(0, @as(f32, @floatFromInt(gl.at(130, 260))), 1);
        try std.testing.expectApproxEqAbs(255 - (255 - full) * strength, @as(f32, @floatFromInt(gl.at(500, 260))), 2);
        try std.testing.expectEqual(255, gl.at(538, 202));
    }
    // Under dark text it is the black that gives way.
    blur.draw(&gpu, &picture, .{ .x = 100, .y = 200, .w = 440, .h = 120, .radius = 24, .strength = 1, .light = true });
    gpu.gl.glBindFramebuffer(Gpu.framebuffer, picture.fbo);
    try std.testing.expectApproxEqAbs(255 * (1 - Blurred.brightest), @as(f32, @floatFromInt(gl.at(130, 260))), 2);
    try std.testing.expectApproxEqAbs(255, @as(f32, @floatFromInt(gl.at(500, 260))), 1);
}

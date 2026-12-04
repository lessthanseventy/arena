const std = @import("std");
const color = @import("color.zig");
pub const RGB = color.RGB;

pub const Theme = struct {
    amber: RGB,
    violet: RGB,
    amberdim: RGB,
    emberdim: RGB,
    ink: RGB,
    dim: RGB,

    /// Reads the machine palette's `PALETTE_<NAME>=#RRGGBB` lines; null unless every colour is there.
    pub fn parse(text: []const u8) ?Theme {
        return .{
            .amber = find(text, "AMBER") orelse return null,
            .violet = find(text, "VIOLET") orelse return null,
            .amberdim = find(text, "AMBERDIM") orelse return null,
            .emberdim = find(text, "EMBERDIM") orelse return null,
            .ink = find(text, "INK") orelse return null,
            .dim = find(text, "DIM") orelse return null,
        };
    }

    fn find(text: []const u8, comptime name: []const u8) ?RGB {
        const prefix = "PALETTE_" ++ name ++ "=#";
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            if (!std.mem.startsWith(u8, line, prefix) or line.len < prefix.len + 6) continue;
            const hex = line[prefix.len..][0..6];
            return .{
                .r = std.fmt.parseInt(u8, hex[0..2], 16) catch return null,
                .g = std.fmt.parseInt(u8, hex[2..4], 16) catch return null,
                .b = std.fmt.parseInt(u8, hex[4..6], 16) catch return null,
            };
        }
        return null;
    }
};

/// Workbench's roles, each a palette colour (docs/redesign/workbench.md, "Palette roles").
///
/// What a colour says, so each says one thing: `failed` is a thing that failed or was sent back,
/// or a key that destroys, never words that mention failing and never what merely waits; `you`
/// and the accent are one amber, the human's: what waits on them (held, stalled, to try), what
/// is picked and the key to press; `building` is in motion now; `queued` waits its turn;
/// `landed` is made and holds; a repo's hue names its things; violet is a setting (auto,
/// tools); `dim` is structure: frames, headings, labels, rules, times.
///
/// Rank is by weight, three steps and no more in a pane: its one title bold in `text`; a
/// section's heading in capitals, `dim`; what is read in `text`; labels and captions `dim`.
pub const Roles = struct {
    ground: RGB,
    panel: RGB,
    tile: RGB,
    raised: RGB,
    /// The ground of the picked row in the area that has the keys: the panel tinted toward the
    /// accent; an area without the keys rests its pick on `raised`.
    pick: RGB,
    well: RGB,
    text: RGB,
    dim: RGB,
    accent: RGB,
    on_accent: RGB,
    you: RGB,
    /// In `repo_names` order.
    repo: [5]RGB,
    building: RGB,
    checking: RGB,
    queued: RGB,
    failed: RGB,
    landed: RGB,

    pub const repo_names = [5][]const u8{ "arena", "babylon", "ficciones", "menard", "tlon" };

    /// Reads the roles from the machine palette; null unless every colour they use is there.
    pub fn parse(text: []const u8) ?Roles {
        const grey = Theme.find(text, "GREY") orelse return null;
        const tile = Theme.find(text, "SURFACE3") orelse return null;
        const amber = Theme.find(text, "AMBER") orelse return null;
        const cyan = Theme.find(text, "CYAN") orelse return null;
        const blue = Theme.find(text, "BLUE") orelse babylon_blue;
        const raised = Theme.find(text, "SURFACE4") orelse return null;
        const dim = dimmed(grey, raised.mix(grey, pick_lift));
        var r: Roles = .{
            .ground = Theme.find(text, "SURFACE0") orelse return null,
            .panel = Theme.find(text, "SURFACE2") orelse return null,
            .tile = tile,
            .raised = raised,
            .pick = raised,
            .well = Theme.find(text, "BG") orelse return null,
            .text = grey,
            .dim = dim,
            .accent = amber,
            .on_accent = Theme.find(text, "INK") orelse return null,
            .you = amber,
            .repo = .{ Theme.find(text, "LILAC") orelse amber, babylon(cyan, .{ raised, tile, Theme.find(text, "SURFACE2") orelse return null, Theme.find(text, "SURFACE0") orelse return null }), cyan, Theme.find(text, "MOSS") orelse return null, Theme.find(text, "PINK") orelse return null },
            .building = blue,
            .checking = cyan,
            .queued = dim,
            .failed = Theme.find(text, "RED") orelse return null,
            .landed = Theme.find(text, "MOSS") orelse return null,
        };
        r.pick = r.pickGround();
        return r;
    }

    /// The panel as far toward the accent as every colour words are said in stays over the
    /// contrast floor on it: past it the terminal repaints them white or black. `raised` where no
    /// tint stays over it (a pale accent on a mid ground).
    fn pickGround(r: Roles) RGB {
        const words = [_]RGB{ r.text, r.dim, r.accent, r.you, r.building, r.checking, r.failed, r.landed } ++ r.repo;
        var t: f32 = 0.4;
        while (t > 0.02) : (t -= 0.02) {
            const c = r.panel.mix(r.accent, t);
            for (words) |word| {
                if (color.contrast(word, c) < color.floor) break;
            } else return c;
        }
        return r.raised;
    }

    /// The "being made" blue when the palette has no BLUE: between cyan and violet, clear of both
    /// and of the amber, and over the contrast floor on every surface.
    pub const babylon_blue: RGB = .{ .r = 0x5F, .g = 0x8F, .b = 0xFF };

    /// babylon's hue, in degrees: the widest gap on the palettes' wheel, between the greens (moss,
    /// landed) and cyan (reviewing). babylon is cyan turned to it.
    pub const babylon_hue: f32 = 155;

    /// `cyan` turned to babylon's hue, then darkened (on a light palette) or lightened (on a dark
    /// one) until it clears the contrast floor on every face: turning toward green brightens it,
    /// which a light palette cannot take. Moving toward black or white keeps its hue and colour.
    fn babylon(cyan: RGB, faces: [4]RGB) RGB {
        const turned = color.withHue(cyan, babylon_hue);
        const black: RGB = .{ .r = 0, .g = 0, .b = 0 };
        const white: RGB = .{ .r = 255, .g = 255, .b = 255 };
        const pole = if (color.contrast(black, faces[3]) > color.contrast(white, faces[3])) black else white;
        var t: f32 = 0;
        while (t < 1) : (t += 0.05) {
            const c = turned.mix(pole, t);
            if (readableOn(c, faces)) return c;
        }
        return pole;
    }

    fn readableOn(c: RGB, faces: [4]RGB) bool {
        for (faces) |face| if (color.contrast(c, face) < color.floor) return false;
        return true;
    }

    /// How far the picked card's face is lifted from `raised` toward the text.
    pub const pick_lift = 0.15;

    /// A card's face on the board: `raised`, a step above the column, and lifted for the pick.
    pub fn card(r: Roles, picked: bool) RGB {
        return if (picked) r.raised.mix(r.text, pick_lift) else r.raised;
    }

    /// `grey` 40% toward `tile` (the picked card's face), or less where that would fall under the contrast floor.
    fn dimmed(grey: RGB, tile: RGB) RGB {
        var t: f32 = 0.4;
        while (t > 0) : (t -= 0.05) {
            const c = grey.mix(tile, t);
            if (color.contrast(c, tile) >= color.floor) return c;
        }
        return grey;
    }
};

/// How far clockwise round a `w` by `h` border the cell at (`x`, `y`) sits, from 0 to 1. A row
/// counts double a column, as a cell is about twice as tall as it is wide.
pub fn around(w: u16, h: u16, x: usize, y: usize) f32 {
    const wf: f32 = @floatFromInt(w - 1);
    const hf: f32 = @floatFromInt((h - 1) * 2);
    const xf: f32 = @floatFromInt(x);
    const yf: f32 = @floatFromInt(y * 2);
    const at = if (y == 0) xf else if (x == w - 1) wf + yf else if (y == h - 1) wf + hf + (wf - xf) else wf + hf + wf + (hf - yf);
    return at / (2 * (wf + hf));
}

/// The border colour at `pos` round the border: `a` fading to `b` and back, turned by `phase`.
pub fn gradient(a: RGB, b: RGB, pos: f32, phase: f32) RGB {
    const t = @mod(pos - phase, 1.0);
    return a.mix(b, 1.0 - @abs(2.0 * t - 1.0));
}

test "parse needs every colour" {
    const text =
        \\# generated
        \\PALETTE_AMBER=#FFB000
        \\PALETTE_AMBERDIM=#7A5500
        \\PALETTE_DIM=#BB9D53
        \\PALETTE_EMBERDIM=#9E3B00
        \\PALETTE_INK=#0A0A0A
        \\PALETTE_VIOLET=#B98AFF
    ;
    const theme = Theme.parse(text).?;
    try std.testing.expectEqual(RGB{ .r = 0xFF, .g = 0xB0, .b = 0x00 }, theme.amber);
    try std.testing.expectEqual(RGB{ .r = 0x7A, .g = 0x55, .b = 0x00 }, theme.amberdim);
    try std.testing.expectEqual(@as(?Theme, null), Theme.parse("PALETTE_AMBER=#FFB000\n"));
}

const palettes = [_][]const u8{
    // uqbar
    "PALETTE_AMBER=#FFB000\nPALETTE_BG=#000000\nPALETTE_CYAN=#33C7FF\nPALETTE_GREY=#C7C7C7\nPALETTE_INK=#0A0A0A\nPALETTE_LILAC=#B4A5D6\nPALETTE_MOSS=#62A562\nPALETTE_PINK=#F06FB6\nPALETTE_RED=#FF7575\nPALETTE_SURFACE0=#0D0D0D\nPALETTE_SURFACE2=#141414\nPALETTE_SURFACE3=#1A1A1A\nPALETTE_SURFACE4=#2A2A2A\n",
    // hronir
    "PALETTE_AMBER=#EDE3CC\nPALETTE_BG=#23211D\nPALETTE_CYAN=#94C6F2\nPALETTE_GREY=#D0CBC1\nPALETTE_INK=#1C1A17\nPALETTE_LILAC=#CEC5E0\nPALETTE_MOSS=#98B991\nPALETTE_PINK=#F2A7C8\nPALETTE_RED=#FFA9A2\nPALETTE_SURFACE0=#292722\nPALETTE_SURFACE2=#34312B\nPALETTE_SURFACE3=#3B3831\nPALETTE_SURFACE4=#4A463D\n",
    // babel
    "PALETTE_AMBER=#2C2A33\nPALETTE_BG=#F4ECDC\nPALETTE_CYAN=#1A3F7C\nPALETTE_GREY=#4A4A4A\nPALETTE_INK=#FFF9EC\nPALETTE_LILAC=#3C364F\nPALETTE_MOSS=#36502F\nPALETTE_PINK=#801F4D\nPALETTE_RED=#801818\nPALETTE_SURFACE0=#EEE5D2\nPALETTE_SURFACE2=#E2D6BD\nPALETTE_SURFACE3=#D8CAAD\nPALETTE_SURFACE4=#CAB994\n",
    // zahir
    "PALETTE_AMBER=#4E3300\nPALETTE_BG=#F5EFE0\nPALETTE_CYAN=#09465A\nPALETTE_GREY=#4A4A4A\nPALETTE_INK=#FFF7DD\nPALETTE_LILAC=#3D354F\nPALETTE_MOSS=#365636\nPALETTE_PINK=#831252\nPALETTE_RED=#7D1A15\nPALETTE_SURFACE0=#EDE5D2\nPALETTE_SURFACE2=#E1D5BB\nPALETTE_SURFACE3=#D6C9AD\nPALETTE_SURFACE4=#C9B996\n",
};

test "on every palette the pick's ground stands off the panel and every colour of words reads on it as well as on raised" {
    for (palettes) |text| {
        const r = Roles.parse(text).?;
        try std.testing.expect(!std.meta.eql(r.pick, r.panel));
        for ([_]RGB{ r.text, r.dim, r.accent, r.you, r.building, r.checking, r.failed, r.landed } ++ r.repo) |word| {
            try std.testing.expect(color.contrast(word, r.pick) >= @min(color.floor, color.contrast(word, r.raised)));
        }
    }
}

test "on every palette babylon's hue is far on the wheel from each state and from the amber, and readable" {
    for (palettes) |text| {
        const r = Roles.parse(text).?;
        const babylon = r.repo[1];
        for ([_]RGB{ r.you, r.building, r.checking, r.failed, r.landed }) |other| {
            try std.testing.expect(color.hueApart(color.hue(babylon), color.hue(other)) >= 30);
        }
        try std.testing.expect(@max(babylon.r, @max(babylon.g, babylon.b)) - @min(babylon.r, @min(babylon.g, babylon.b)) >= 0x30);
        for ([_]RGB{ r.ground, r.panel, r.tile, r.raised }) |face| {
            try std.testing.expect(color.contrast(babylon, face) >= color.floor);
        }
    }
}

test "the gradient is seamless and reaches both colours" {
    const a: RGB = .{ .r = 0, .g = 0, .b = 0 };
    const b: RGB = .{ .r = 200, .g = 100, .b = 50 };
    try std.testing.expectEqual(a, gradient(a, b, 0, 0));
    try std.testing.expectEqual(b, gradient(a, b, 0.5, 0));
    try std.testing.expectEqual(b, gradient(a, b, 0.75, 0.25));
    try std.testing.expectEqual(gradient(a, b, 0.001, 0).r, gradient(a, b, 0.999, 0).r);
}

test "around runs clockwise from the top left" {
    try std.testing.expectEqual(@as(f32, 0), around(11, 6, 0, 0));
    try std.testing.expect(around(11, 6, 10, 0) < around(11, 6, 10, 5));
    try std.testing.expect(around(11, 6, 10, 5) < around(11, 6, 0, 5));
    try std.testing.expect(around(11, 6, 0, 5) < around(11, 6, 0, 1));
    try std.testing.expect(around(11, 6, 0, 1) < 1);
}

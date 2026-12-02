const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    // Optimized unless asked otherwise: a debug libghostty-vt checks every page on every write,
    // and a window pouring out text falls minutes behind.
    const optimize = b.option(std.builtin.OptimizeMode, "optimize", "debug, safe (the default), fast or small") orelse .safe;

    const exe_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    const ghostty = b.dependency("ghostty", .{ .target = target, .optimize = optimize });
    exe_mod.addImport("ghostty-vt", ghostty.module("ghostty-vt"));

    // what a report says arena was; a checkout with no git says "unknown"
    var git_code: u8 = 0;
    const described = b.runAllowFail(&.{ "git", "describe", "--always", "--dirty" }, &git_code, .ignore) catch "unknown";
    const options = b.addOptions();
    options.addOption([]const u8, "commit", std.mem.trim(u8, described, " \n"));
    exe_mod.addOptions("build_options", options);

    const exe = b.addExecutable(.{ .name = "arena", .root_module = exe_mod });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    b.step("run", "Run arena").dependOn(&run_cmd.step);

    // The tests build arena's own code in debug, where a one-line change costs seconds, and keep
    // the terminal engine optimized: it rarely changes, and stays cached.
    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = b.option(std.builtin.OptimizeMode, "test-optimize", "how the tests build arena's own code (debug by default)") orelse .Debug,
    });
    test_mod.addImport("ghostty-vt", ghostty.module("ghostty-vt"));
    test_mod.addOptions("build_options", options);
    const test_filters = b.option([]const []const u8, "test-filter", "run only the tests whose name contains this (repeatable)") orelse &.{};
    const tests = b.addTest(.{ .root_module = test_mod, .filters = test_filters });
    const test_run = b.addRunArtifact(tests);
    // The golden board is read at run time. Its content is hashed into the run's environment, so a
    // change to it alone re-runs the tests: a file input is keyed by size and mtime, and a copy
    // that keeps both is taken for the old one. Reading it poisons the configure cache, which is
    // what makes the hash come from the file as it is now, not as it was at the last configure.
    const golden = "test/fixtures/board.golden.json";
    const checkout = b.option([]const u8, "babylon-checkout", "babylon's checkout, whose golden board the tests read (BABYLON_CHECKOUT)");
    const golden_options = b.addOptions();
    golden_options.addOption([]const u8, "checkout", checkout orelse "");
    test_mod.addOptions("golden_board", golden_options);
    var golden_paths: [3]?[]const u8 = .{ null, null, "../babylon/" ++ golden };
    if (checkout) |dir| golden_paths[0] = b.fmt("{s}/" ++ golden, .{dir});
    if (b.graph.environ_map.get("HOME")) |dir| golden_paths[1] = b.fmt("{s}/projects/babylon/" ++ golden, .{dir});
    for (golden_paths, 0..) |maybe, i| {
        const path = maybe orelse continue;
        b.graph.poisonCache();
        const text = std.Io.Dir.cwd().readFileAlloc(b.graph.io, path, b.allocator, .limited(1 << 22)) catch continue;
        var digest: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(text, &digest, .{});
        test_run.setEnvironmentVariable(b.fmt("GOLDEN_BOARD_{d}", .{i}), &std.fmt.bytesToHex(digest, .lower));
    }
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&test_run.step);

    const mock_mod = b.createModule(.{
        .root_source_file = b.path("src/mock.zig"),
        .target = target,
        .optimize = optimize,
    });
    const mock_step = b.step("mock", "Build arena-mock, which draws the design screenshots, and run its tests");
    mock_step.dependOn(&b.addInstallArtifact(b.addExecutable(.{ .name = "arena-mock", .root_module = mock_mod }), .{}).step);
    mock_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mock_mod, .filters = test_filters })).step);
}

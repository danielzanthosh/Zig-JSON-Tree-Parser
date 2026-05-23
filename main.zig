const std = @import("std");
const builtin = @import("builtin");

const default_max_file_size = 64 * 1024 * 1024;

const Options = struct {
    color: bool = true,
    ascii: bool = false,
    box: bool = false,
    stats: bool = false,
    footer: bool = false,
    max_depth: ?usize = null,
    file_path: ?[]const u8 = null,
};

const Stats = struct {
    nodes: usize = 0,
    objects: usize = 0,
    arrays: usize = 0,
    strings: usize = 0,
    numbers: usize = 0,
    booleans: usize = 0,
    nulls: usize = 0,
    max_depth: usize = 0,
};

const Color = struct {
    const reset = "\x1b[0m";
    const branch = "\x1b[90m";
    const key = "\x1b[36m";
    const string = "\x1b[32m";
    const number = "\x1b[33m";
    const boolean = "\x1b[35m";
    const null_value = "\x1b[90m";
    const container = "\x1b[34m";
    const file = "\x1b[1;37m";
    const title = "\x1b[1;36m";
    const success = "\x1b[1;32m";
    const muted = "\x1b[90m";
};

pub fn main(init: std.process.Init) !void {
    configureConsoleOutput();

    const allocator = init.gpa;

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    const out = &stdout_writer.interface;
    defer out.flush() catch {};

    var args = try std.process.Args.Iterator.initAllocator(init.minimal.args, allocator);
    defer args.deinit();

    const exe_name = args.next() orelse "json-tree";
    var options = Options{
        .color = !init.minimal.environ.containsConstant("NO_COLOR"),
    };

    parseArgs(&args, exe_name, &options) catch |err| {
        if (err == error.HelpRequested) {
            try printHelp(out, exe_name);
            return;
        }
        printUsage(exe_name);
        return err;
    };

    const file_path = options.file_path orelse {
        printUsage(exe_name);
        return error.InvalidArguments;
    };

    const input = std.Io.Dir.cwd().readFileAlloc(init.io, file_path, allocator, .limited(default_max_file_size)) catch |err| {
        std.debug.print("error: failed to read '{s}': {s}\n", .{ file_path, @errorName(err) });
        return err;
    };
    defer allocator.free(input);

    var parsed = std.json.parseFromSlice(std.json.Value, allocator, input, .{}) catch |err| {
        std.debug.print("error: failed to parse JSON in '{s}': {s}\n", .{ file_path, @errorName(err) });
        return err;
    };
    defer parsed.deinit();

    var stats = Stats{};
    collectStats(parsed.value, 0, &stats);

    if (options.box) {
        try printHeaderBox(out, &options, file_path, stats);
    }

    var ancestors: std.ArrayList(bool) = .empty;
    defer ancestors.deinit(allocator);

    try writeColored(out, &options, Color.file, file_path);
    try out.writeAll("\n");
    try printNode(out, allocator, &options, &ancestors, "root", parsed.value, true, 0);

    if (options.stats) {
        try printStats(out, &options, stats);
    }

    if (options.footer) {
        try printFooter(out, &options);
    }
}

fn parseArgs(args: *std.process.Args.Iterator, exe_name: []const u8, options: *Options) !void {
    _ = exe_name;

    while (args.next()) |arg| {
        if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
            return error.HelpRequested;
        } else if (std.mem.eql(u8, arg, "--no-color")) {
            options.color = false;
        } else if (std.mem.eql(u8, arg, "--ascii")) {
            options.ascii = true;
        } else if (std.mem.eql(u8, arg, "--box")) {
            options.box = true;
        } else if (std.mem.eql(u8, arg, "--stats")) {
            options.stats = true;
        } else if (std.mem.eql(u8, arg, "--footer")) {
            options.footer = true;
        } else if (std.mem.eql(u8, arg, "--battle")) {
            options.box = true;
            options.stats = true;
            options.footer = true;
        } else if (std.mem.eql(u8, arg, "--max-depth")) {
            const value = args.next() orelse return error.InvalidArguments;
            options.max_depth = std.fmt.parseInt(usize, value, 10) catch return error.InvalidArguments;
        } else if (std.mem.startsWith(u8, arg, "--max-depth=")) {
            const value = arg["--max-depth=".len..];
            options.max_depth = std.fmt.parseInt(usize, value, 10) catch return error.InvalidArguments;
        } else if (std.mem.startsWith(u8, arg, "-")) {
            std.debug.print("error: unknown option '{s}'\n", .{arg});
            return error.InvalidArguments;
        } else if (options.file_path == null) {
            options.file_path = arg;
        } else {
            std.debug.print("error: only one JSON file path is supported\n", .{});
            return error.InvalidArguments;
        }
    }
}

fn printUsage(exe_name: []const u8) void {
    std.debug.print("Usage: {s} [options] <file.json>\nTry: {s} --help\n", .{ exe_name, exe_name });
}

fn printHelp(writer: *std.Io.Writer, exe_name: []const u8) !void {
    try writer.print(
        \\Zig JSON Tree Parser
        \\
        \\Usage:
        \\  {s} [options] <file.json>
        \\
        \\Options:
        \\  --help, -h          Show this help text
        \\  --no-color          Disable ANSI colors
        \\  --ascii             Use ASCII tree branches
        \\  --box               Show a header panel
        \\  --stats             Show JSON node statistics
        \\  --footer            Show the battle footer
        \\  --battle            Enable --box --stats --footer
        \\  --max-depth N       Stop rendering children after depth N
        \\
        \\Examples:
        \\  {s} random-test.json
        \\  {s} --battle random-test.json
        \\  {s} --ascii --no-color --max-depth 2 random-test.json
        \\
    , .{ exe_name, exe_name, exe_name, exe_name });
}

fn configureConsoleOutput() void {
    if (builtin.os.tag == .windows) {
        _ = windows.SetConsoleOutputCP(65001);
        const stdout = windows.GetStdHandle(windows.std_output_handle);
        if (stdout) |handle| {
            var mode: u32 = 0;
            if (windows.GetConsoleMode(handle, &mode) != 0) {
                _ = windows.SetConsoleMode(handle, mode | windows.enable_virtual_terminal_processing);
            }
        }
    }
}

const windows = if (builtin.os.tag == .windows) struct {
    const std_output_handle: u32 = 0xfffffff5;
    const enable_virtual_terminal_processing: u32 = 0x0004;

    extern "kernel32" fn SetConsoleOutputCP(wCodePageID: u32) callconv(.winapi) i32;
    extern "kernel32" fn GetStdHandle(nStdHandle: u32) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn GetConsoleMode(hConsoleHandle: *anyopaque, lpMode: *u32) callconv(.winapi) i32;
    extern "kernel32" fn SetConsoleMode(hConsoleHandle: *anyopaque, dwMode: u32) callconv(.winapi) i32;
} else struct {};

fn printNode(
    writer: *std.Io.Writer,
    allocator: std.mem.Allocator,
    options: *const Options,
    ancestors: *std.ArrayList(bool),
    label: []const u8,
    value: std.json.Value,
    is_last: bool,
    depth: usize,
) anyerror!void {
    try writePrefix(writer, options, ancestors.items, is_last);
    try writeColored(writer, options, Color.key, label);
    try writer.writeAll(": ");
    try writeValueSummary(writer, options, value);
    try writer.writeAll("\n");

    if (options.max_depth) |limit| {
        if (depth >= limit and hasChildren(value)) {
            try ancestors.append(allocator, is_last);
            defer _ = ancestors.pop();
            try writePrefix(writer, options, ancestors.items, true);
            try writeColored(writer, options, Color.muted, "...");
            try writer.writeAll(": max depth reached\n");
            return;
        }
    }

    try ancestors.append(allocator, is_last);
    defer _ = ancestors.pop();

    switch (value) {
        .object => |object| try printObject(writer, allocator, options, ancestors, object, depth + 1),
        .array => |array| try printArray(writer, allocator, options, ancestors, array.items, depth + 1),
        else => {},
    }
}

fn printObject(
    writer: *std.Io.Writer,
    allocator: std.mem.Allocator,
    options: *const Options,
    ancestors: *std.ArrayList(bool),
    object: std.json.ObjectMap,
    depth: usize,
) anyerror!void {
    var iterator = object.iterator();
    var index: usize = 0;
    const count = object.count();

    while (iterator.next()) |entry| : (index += 1) {
        try printNode(
            writer,
            allocator,
            options,
            ancestors,
            entry.key_ptr.*,
            entry.value_ptr.*,
            index + 1 == count,
            depth,
        );
    }
}

fn printArray(
    writer: *std.Io.Writer,
    allocator: std.mem.Allocator,
    options: *const Options,
    ancestors: *std.ArrayList(bool),
    items: []const std.json.Value,
    depth: usize,
) anyerror!void {
    for (items, 0..) |item, index| {
        var label_buffer: [32]u8 = undefined;
        const label = try std.fmt.bufPrint(&label_buffer, "[{d}]", .{index});
        try printNode(writer, allocator, options, ancestors, label, item, index + 1 == items.len, depth);
    }
}

fn hasChildren(value: std.json.Value) bool {
    return switch (value) {
        .object => |object| object.count() > 0,
        .array => |array| array.items.len > 0,
        else => false,
    };
}

fn writePrefix(writer: *std.Io.Writer, options: *const Options, ancestors: []const bool, is_last: bool) !void {
    for (ancestors) |ancestor_is_last| {
        if (ancestor_is_last) {
            try writer.writeAll("    ");
        } else {
            try writeColored(writer, options, Color.branch, if (options.ascii) "|   " else "│   ");
        }
    }

    const branch = if (options.ascii)
        if (is_last) "`-- " else "|-- "
    else
        if (is_last) "└── " else "├── ";
    try writeColored(writer, options, Color.branch, branch);
}

fn writeValueSummary(writer: *std.Io.Writer, options: *const Options, value: std.json.Value) !void {
    switch (value) {
        .null => try writeColored(writer, options, Color.null_value, "null"),
        .bool => |boolean| try writeFormattedColored(writer, options, Color.boolean, "{}", .{boolean}),
        .integer => |integer| try writeFormattedColored(writer, options, Color.number, "{d}", .{integer}),
        .float => |float| try writeFormattedColored(writer, options, Color.number, "{d}", .{float}),
        .number_string => |number| try writeColored(writer, options, Color.number, number),
        .string => |string| {
            if (options.color) try writer.writeAll(Color.string);
            try std.json.Stringify.value(string, .{}, writer);
            if (options.color) try writer.writeAll(Color.reset);
        },
        .array => |array| try writeFormattedColored(writer, options, Color.container, "array[{d}]", .{array.items.len}),
        .object => |object| try writeFormattedColored(writer, options, Color.container, "object{{{d}}}", .{object.count()}),
    }
}

fn collectStats(value: std.json.Value, depth: usize, stats: *Stats) void {
    stats.nodes += 1;
    stats.max_depth = @max(stats.max_depth, depth);

    switch (value) {
        .null => stats.nulls += 1,
        .bool => stats.booleans += 1,
        .integer, .float, .number_string => stats.numbers += 1,
        .string => stats.strings += 1,
        .array => |array| {
            stats.arrays += 1;
            for (array.items) |item| collectStats(item, depth + 1, stats);
        },
        .object => |object| {
            stats.objects += 1;
            var iterator = object.iterator();
            while (iterator.next()) |entry| collectStats(entry.value_ptr.*, depth + 1, stats);
        },
    }
}

fn printHeaderBox(writer: *std.Io.Writer, options: *const Options, file_path: []const u8, stats: Stats) !void {
    const top = if (options.ascii) "+------------------------------------------------------------------+\n" else "╔══════════════════════════════════════════════════════════════════╗\n";
    const sep = if (options.ascii) "+------------------------------------------------------------------+\n" else "╠══════════════════════════════════════════════════════════════════╣\n";
    const bottom = if (options.ascii) "+------------------------------------------------------------------+\n" else "╚══════════════════════════════════════════════════════════════════╝\n";

    try writeColored(writer, options, Color.branch, top);
    try printBoxLine(writer, options, "Zig JSON Tree Parser", Color.title);
    var file_buffer: [256]u8 = undefined;
    const file_line = try std.fmt.bufPrint(&file_buffer, "File: {s}", .{file_path});
    try printBoxLine(writer, options, file_line, Color.file);
    try writeColored(writer, options, Color.branch, sep);
    var stats_buffer: [256]u8 = undefined;
    const stats_line = try std.fmt.bufPrint(&stats_buffer, "Nodes: {d} | Objects: {d} | Arrays: {d} | Max depth: {d}", .{
        stats.nodes,
        stats.objects,
        stats.arrays,
        stats.max_depth,
    });
    try printBoxLine(writer, options, stats_line, Color.container);
    try writeColored(writer, options, Color.branch, bottom);
}

fn printBoxLine(writer: *std.Io.Writer, options: *const Options, text: []const u8, color: []const u8) !void {
    const inner_width: usize = 64;
    try writeColored(writer, options, Color.branch, if (options.ascii) "| " else "║ ");
    try writeColored(writer, options, color, text);
    const padding = if (text.len < inner_width) inner_width - text.len else 1;
    try writer.splatByteAll(' ', padding);
    try writeColored(writer, options, Color.branch, if (options.ascii) "|\n" else "║\n");
}

fn printStats(writer: *std.Io.Writer, options: *const Options, stats: Stats) !void {
    try writer.writeAll("\n");
    try writeColored(writer, options, Color.branch, if (options.ascii) "------------------------------------------------------------------\n" else "──────────────────────────────────────────────────────────────────\n");
    try writeColored(writer, options, Color.title, "Stats");
    try writer.print(": nodes={d}, objects={d}, arrays={d}, strings={d}, numbers={d}, booleans={d}, nulls={d}, max_depth={d}\n", .{
        stats.nodes,
        stats.objects,
        stats.arrays,
        stats.strings,
        stats.numbers,
        stats.booleans,
        stats.nulls,
        stats.max_depth,
    });
}

fn printFooter(writer: *std.Io.Writer, options: *const Options) !void {
    try writeColored(writer, options, Color.branch, if (options.ascii) "------------------------------------------------------------------\n" else "──────────────────────────────────────────────────────────────────\n");
    try writeColored(writer, options, Color.success, "SHIPPED BEFORE INSTALLATION");
    try writer.writeAll("\nPure Zig stdlib. Zero external dependencies. JSON rendered.\n");
}

fn writeColored(writer: *std.Io.Writer, options: *const Options, color: []const u8, text: []const u8) !void {
    if (options.color) try writer.writeAll(color);
    try writer.writeAll(text);
    if (options.color) try writer.writeAll(Color.reset);
}

fn writeFormattedColored(writer: *std.Io.Writer, options: *const Options, color: []const u8, comptime fmt: []const u8, args: anytype) !void {
    if (options.color) try writer.writeAll(color);
    try writer.print(fmt, args);
    if (options.color) try writer.writeAll(Color.reset);
}
